package rcv2

const (
	modeFake = "fake"
	// fakeAPIKey authenticates to the dev fake, which checks only that a bearer is
	// present; it is not a RevenueCat credential.
	fakeAPIKey = "dev-fake-revenuecat" //nolint:gosec // G101: a placeholder the dev fake accepts, not a credential
)

// ModeConfig is the slice of the subscriptions configuration that picks the client.
type ModeConfig struct {
	Mode        string // REVENUECAT_MODE: live or fake
	AppEnv      string
	FakeBaseURL string // read in fake mode only
	APIKey      string
	ProjectID   string
}

// NewForMode is the one constructor the API and the worker wire (security review
// M7-2 W2): fake mode (APP_ENV=dev only) targets the dev fake; every other mode uses
// RevenueCat's fixed origin, whatever base URL the environment holds. budget is the
// shared D8 budget (NewSharedBudget over NewBudgetStore).
func NewForMode(cfg ModeConfig, budget Budget) (*Client, error) {
	if cfg.Mode == modeFake {
		apiKey := cfg.APIKey
		if apiKey == "" {
			apiKey = fakeAPIKey
		}
		return NewDevClient(cfg.AppEnv, cfg.FakeBaseURL, apiKey, cfg.ProjectID, budget)
	}
	return NewClient(cfg.APIKey, cfg.ProjectID, budget)
}
