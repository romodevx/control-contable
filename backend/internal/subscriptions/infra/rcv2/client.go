// Package rcv2 implements the read-only RevenueCat REST v2 customer adapter.
package rcv2

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math/big"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

const (
	baseURL          = "https://api.revenuecat.com/v2"
	requestTimeout   = 3 * time.Second
	maxAttempts      = 2
	maxPages         = 10
	maxResponseBytes = 1 << 20
	maxRetryWait     = 2 * time.Second
	breakerThreshold = 5
	breakerCooldown  = 30 * time.Second
)

var (
	errNotFound    = errors.New("revenuecat customer not found")
	errCircuitOpen = errors.New("revenuecat circuit breaker open")
	errRateLimited = errors.New("revenuecat rate limited")
)

// Purpose identifies which protected RevenueCat workload is spending a token.
type Purpose string

const (
	// PurposeWebhook uses the reserved webhook/reconcile share.
	PurposeWebhook Purpose = "webhook"
	// PurposeSync uses the app synchronization share.
	PurposeSync Purpose = "sync"
	// PurposeReconcile uses the reserved webhook/reconcile share.
	PurposeReconcile Purpose = "reconcile"
	// PurposeSweep uses the bounded daily sweep share.
	PurposeSweep Purpose = "sweep"
)

// Budget is implemented by the shared Postgres RevenueCat limiter.
type Budget interface {
	Take(context.Context, Purpose) (bool, time.Duration, error)
}

// Client reads a customer and its subscriptions from RevenueCat REST v2.
type Client struct {
	http          *http.Client
	apiKey        string
	projectID     string
	budget        Budget
	now           func() time.Time
	jitter        func(time.Duration) time.Duration
	sleep         func(time.Duration)
	alert         func(int)
	maxPages      int
	mu            sync.Mutex
	failures      int
	openUntil     time.Time
	probeInFlight bool
	generation    uint64
	logger        *slog.Logger
}

// NewClient always uses RevenueCat's fixed production API URL. Tests may inject
// a transport, but cannot change the request destination through configuration.
func NewClient(apiKey, projectID string, budget Budget) *Client {
	client := newClient(apiKey, projectID, http.DefaultTransport, budget, time.Now, secureJitter, time.Sleep, 10)
	client.logger = slog.Default()
	client.alert = func(status int) { client.logger.Error("revenuecat_client_error", "status", status) }
	return client
}

func newClient(apiKey, projectID string, transport http.RoundTripper, budget Budget, now func() time.Time, jitter func(time.Duration) time.Duration, sleep func(time.Duration), pages int) *Client {
	if transport == nil {
		transport = http.DefaultTransport
	}
	return &Client{
		http: &http.Client{Timeout: requestTimeout, Transport: transport}, apiKey: apiKey,
		projectID: projectID, budget: budget, now: now, jitter: jitter, sleep: sleep,
		alert: func(int) {}, maxPages: pages, logger: slog.Default(),
	}
}

// GetSnapshot reads the customer record and all bounded pages of its subscriptions.
// Customer or subscription 404s are represented as an empty state.
func (c *Client) GetSnapshot(ctx context.Context, customerID string, purpose Purpose) (domain.Snapshot, error) {
	readAt := c.now()
	path := "/projects/" + url.PathEscape(c.projectID) + "/customers/" + url.PathEscape(customerID)
	var customer customerResponse
	if err := c.getJSON(ctx, path, purpose, &customer); err != nil {
		if errors.Is(err, errNotFound) {
			return domain.Snapshot{CustomerID: customerID, ReadAt: readAt}, nil
		}
		return domain.Snapshot{}, err
	}
	result := domain.Snapshot{CustomerID: customerID, ReadAt: readAt}
	next := path + "/subscriptions?limit=100"
	for page := 0; next != ""; page++ {
		if page >= c.maxPages {
			return domain.Snapshot{}, errors.New("revenuecat pagination exceeded page limit")
		}
		var response subscriptionPage
		if err := c.getJSON(ctx, next, purpose, &response); err != nil {
			if errors.Is(err, errNotFound) {
				return domain.Snapshot{CustomerID: customerID, ReadAt: readAt}, nil
			}
			return domain.Snapshot{}, err
		}
		for _, item := range response.Items {
			result.Subscriptions = append(result.Subscriptions, item.domainSubscription())
		}
		pageURL, pageErr := c.nextPage(next, response.NextPage)
		if pageErr != nil {
			return domain.Snapshot{}, pageErr
		}
		next = pageURL
	}
	return result, nil
}

func (c *Client) getJSON(ctx context.Context, path string, purpose Purpose, target any) error {
	requestURL, err := c.requestURL(path)
	if err != nil {
		return err
	}
	for attempt := 0; attempt < maxAttempts; attempt++ {
		generation, err := c.admit()
		if err != nil {
			return err
		}
		if c.budget != nil {
			allowed, wait, budgetErr := c.budget.Take(ctx, purpose)
			if budgetErr != nil {
				c.releaseProbe(generation)
				return fmt.Errorf("revenuecat shared budget: %w", budgetErr)
			}
			if !allowed {
				c.releaseProbe(generation)
				return fmt.Errorf("revenuecat shared budget: retry after %s", wait)
			}
		}
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodGet, requestURL.String(), nil)
		if reqErr != nil {
			c.releaseProbe(generation)
			return fmt.Errorf("revenuecat request: %w", reqErr)
		}
		req.Header.Set("Authorization", "Bearer "+c.apiKey)
		req.Header.Set("Accept", "application/json")
		response, callErr := c.http.Do(req)
		if callErr != nil {
			if ctx.Err() != nil {
				c.releaseProbe(generation)
				return ctx.Err()
			}
			c.countFailure(generation)
			if attempt+1 == maxAttempts {
				return fmt.Errorf("revenuecat transport failure: %w", callErr)
			}
			if err := c.wait(ctx, 0, attempt); err != nil {
				c.releaseProbe(generation)
				return err
			}
			continue
		}
		body, readErr := io.ReadAll(io.LimitReader(response.Body, maxResponseBytes+1))
		_ = response.Body.Close()
		if readErr != nil {
			c.countFailure(generation)
			if attempt+1 == maxAttempts {
				return fmt.Errorf("revenuecat response read: %w", readErr)
			}
			if err := c.wait(ctx, 0, attempt); err != nil {
				c.releaseProbe(generation)
				return err
			}
			continue
		}
		if len(body) > maxResponseBytes {
			c.releaseProbe(generation)
			return errors.New("revenuecat response exceeded size limit")
		}
		switch {
		case response.StatusCode == http.StatusNotFound:
			c.success(generation)
			return errNotFound
		case response.StatusCode == http.StatusTooManyRequests:
			c.releaseProbe(generation)
			if attempt+1 == maxAttempts {
				return errRateLimited
			}
			if err := c.wait(ctx, retryAfter(response.Header.Get("Retry-After"), c.now()), attempt); err != nil {
				c.releaseProbe(generation)
				return err
			}
			continue
		case response.StatusCode >= 500:
			c.countFailure(generation)
			if attempt+1 == maxAttempts {
				return fmt.Errorf("revenuecat upstream returned HTTP %d", response.StatusCode)
			}
			if err := c.wait(ctx, retryAfter(response.Header.Get("Retry-After"), c.now()), attempt); err != nil {
				c.releaseProbe(generation)
				return err
			}
			continue
		case response.StatusCode >= 400:
			c.releaseProbe(generation)
			c.alert(response.StatusCode)
			return fmt.Errorf("revenuecat client returned HTTP %d", response.StatusCode)
		default:
			if response.StatusCode < 200 || response.StatusCode >= 300 {
				c.releaseProbe(generation)
				return fmt.Errorf("revenuecat unexpected HTTP %d", response.StatusCode)
			}
			c.success(generation)
			if err := json.Unmarshal(body, target); err != nil {
				return fmt.Errorf("revenuecat response JSON: %w", err)
			}
			return nil
		}
	}
	return errors.New("revenuecat request attempts exhausted")
}

func (c *Client) requestURL(path string) (*url.URL, error) {
	base, _ := url.Parse(baseURL)
	var result *url.URL
	if strings.HasPrefix(path, "http://") || strings.HasPrefix(path, "https://") {
		result, _ = url.Parse(path)
	} else {
		if strings.HasPrefix(path, "/") && !strings.HasPrefix(path, "/v2/") {
			path = "/v2" + path
		}
		result, _ = url.Parse(path)
		result = base.ResolveReference(result)
	}
	if result == nil || result.Host != base.Host || !strings.HasPrefix(result.Path, "/v2/projects/") {
		return nil, errors.New("revenuecat pagination URL is outside the fixed API origin")
	}
	return result, nil
}

func (c *Client) nextPage(current, next string) (string, error) {
	if next == "" {
		return "", nil
	}
	resolved, err := url.Parse(next)
	if err != nil {
		return "", fmt.Errorf("revenuecat pagination URL: %w", err)
	}
	base, _ := url.Parse(baseURL)
	currentURL, _ := c.requestURL(current)
	if !resolved.IsAbs() {
		resolved = currentURL.ResolveReference(resolved)
	}
	if resolved.Host != base.Host || resolved.Scheme != base.Scheme || !strings.HasPrefix(resolved.Path, "/v2/projects/") {
		return "", errors.New("revenuecat pagination URL is outside the fixed API origin")
	}
	return resolved.String(), nil
}

func (c *Client) admit() (uint64, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.openUntil.IsZero() {
		return c.generation, nil
	}
	if c.now().Before(c.openUntil) {
		return 0, errCircuitOpen
	}
	if c.probeInFlight {
		return 0, errCircuitOpen
	}
	// One half-open probe is admitted at a time. A successful/non-outage
	// response closes the breaker; a transport/5xx failure reopens it.
	c.probeInFlight = true
	return c.generation, nil
}

func (c *Client) countFailure(generation uint64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if generation != c.generation {
		return
	}
	c.failures++
	if c.failures >= breakerThreshold {
		c.openUntil = c.now().Add(breakerCooldown)
		c.probeInFlight = false
		c.generation++
		c.logger.Error("revenuecat_circuit_opened", "failure_count", c.failures)
	}
}

func (c *Client) success(generation uint64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if generation != c.generation {
		return
	}
	wasDegraded := c.failures > 0 || !c.openUntil.IsZero()
	c.failures = 0
	c.openUntil = time.Time{}
	c.probeInFlight = false
	if wasDegraded {
		c.generation++
	}
}

func (c *Client) releaseProbe(generation uint64) {
	c.mu.Lock()
	if generation == c.generation {
		c.probeInFlight = false
	}
	c.mu.Unlock()
}

func (c *Client) wait(ctx context.Context, retryAfter time.Duration, attempt int) error {
	maximum := time.Duration(250*(1<<attempt)) * time.Millisecond
	if maximum > maxRetryWait {
		maximum = maxRetryWait
	}
	delay := c.jitter(maximum)
	if retryAfter > delay {
		delay = retryAfter
	}
	if delay > maxRetryWait {
		delay = maxRetryWait
	}
	if delay <= 0 {
		return nil
	}
	select {
	case <-ctx.Done():
		return ctx.Err()
	default:
	}
	c.sleep(delay)
	return nil
}

func retryAfter(value string, now time.Time) time.Duration {
	if seconds, err := strconv.Atoi(strings.TrimSpace(value)); err == nil && seconds >= 0 {
		return time.Duration(seconds) * time.Second
	}
	if at, err := http.ParseTime(value); err == nil && at.After(now) {
		return at.Sub(now)
	}
	return 0
}

func secureJitter(maximum time.Duration) time.Duration {
	if maximum <= 0 {
		return 0
	}
	value, err := rand.Int(rand.Reader, big.NewInt(int64(maximum)+1))
	if err != nil {
		return 0
	}
	return time.Duration(value.Int64())
}

type customerResponse struct {
	ID string `json:"id"`
}

type subscriptionPage struct {
	Items    []subscriptionResponse `json:"items"`
	NextPage string                 `json:"next_page"`
}

type subscriptionResponse struct {
	ID                string          `json:"id"`
	ProductID         *string         `json:"product_id"`
	GivesAccess       bool            `json:"gives_access"`
	Status            string          `json:"status"`
	EndsAt            *int64          `json:"ends_at"`
	AutoRenewalStatus string          `json:"auto_renewal_status"`
	Environment       string          `json:"environment"`
	Store             string          `json:"store"`
	ManagementURL     *string         `json:"management_url"`
	Entitlements      entitlementList `json:"entitlements"`
	PendingChanges    *pendingChanges `json:"pending_changes"`
}

type entitlementList struct {
	Items []entitlementResponse `json:"items"`
}
type entitlementResponse struct {
	ID    string `json:"id"`
	State string `json:"state"`
}
type pendingChanges struct {
	Product *struct {
		ID string `json:"id"`
	} `json:"product"`
}

func (r subscriptionResponse) domainSubscription() domain.Subscription {
	productID := ""
	if r.ProductID != nil {
		productID = *r.ProductID
	}
	var expiry *time.Time
	if r.EndsAt != nil {
		value := time.UnixMilli(*r.EndsAt).UTC()
		expiry = &value
	}
	state := mapStatus(r.Status)
	ids := make([]string, 0, len(r.Entitlements.Items))
	for _, entitlement := range r.Entitlements.Items {
		if entitlement.State == "active" {
			ids = append(ids, entitlement.ID)
		}
	}
	productChangeID := ""
	if r.PendingChanges != nil && r.PendingChanges.Product != nil {
		productChangeID = r.PendingChanges.Product.ID
	}
	return domain.Subscription{
		ID: r.ID, ProductID: productID, EntitlementIDs: ids, Store: strings.ToLower(r.Store),
		Environment: strings.ToLower(r.Environment), State: state, GivesAccess: r.GivesAccess,
		WillRenew: r.AutoRenewalStatus == "will_renew", ExpiresAt: expiry,
		ManagementURL: r.ManagementURL, ProductChangeID: productChangeID,
	}
}

func mapStatus(value string) domain.PlanState {
	switch value {
	case "active", "trialing":
		return domain.StateActive
	case "in_grace_period":
		return domain.StateGracePeriod
	case "in_billing_retry":
		return domain.StateBillingRetry
	case "paused":
		return domain.StatePaused
	default:
		return domain.StateExpired
	}
}
