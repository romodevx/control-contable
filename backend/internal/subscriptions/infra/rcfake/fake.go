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

const maxControlBody = 64 << 10

// Fake serves the local RevenueCat v2 subset and exposes scripted scenario control.
type Fake struct {
	mu        sync.Mutex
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
	EntitlementID      string
	Store              string
	Environment        string
	Status             string
	GivesAccess        bool
	EndsAt             *time.Time
	WillRenew          bool
	ManagementURL      *string
}

// PurchaseRequest is the payload accepted by the dev-only control endpoint.
type PurchaseRequest struct {
	CustomerID    string    `json:"customer_id"`
	ProductID     string    `json:"product_id"`
	EntitlementID string    `json:"entitlement_id"`
	Store         string    `json:"store"`
	Environment   string    `json:"environment"`
	EndsAt        time.Time `json:"ends_at"`
}

// Fault scripts a one-shot HTTP status or latency for a matching request path.
type Fault struct {
	Status     int
	RetryAfter string
	Delay      time.Duration
}

// New constructs an empty isolated fake.
func New() *Fake {
	return &Fake{customers: make(map[string]Customer), faults: make(map[string][]Fault)}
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
	if !ok || project != "proj" {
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
		_ = json.NewEncoder(w).Encode(map[string]any{"id": customer.ID, "active_entitlements": map[string]any{"items": activeEntitlements(customer.Subscriptions)}})
	case "subscriptions":
		_ = json.NewEncoder(w).Encode(map[string]any{"items": customer.Subscriptions, "next_page": nil})
	case "aliases":
		items := make([]map[string]string, 0, len(customer.Aliases))
		for _, alias := range customer.Aliases {
			items = append(items, map[string]string{"id": alias})
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"items": items, "next_page": nil})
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
	if input.CustomerID == "" || input.ProductID == "" || input.EntitlementID == "" || input.Store == "" || input.Environment == "" || input.EndsAt.IsZero() {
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
		ProductID: input.ProductID, EntitlementID: input.EntitlementID, Store: input.Store,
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

// VerifyWebhook verifies the fake emitter's timestamped HMAC signature.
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

func activeEntitlements(subscriptions []FakeSubscription) []map[string]any {
	var result []map[string]any
	for _, sub := range subscriptions {
		if !sub.GivesAccess || sub.EndsAt == nil {
			continue
		}
		result = append(result, map[string]any{"entitlement_id": sub.EntitlementID, "expires_at": sub.EndsAt.UnixMilli()})
	}
	return result
}

// MarshalJSON writes only the RevenueCat v2 subscription fields used by this module.
func (s FakeSubscription) MarshalJSON() ([]byte, error) {
	var endsAt *int64
	if s.EndsAt != nil {
		value := s.EndsAt.UnixMilli()
		endsAt = &value
	}
	autoRenewal := "will_not_renew"
	if s.WillRenew {
		autoRenewal = "will_renew"
	}
	return json.Marshal(map[string]any{
		"id": s.ID, "original_customer_id": s.OriginalCustomerID, "product_id": s.ProductID,
		"gives_access": s.GivesAccess, "status": s.Status, "ends_at": endsAt,
		"auto_renewal_status": autoRenewal, "environment": s.Environment, "store": s.Store,
		"management_url": s.ManagementURL, "entitlements": map[string]any{"items": []map[string]string{{"id": s.EntitlementID, "state": "active"}}},
	})
}
