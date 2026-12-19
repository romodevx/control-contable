// Package rcfake implements the deliberately small RevenueCat v2 subset used by
// local development and tests. It does not make outbound network calls.
package rcfake

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	maxControlBody = 64 << 10
	// DefaultProjectID is the RC project id the fake serves unless NewForProject is used.
	DefaultProjectID = "proj"
)

// Fake serves the local RevenueCat v2 subset and exposes scripted scenario control.
type Fake struct {
	mu        sync.Mutex
	project   string
	customers map[string]Customer
	faults    map[string][]Fault
}

// Customer is one fake RevenueCat customer and its known aliases/subscriptions.
type Customer struct {
	ID            string
	Aliases       []string
	Subscriptions []FakeSubscription
}

// FakeSubscription is one subscription record serialized using v2 response fields.
type FakeSubscription struct {
	ID                 string
	OriginalCustomerID string
	ProductID          string
	// EntitlementLookupKey is the entitlement's lookup_key ("pro"); the fake serves
	// the opaque id EntitlementID(key) as RC does ("entl…").
	EntitlementLookupKey string
	Store                string
	Environment          string
	Status               string
	GivesAccess          bool
	EndsAt               *time.Time
	WillRenew            bool
	ManagementURL        *string
	// AccessExpiresAt overrides the customer's active entitlement expires_at (e.g. a
	// grace deadline past EndsAt). Nil means EndsAt.
	AccessExpiresAt *time.Time
}

// PurchaseRequest is the payload accepted by the dev-only control endpoint.
type PurchaseRequest struct {
	CustomerID           string    `json:"customer_id"`
	ProductID            string    `json:"product_id"`
	EntitlementLookupKey string    `json:"entitlement_lookup_key"`
	Store                string    `json:"store"`
	Environment          string    `json:"environment"`
	EndsAt               time.Time `json:"ends_at"`
}

// Fault scripts a one-shot HTTP status or latency for a matching request path.
type Fault struct {
	Status     int
	RetryAfter string
	Delay      time.Duration
}

// New constructs an empty isolated fake serving DefaultProjectID.
func New() *Fake { return NewForProject(DefaultProjectID) }

// NewForProject constructs an empty isolated fake serving project.
func NewForProject(project string) *Fake {
	return &Fake{project: project, customers: make(map[string]Customer), faults: make(map[string][]Fault)}
}

// EntitlementID is the deterministic opaque RC entitlement id the fake serves for a
// lookup_key, shaped like RC's ("entl" + 10 hex characters).
func EntitlementID(lookupKey string) string {
	sum := sha256.Sum256([]byte(lookupKey))
	return "entl" + hex.EncodeToString(sum[:])[:10]
}

func (f *Fake) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if fault, ok := f.nextFault(r.URL.Path); ok {
		if fault.Delay > 0 {
			timer := time.NewTimer(fault.Delay)
			defer timer.Stop()
			select {
			case <-r.Context().Done():
				return
			case <-timer.C:
			}
		}
		if fault.RetryAfter != "" {
			w.Header().Set("Retry-After", fault.RetryAfter)
		}
		if fault.Status > 0 {
			http.Error(w, http.StatusText(fault.Status), fault.Status)
			return
		}
	}
	if r.Method == http.MethodPost && r.URL.Path == "/_fake/purchase" {
		f.createPurchase(w, r)
		return
	}
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	project, customerID, resource, ok := parseCustomerPath(r.URL.Path)
	if !ok || project != f.project {
		http.NotFound(w, r)
		return
	}
	f.mu.Lock()
	customer, found := f.customers[customerID]
	f.mu.Unlock()
	if !found {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	switch resource {
	case "customer":
		_ = json.NewEncoder(w).Encode(map[string]any{
			"object": "customer", "id": customer.ID, "project_id": f.project,
			"active_entitlements": list(activeEntitlements(customer.Subscriptions)),
		})
	case "subscriptions":
		items := make([]map[string]any, 0, len(customer.Subscriptions))
		for _, sub := range customer.Subscriptions {
			items = append(items, sub.v2(f.project, customer.ID))
		}
		_ = json.NewEncoder(w).Encode(list(items))
	case "aliases":
		// RC lists the customer's own id among its aliases.
		ids := append([]string{customer.ID}, customer.Aliases...)
		items := make([]map[string]any, 0, len(ids))
		for _, alias := range ids {
			items = append(items, map[string]any{"object": "customer.alias", "id": alias, "created_at": 0})
		}
		_ = json.NewEncoder(w).Encode(list(items))
	default:
		http.NotFound(w, r)
	}
}

func (f *Fake) createPurchase(w http.ResponseWriter, r *http.Request) {
	r.Body = http.MaxBytesReader(w, r.Body, maxControlBody)
	var input PurchaseRequest
	if err := json.NewDecoder(r.Body).Decode(&input); err != nil {
		http.Error(w, "invalid purchase", http.StatusBadRequest)
		return
	}
	if input.CustomerID == "" || input.ProductID == "" || input.EntitlementLookupKey == "" || input.Store == "" || input.Environment == "" || input.EndsAt.IsZero() {
		http.Error(w, "missing purchase fields", http.StatusBadRequest)
		return
	}
	f.mu.Lock()
	customer := f.customers[input.CustomerID]
	if customer.ID == "" {
		customer.ID = input.CustomerID
	}
	status := "active"
	if !input.EndsAt.After(time.Now()) {
		status = "expired"
	}
	customer.Subscriptions = append(customer.Subscriptions, FakeSubscription{
		ID: fmt.Sprintf("sub_%d", time.Now().UnixNano()), OriginalCustomerID: input.CustomerID,
		ProductID: input.ProductID, EntitlementLookupKey: input.EntitlementLookupKey, Store: input.Store,
		Environment: strings.ToLower(input.Environment), Status: status, GivesAccess: status == "active", EndsAt: &input.EndsAt,
		WillRenew: true,
	})
	f.customers[input.CustomerID] = customer
	f.mu.Unlock()
	w.WriteHeader(http.StatusCreated)
}

// QueueFault adds one response fault for the next request to path.
func (f *Fake) QueueFault(path string, fault Fault) {
	f.mu.Lock()
	f.faults[path] = append(f.faults[path], fault)
	f.mu.Unlock()
}

func (f *Fake) nextFault(path string) (Fault, bool) {
	f.mu.Lock()
	defer f.mu.Unlock()
	faults := f.faults[path]
	if len(faults) == 0 {
		return Fault{}, false
	}
	fault := faults[0]
	f.faults[path] = faults[1:]
	return fault, true
}

// SetCustomer replaces a customer fixture.
func (f *Fake) SetCustomer(customer Customer) {
	f.mu.Lock()
	if customer.ID != "" {
		f.customers[customer.ID] = customer
	}
	f.mu.Unlock()
}

// Customer returns a copy of the selected customer fixture.
func (f *Fake) Customer(id string) Customer {
	f.mu.Lock()
	defer f.mu.Unlock()
	customer := f.customers[id]
	customer.Aliases = append([]string(nil), customer.Aliases...)
	customer.Subscriptions = append([]FakeSubscription(nil), customer.Subscriptions...)
	return customer
}

// MergeAliases sets the aliases returned for a customer merge scenario.
func (f *Fake) MergeAliases(customerID string, aliases []string) {
	f.mu.Lock()
	customer := f.customers[customerID]
	customer.Aliases = append([]string(nil), aliases...)
	f.customers[customerID] = customer
	f.mu.Unlock()
}

// Transfer moves source subscriptions to destination and preserves the source id.
func (f *Fake) Transfer(sourceID, destinationID string) {
	f.mu.Lock()
	defer f.mu.Unlock()
	source, destination := f.customers[sourceID], f.customers[destinationID]
	destination.ID = destinationID
	for _, sub := range source.Subscriptions {
		sub.OriginalCustomerID = sourceID
		destination.Subscriptions = append(destination.Subscriptions, sub)
	}
	source.Subscriptions = nil
	f.customers[sourceID], f.customers[destinationID] = source, destination
}

// EmitWebhook sends a bearer-authenticated body with a RevenueCat v2 HMAC signature.
func (f *Fake) EmitWebhook(ctx context.Context, target, bearer, signingSecret string, body []byte, at time.Time) (int, error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, target, strings.NewReader(string(body)))
	if err != nil {
		return 0, fmt.Errorf("rcfake webhook request: %w", err)
	}
	stamp := strconv.FormatInt(at.Unix(), 10)
	mac := hmac.New(sha256.New, []byte(signingSecret))
	_, _ = io.WriteString(mac, stamp+".")
	_, _ = mac.Write(body)
	req.Header.Set("Authorization", "Bearer "+bearer)
	req.Header.Set("X-RevenueCat-Webhook-Signature", "t="+stamp+",v1="+hex.EncodeToString(mac.Sum(nil)))
	response, err := http.DefaultClient.Do(req)
	if err != nil {
		return 0, fmt.Errorf("rcfake webhook delivery: %w", err)
	}
	defer response.Body.Close()
	_, _ = io.Copy(io.Discard, response.Body)
	return response.StatusCode, nil
}

// VerifyWebhook verifies the fake emitter's timestamped HMAC signature. It is a test
// helper only (no time window, a single v1): the production verifier (M7-3) is
// written to ADR-0019 D5 with its own tests and must never call this.
func VerifyWebhook(body []byte, secret, signature string) (bool, error) {
	parts := strings.Split(signature, ",")
	if len(parts) != 2 || !strings.HasPrefix(parts[0], "t=") || !strings.HasPrefix(parts[1], "v1=") {
		return false, errors.New("invalid webhook signature format")
	}
	stamp, err := strconv.ParseInt(strings.TrimPrefix(parts[0], "t="), 10, 64)
	if err != nil {
		return false, errors.New("invalid webhook signature timestamp")
	}
	provided, err := hex.DecodeString(strings.TrimPrefix(parts[1], "v1="))
	if err != nil {
		return false, errors.New("invalid webhook signature digest")
	}
	mac := hmac.New(sha256.New, []byte(secret))
	_, _ = io.WriteString(mac, strconv.FormatInt(stamp, 10)+".")
	_, _ = mac.Write(body)
	return hmac.Equal(provided, mac.Sum(nil)), nil
}

func parseCustomerPath(path string) (project, customerID, resource string, ok bool) {
	parts := strings.Split(strings.Trim(path, "/"), "/")
	if len(parts) == 5 && parts[0] == "v2" && parts[1] == "projects" && parts[3] == "customers" {
		return parts[2], parts[4], "customer", true
	}
	if len(parts) == 6 && parts[0] == "v2" && parts[1] == "projects" && parts[3] == "customers" && parts[5] == "subscriptions" {
		return parts[2], parts[4], "subscriptions", true
	}
	if len(parts) == 6 && parts[0] == "v2" && parts[1] == "projects" && parts[3] == "customers" && parts[5] == "aliases" {
		return parts[2], parts[4], "aliases", true
	}
	return "", "", "", false
}

func list[T any](items []T) map[string]any {
	return map[string]any{"object": "list", "items": items, "next_page": nil}
}

// activeEntitlements mirrors customer.active_entitlements: one row per entitlement
// with the latest access expiry across its access-granting subscriptions.
func activeEntitlements(subscriptions []FakeSubscription) []map[string]any {
	latest := make(map[string]time.Time)
	var order []string
	for _, sub := range subscriptions {
		expiry := sub.EndsAt
		if sub.AccessExpiresAt != nil {
			expiry = sub.AccessExpiresAt
		}
		if !sub.GivesAccess || expiry == nil || !expiry.After(time.Now()) {
			continue
		}
		id := EntitlementID(sub.EntitlementLookupKey)
		current, seen := latest[id]
		if !seen {
			order = append(order, id)
		}
		if !seen || expiry.After(current) {
			latest[id] = *expiry
		}
	}
	result := make([]map[string]any, 0, len(order))
	for _, id := range order {
		result = append(result, map[string]any{"object": "customer.active_entitlement", "entitlement_id": id, "expires_at": latest[id].UnixMilli()})
	}
	return result
}

// v2 serializes only the RevenueCat v2 subscription fields used by this module.
func (s FakeSubscription) v2(project, customerID string) map[string]any {
	var endsAt *int64
	if s.EndsAt != nil {
		value := s.EndsAt.UnixMilli()
		endsAt = &value
	}
	autoRenewal := "will_not_renew"
	if s.WillRenew {
		autoRenewal = "will_renew"
	}
	entitlement := map[string]any{
		"object": "entitlement", "project_id": project, "id": EntitlementID(s.EntitlementLookupKey),
		"lookup_key": s.EntitlementLookupKey, "display_name": s.EntitlementLookupKey, "state": "active",
	}
	return map[string]any{
		"object": "subscription", "id": s.ID, "customer_id": customerID, "original_customer_id": s.OriginalCustomerID,
		"product_id": s.ProductID, "gives_access": s.GivesAccess, "status": s.Status, "ends_at": endsAt,
		"current_period_ends_at": endsAt, "auto_renewal_status": autoRenewal, "environment": s.Environment,
		"store": s.Store, "management_url": s.ManagementURL, "entitlements": list([]map[string]any{entitlement}),
	}
}
