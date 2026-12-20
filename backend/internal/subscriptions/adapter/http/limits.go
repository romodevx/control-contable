package subscriptionshttp

import (
	"time"

	"github.com/romodevx/control-contable/backend/internal/platform/ratelimit"
)

// WebhookBodyLimit is the webhook body bound (ADR-0019 D6: 413 past 64 KiB).
const WebhookBodyLimit = 64 << 10

// ClientLimits are the per-client limits of the module's unauthenticated operations:
// the webhook's 300 per minute (contract description), after the flag gate and
// before authentication.
var ClientLimits = map[string]ratelimit.Policy{
	"receiveRevenueCatWebhook": ratelimit.PerWindow("client_revenuecat_webhook", 300, time.Minute),
}
