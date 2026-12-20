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
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit/ratelimitpg"
	"github.com/romodevx/control-contable/backend/internal/subscriptions/domain"
)

// The client's metric lines (M7-4.5): one per snapshot read, one per breaker change.
const (
	eventRead         = "revenuecat_read"
	eventCircuitState = "revenuecat_circuit_state"
)

const (
	baseURL          = "https://api.revenuecat.com/v2"
	productionHost   = "api.revenuecat.com"
	apiPathPrefix    = "/v2/projects/"
	devAppEnv        = "dev"
	requestTimeout   = 3 * time.Second
	maxAttempts      = 2
	maxPages         = 10
	pageLimit        = "100"
	maxResponseBytes = 1 << 20
	maxRetryWait     = 2 * time.Second
	breakerThreshold = 5
	breakerCooldown  = 30 * time.Second
)

var (
	errNotFound       = errors.New("revenuecat customer not found")
	errCircuitOpen    = errors.New("revenuecat circuit breaker open")
	errRateLimited    = errors.New("revenuecat rate limited")
	errOutsideOrigin  = errors.New("revenuecat pagination URL is outside the fixed API origin")
	errPageLimit      = errors.New("revenuecat pagination exceeded page limit")
	errPartialList    = errors.New("revenuecat list page not found after the first page")
	errMissingBudget  = errors.New("revenuecat client requires the shared D8 budget")
	errDevOnlyBaseURL = errors.New("a RevenueCat base URL override is allowed only when APP_ENV=dev")
)

// Purpose identifies which protected RevenueCat workload is spending a token. It is
// the domain's ReadPurpose, so *Client is the use cases' customer source as is.
type Purpose = domain.ReadPurpose

const (
	// PurposeWebhook uses the reserved webhook/reconcile share.
	PurposeWebhook = domain.PurposeWebhook
	// PurposeSync uses the app synchronization share.
	PurposeSync = domain.PurposeSync
	// PurposeReconcile uses the reserved webhook/reconcile share.
	PurposeReconcile = domain.PurposeReconcile
	// PurposeSweep uses the bounded daily sweep share.
	PurposeSweep = domain.PurposeSweep
)

// Budget is implemented by the shared Postgres RevenueCat limiter.
type Budget interface {
	Take(context.Context, Purpose) (bool, time.Duration, error)
}

// Client reads a customer, its aliases and its subscriptions from RevenueCat REST v2.
// Every request attempt spends one token of the shared budget first. The breaker
// opens after five consecutive failed attempts (a failed read with its retry counts
// twice).
type Client struct {
	http          *http.Client
	apiKey        string
	projectID     string
	origin        *url.URL
	budget        Budget
	now           func() time.Time
	jitter        func(time.Duration) time.Duration
	sleep         func(context.Context, time.Duration) error
	alert         func(int)
	maxPages      int
	mu            sync.Mutex
	failures      int
	openUntil     time.Time
	probeInFlight bool
	generation    uint64
	logger        *slog.Logger
}

// NewClient always uses RevenueCat's fixed production API URL; no configuration can
// change the request destination. budget is required: every read draws from the
// shared ADR-0019 D8 budget.
func NewClient(apiKey, projectID string, budget Budget) (*Client, error) {
	return newProductionClient(apiKey, projectID, productionOrigin(), budget)
}

// NewSharedBudgetClient is the constructor the API and the worker wire: the client
// draws from the D8 shares kept in rate_limit_buckets through store. Every role
// using it (cc_app, cc_worker) builds store with NewBudgetStore so they share one
// bucket.
func NewSharedBudgetClient(apiKey, projectID string, store *ratelimitpg.Store) (*Client, error) {
	if store == nil {
		return nil, errMissingBudget
	}
	return NewClient(apiKey, projectID, NewSharedBudget(store))
}

// NewDevClient targets a development RevenueCat fake (cmd/rcfake) at rawBaseURL. It
// is refused unless appEnv is exactly "dev"; staging and production can only use
// NewClient's fixed origin.
func NewDevClient(appEnv, rawBaseURL, apiKey, projectID string, budget Budget) (*Client, error) {
	if appEnv != devAppEnv {
		return nil, errDevOnlyBaseURL
	}
	origin, err := devOrigin(rawBaseURL)
	if err != nil {
		return nil, err
	}
	return newProductionClient(apiKey, projectID, origin, budget)
}

func newProductionClient(apiKey, projectID string, origin *url.URL, budget Budget) (*Client, error) {
	if budget == nil {
		return nil, errMissingBudget
	}
	if apiKey == "" || projectID == "" {
		return nil, errors.New("revenuecat client requires an API key and a project id")
	}
	client := newClient(apiKey, projectID, origin, http.DefaultTransport, budget, time.Now, secureJitter, sleepContext, maxPages)
	client.logger = slog.Default()
	client.alert = func(status int) { client.logger.Error("revenuecat_client_error", "status", status) }
	return client, nil
}

// WithLogger sets the logger of the client's metric and alert lines (the process's
// JSON logger; slog.Default until set) and returns the client.
func (c *Client) WithLogger(logger *slog.Logger) *Client {
	if logger != nil {
		c.logger = logger
	}
	return c
}

func productionOrigin() *url.URL {
	return &url.URL{Scheme: "https", Host: productionHost}
}

func devOrigin(raw string) (*url.URL, error) {
	parsed, err := url.Parse(raw)
	invalid := err != nil || (parsed.Scheme != "http" && parsed.Scheme != "https") || parsed.Host == "" ||
		parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" ||
		(parsed.Path != "" && parsed.Path != "/" && parsed.Path != "/v2")
	if invalid {
		return nil, errors.New("revenuecat dev base URL must be http(s)://host[:port][/v2]")
	}
	return &url.URL{Scheme: parsed.Scheme, Host: parsed.Host}, nil
}

func newClient(apiKey, projectID string, origin *url.URL, transport http.RoundTripper, budget Budget, now func() time.Time, jitter func(time.Duration) time.Duration, sleep func(context.Context, time.Duration) error, pages int) *Client {
	if transport == nil {
		transport = http.DefaultTransport
	}
	httpClient := &http.Client{
		Timeout: requestTimeout, Transport: transport,
		// A 3xx is never followed: the response is returned and refused, so no
		// other host's body can ever be parsed as RevenueCat state.
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	return &Client{
		http: httpClient, apiKey: apiKey, projectID: projectID, origin: origin, budget: budget,
		now: now, jitter: jitter, sleep: sleep, alert: func(int) {}, maxPages: pages, logger: slog.Default(),
	}
}

// GetSnapshot reads the customer (with its active entitlements), its aliases and
// every subscription with its entitlements, each list bounded and on the fixed
// origin. A 404 on the customer or on the first subscriptions page is state none;
// a 404 anywhere else is an error, so a partial read never revokes a paying user.
//
// Each read logs one revenuecat_read line (purpose, result, latency_ms; never the
// customer id): the M7-4.5 latency and outcome metrics.
func (c *Client) GetSnapshot(ctx context.Context, customerID string, purpose Purpose) (domain.Snapshot, error) {
	started := time.Now()
	snapshot, found, err := c.getSnapshot(ctx, customerID, purpose)
	c.logger.InfoContext(ctx, eventRead, slog.String("event", eventRead), slog.String("purpose", string(purpose)),
		slog.String("result", readResult(found, err)), slog.Int64("latency_ms", time.Since(started).Milliseconds()))
	return snapshot, err
}

// readResult classifies a read for the revenuecat_read metric.
func readResult(found bool, err error) string {
	switch {
	case err == nil && found:
		return "ok"
	case err == nil:
		return "not_found"
	case errors.Is(err, domain.ErrReadBudgetSpent):
		return "budget_spent"
	case errors.Is(err, errCircuitOpen):
		return "circuit_open"
	default:
		return "error"
	}
}

// getSnapshot is GetSnapshot; found is false for state none (a 404).
func (c *Client) getSnapshot(ctx context.Context, customerID string, purpose Purpose) (domain.Snapshot, bool, error) {
	readAt := c.now()
	none := domain.Snapshot{CustomerID: customerID, ReadAt: readAt}
	customerPath := "/projects/" + url.PathEscape(c.projectID) + "/customers/" + url.PathEscape(customerID)
	var customer customerResponse
	if err := c.getJSON(ctx, customerPath, purpose, &customer); err != nil {
		if errors.Is(err, errNotFound) {
			return none, false, nil
		}
		return domain.Snapshot{}, false, err
	}
	activeItems, err := continueList(ctx, c, customerPath, customer.ActiveEntitlements, purpose)
	if err != nil {
		return domain.Snapshot{}, false, err
	}
	aliasItems, err := listAll[aliasResponse](ctx, c, customerPath+"/aliases?limit="+pageLimit, purpose)
	if err != nil {
		return domain.Snapshot{}, false, fmt.Errorf("revenuecat aliases: %w", notFoundAsPartial(err))
	}
	subscriptions, err := c.subscriptions(ctx, customerPath, purpose, activeExpiries(activeItems))
	if errors.Is(err, errNotFound) {
		return none, false, nil
	}
	if err != nil {
		return domain.Snapshot{}, false, err
	}
	aliases := make([]string, 0, len(aliasItems))
	for _, alias := range aliasItems {
		aliases = append(aliases, alias.ID)
	}
	return domain.Snapshot{CustomerID: customerID, Aliases: aliases, ReadAt: readAt, Subscriptions: subscriptions}, true, nil
}

func (c *Client) subscriptions(ctx context.Context, customerPath string, purpose Purpose, active map[string]time.Time) ([]domain.Subscription, error) {
	var result []domain.Subscription
	for page, next := 0, customerPath+"/subscriptions?limit="+pageLimit; next != ""; page++ {
		if page >= c.maxPages {
			return nil, errPageLimit
		}
		var response listPage[subscriptionResponse]
		if err := c.getJSON(ctx, next, purpose, &response); err != nil {
			if page > 0 {
				return nil, notFoundAsPartial(err)
			}
			return nil, err
		}
		for _, item := range response.Items {
			entitlements, err := continueList(ctx, c, next, item.Entitlements, purpose)
			if err != nil {
				return nil, fmt.Errorf("revenuecat subscription entitlements: %w", err)
			}
			result = append(result, item.domainSubscription(entitlements, active))
		}
		following, err := c.nextPage(next, response.NextPage)
		if err != nil {
			return nil, err
		}
		next = following
	}
	return result, nil
}

// listAll reads a v2 list starting at path and follows next_page on the fixed
// origin for at most maxPages pages. A 404 after the first page is errPartialList.
func listAll[T any](ctx context.Context, c *Client, path string, purpose Purpose) ([]T, error) {
	var items []T
	for page, next := 0, path; next != ""; page++ {
		if page >= c.maxPages {
			return nil, errPageLimit
		}
		var response listPage[T]
		if err := c.getJSON(ctx, next, purpose, &response); err != nil {
			if page > 0 {
				return nil, notFoundAsPartial(err)
			}
			return nil, err
		}
		items = append(items, response.Items...)
		following, err := c.nextPage(next, response.NextPage)
		if err != nil {
			return nil, err
		}
		next = following
	}
	return items, nil
}

// continueList completes a list embedded in a parent response read from parentPath.
func continueList[T any](ctx context.Context, c *Client, parentPath string, first listPage[T], purpose Purpose) ([]T, error) {
	next, err := c.nextPage(parentPath, first.NextPage)
	if err != nil || next == "" {
		return first.Items, err
	}
	more, err := listAll[T](ctx, c, next, purpose)
	if err != nil {
		return nil, notFoundAsPartial(err)
	}
	return append(first.Items, more...), nil
}

func notFoundAsPartial(err error) error {
	if errors.Is(err, errNotFound) {
		return errPartialList
	}
	return err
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
				return fmt.Errorf("revenuecat shared budget: %w", &domain.BudgetSpentError{RetryAfter: wait})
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
			// *url.Error carries the full URL with the customer id (T7): keep only the cause.
			var urlErr *url.Error
			if errors.As(callErr, &urlErr) {
				callErr = urlErr.Err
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
			wait := retryAfter(response.Header.Get("Retry-After"), c.now())
			// Retrying before RC's Retry-After would only burn another budget token.
			if attempt+1 == maxAttempts || wait > maxRetryWait {
				return errRateLimited
			}
			if err := c.wait(ctx, wait, attempt); err != nil {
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
				c.alert(response.StatusCode)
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
	var result *url.URL
	if strings.HasPrefix(path, "http://") || strings.HasPrefix(path, "https://") {
		parsed, err := url.Parse(path)
		if err != nil {
			return nil, errOutsideOrigin
		}
		result = parsed
	} else {
		if strings.HasPrefix(path, "/") && !strings.HasPrefix(path, "/v2/") {
			path = "/v2" + path
		}
		parsed, err := url.Parse(path)
		if err != nil {
			return nil, errOutsideOrigin
		}
		result = c.origin.ResolveReference(parsed)
	}
	if !c.sameOrigin(result) {
		return nil, errOutsideOrigin
	}
	return result, nil
}

// nextPage resolves a provider next_page against the current URL and accepts it only
// on the client's origin (scheme, host, no userinfo) under /v2/projects/.
func (c *Client) nextPage(current, next string) (string, error) {
	if next == "" {
		return "", nil
	}
	resolved, err := url.Parse(next)
	if err != nil {
		return "", errOutsideOrigin
	}
	if !resolved.IsAbs() {
		currentURL, currentErr := c.requestURL(current)
		if currentErr != nil {
			return "", currentErr
		}
		resolved = currentURL.ResolveReference(resolved)
	}
	if !c.sameOrigin(resolved) {
		return "", errOutsideOrigin
	}
	return resolved.String(), nil
}

func (c *Client) sameOrigin(candidate *url.URL) bool {
	return candidate != nil && candidate.Scheme == c.origin.Scheme && candidate.Host == c.origin.Host &&
		candidate.User == nil && strings.HasPrefix(candidate.Path, apiPathPrefix)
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
		c.logger.Error(eventCircuitState, slog.String("event", eventCircuitState), slog.String("state", "open"),
			slog.Int("failure_count", c.failures))
	}
}

func (c *Client) success(generation uint64) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if generation != c.generation {
		return
	}
	wasDegraded := c.failures > 0 || !c.openUntil.IsZero()
	if !c.openUntil.IsZero() {
		c.logger.Info(eventCircuitState, slog.String("event", eventCircuitState), slog.String("state", "closed"))
	}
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
	if err := ctx.Err(); err != nil {
		return err
	}
	if delay <= 0 {
		return nil
	}
	return c.sleep(ctx, delay)
}

// sleepContext waits for d or until ctx is done, whichever comes first.
func sleepContext(ctx context.Context, d time.Duration) error {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-timer.C:
		return nil
	}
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

// listPage is RevenueCat v2's list envelope (object "list"); a null next_page
// decodes as "".
type listPage[T any] struct {
	Items    []T    `json:"items"`
	NextPage string `json:"next_page"`
}

type customerResponse struct {
	ID                 string                              `json:"id"`
	ActiveEntitlements listPage[activeEntitlementResponse] `json:"active_entitlements"`
}

// activeEntitlementResponse is customer.active_entitlement: entitlement_id is RC's
// opaque id (entl…); expires_at already includes the store's grace deadline.
type activeEntitlementResponse struct {
	EntitlementID string `json:"entitlement_id"`
	ExpiresAt     *int64 `json:"expires_at"`
}

type aliasResponse struct {
	ID string `json:"id"`
}

type subscriptionResponse struct {
	ID                string                        `json:"id"`
	ProductID         *string                       `json:"product_id"`
	GivesAccess       bool                          `json:"gives_access"`
	Status            string                        `json:"status"`
	EndsAt            *int64                        `json:"ends_at"`
	AutoRenewalStatus string                        `json:"auto_renewal_status"`
	Environment       string                        `json:"environment"`
	Store             string                        `json:"store"`
	ManagementURL     *string                       `json:"management_url"`
	Entitlements      listPage[entitlementResponse] `json:"entitlements"`
	PendingChanges    *pendingChanges               `json:"pending_changes"`
}

// entitlementResponse is an RC entitlement: id is opaque (entl…), lookup_key is the
// identifier we configure ("pro"), state inactive means archived.
type entitlementResponse struct {
	ID        string `json:"id"`
	LookupKey string `json:"lookup_key"`
	State     string `json:"state"`
}

type pendingChanges struct {
	Product *struct {
		ID string `json:"id"`
	} `json:"product"`
}

func activeExpiries(items []activeEntitlementResponse) map[string]time.Time {
	result := make(map[string]time.Time, len(items))
	for _, item := range items {
		if item.ExpiresAt == nil {
			continue // a lifetime grant is never an open-ended grace extension
		}
		result[item.EntitlementID] = time.UnixMilli(*item.ExpiresAt).UTC()
	}
	return result
}

func (r subscriptionResponse) domainSubscription(entitlements []entitlementResponse, active map[string]time.Time) domain.Subscription {
	productID := ""
	if r.ProductID != nil {
		productID = *r.ProductID
	}
	var expiry *time.Time
	if r.EndsAt != nil {
		value := time.UnixMilli(*r.EndsAt).UTC()
		expiry = &value
	}
	keys := make([]string, 0, len(entitlements))
	var grace *time.Time
	for _, entitlement := range entitlements {
		if entitlement.State != "active" || entitlement.LookupKey == "" {
			continue
		}
		if !slices.Contains(keys, entitlement.LookupKey) {
			keys = append(keys, entitlement.LookupKey)
		}
		if deadline, ok := active[entitlement.ID]; ok && r.Status == "in_grace_period" && (grace == nil || deadline.After(*grace)) {
			grace = &deadline
		}
	}
	productChangeID := ""
	if r.PendingChanges != nil && r.PendingChanges.Product != nil {
		productChangeID = r.PendingChanges.Product.ID
	}
	return domain.Subscription{
		ID: r.ID, ProductID: productID, EntitlementKeys: keys, Store: strings.ToLower(r.Store),
		Environment: strings.ToLower(r.Environment), State: mapStatus(r.Status), GivesAccess: r.GivesAccess,
		WillRenew: r.AutoRenewalStatus == "will_renew", ExpiresAt: expiry, GracePeriodExpiresAt: grace,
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
