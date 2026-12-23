import http from 'k6/http';
import { check } from 'k6';
import { baseURL, fakeURL, users, source } from './lib/subscriptions.js';

// GET /v1/subscription and POST /v1/subscription/sync against the dev fake, one token
// per seeded user (subscriptions-seed.sh; access tokens live 15 minutes).
export const options = {
  scenarios: {
    get: {
      executor: 'constant-arrival-rate', exec: 'get',
      rate: Number(__ENV.K6_GET_RATE || 20), timeUnit: '1s', duration: __ENV.K6_RUN_DURATION || '2m',
      preAllocatedVUs: 20, maxVUs: 100,
    },
    sync: {
      executor: 'constant-arrival-rate', exec: 'sync',
      // One snapshot read costs three RevenueCat requests (customer, subscriptions,
      // aliases) and the sync share is 96 requests a minute (ADR-0019 D8), so the
      // app's global capacity is about 32 syncs a minute: 0.5 per second is "at budget".
      // Above it the API answers 429 with Retry-After by design.
      rate: Number(__ENV.K6_SYNC_RATE || 1), timeUnit: __ENV.K6_SYNC_UNIT || '2s', duration: __ENV.K6_RUN_DURATION || '2m',
      preAllocatedVUs: 10, maxVUs: 50,
    },
  },
  thresholds: {
    // PLAN-subscriptions §2.
    'http_req_duration{op:get}': ['p(95)<=100', 'p(99)<=250'],
    'http_req_duration{op:sync}': ['p(95)<=1500', 'p(99)<=4000'],
    http_req_failed: ['rate<0.001'],
    checks: ['rate>0.999'],
  },
};

// K6_SKIP_FAKE_SEED=1 reuses the fake's customers from an earlier run (a second seed would
// add a second subscription to each).
export function setup() {
  if (__ENV.K6_SKIP_FAKE_SEED) {
    return;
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
}

function headers(user, n, extra) {
  return { Authorization: `Bearer ${user.token}`, 'X-Forwarded-For': source(n), ...extra };
}

export function get() {
  const n = __ITER * 1000 + __VU;
  const user = users[n % users.length];
  const response = http.get(`${baseURL}/v1/subscription`, { headers: headers(user, n), tags: { op: 'get' } });
  check(response, { 'getSubscription answers 200': (r) => r.status === 200 });
}

export function sync() {
  const n = __ITER * 1000 + __VU;
  const user = users[n % users.length];
  // A new key per call: every call pulls the fake (a replayed key would not).
  const response = http.post(`${baseURL}/v1/subscription/sync`, null, {
    headers: headers(user, n, { 'Idempotency-Key': `k6-sync-${__VU}-${__ITER}-${Date.now()}` }),
    tags: { op: 'sync' },
  });
  check(response, { 'syncSubscription answers 200': (r) => r.status === 200 });
}
