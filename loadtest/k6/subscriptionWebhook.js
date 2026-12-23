import http from 'k6/http';
import crypto from 'k6/crypto';
import { check } from 'k6';
import { baseURL, fakeURL, users, source } from './lib/subscriptions.js';

// POST /v1/webhooks/revenuecat at 50 rps against the dev fake. The bearer and the HMAC
// secret are generated at run time by whoever starts the API and passed in the
// environment; the repository holds none.
const bearer = __ENV.K6_WEBHOOK_BEARER;
const signingSecret = __ENV.K6_WEBHOOK_SIGNING_SECRET;
if (!bearer || !signingSecret) {
  throw new Error('Set K6_WEBHOOK_BEARER and K6_WEBHOOK_SIGNING_SECRET to the values the local API runs with');
}

export const options = {
  scenarios: {
    webhook: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.K6_RATE || 50),
      timeUnit: '1s',
      duration: __ENV.K6_RUN_DURATION || '5m',
      preAllocatedVUs: 100,
      maxVUs: 400,
    },
  },
  thresholds: {
    // PLAN-subscriptions §2: webhook p95 <= 1.5 s, p99 <= 4 s; 0 % 5xx.
    http_req_duration: ['p(95)<=1500', 'p(99)<=4000'],
    http_req_failed: ['rate<0.001'],
    checks: ['rate>0.999'],
  },
};

// setup gives every user an active sandbox monthly subscription in the fake, so each
// event's pull finds a customer.
// K6_SKIP_FAKE_SEED=1 reuses the fake's customers from an earlier run (a second seed would
// add a second subscription to each).
export function setup() {
  // Event ids carry the run id: a second run must not replay the first one's ids.
  const runId = Date.now().toString(36);
  if (__ENV.K6_SKIP_FAKE_SEED) {
    return { runId };
  }
  const endsAt = new Date(Date.now() + 6 * 3600 * 1000).toISOString();
  for (const user of users) {
    const res = http.post(
      `${fakeURL}/_fake/purchase`,
      JSON.stringify({
        customer_id: user.id, product_id: 'kt_pro_monthly', entitlement_lookup_key: 'pro',
        store: 'app_store', environment: 'sandbox', ends_at: endsAt,
      }),
      { headers: { 'Content-Type': 'application/json' } },
    );
    if (res.status !== 201) {
      throw new Error(`fake purchase for a seeded user answered ${res.status}`);
    }
  }
  return { runId };
}

const types = ['INITIAL_PURCHASE', 'RENEWAL', 'CANCELLATION', 'BILLING_ISSUE'];

export default function (data) {
  const n = __ITER * 1000 + __VU;
  const user = users[n % users.length];
  // One delivery in ten replays a recent event id: the duplicate path costs one insert.
  const replay = n % 10 === 0 && __ITER > 0;
  const eventId = replay ? `k6-${data.runId}-${__VU}-${__ITER - 1}` : `k6-${data.runId}-${__VU}-${__ITER}`;
  const body = JSON.stringify({
    api_version: '1.0',
    event: {
      id: eventId,
      type: types[n % types.length],
      app_user_id: user.id,
      aliases: [user.id],
      environment: 'SANDBOX',
      event_timestamp_ms: Date.now(),
      product_id: 'kt_pro_monthly',
    },
  });
  const timestamp = Math.floor(Date.now() / 1000);
  const signature = crypto.hmac('sha256', signingSecret, `${timestamp}.${body}`, 'hex');
  const response = http.post(`${baseURL}/v1/webhooks/revenuecat`, body, {
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${bearer}`,
      'X-RevenueCat-Webhook-Signature': `t=${timestamp},v1=${signature}`,
      'X-Forwarded-For': source(n),
    },
  });
  check(response, { 'webhook answers 200': (r) => r.status === 200 });
}
