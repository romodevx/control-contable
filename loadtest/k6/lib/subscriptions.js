// Shared guards for the subscription k6 scripts (M7-7.2). They run against a LOCAL API
// whose RevenueCat client is the dev fake (REVENUECAT_MODE=fake); never against a shared
// environment and never against RevenueCat.
import { SharedArray } from 'k6/data';

export const baseURL = __ENV.K6_BASE_URL;
export const fakeURL = __ENV.K6_RCFAKE_URL || 'http://127.0.0.1:8081';
const localHost = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

if (!localHost.test(baseURL || '') || !localHost.test(fakeURL) || __ENV.K6_REVENUECAT_MODE !== 'fake') {
  throw new Error(
    'Use a localhost API and fake (K6_BASE_URL, K6_RCFAKE_URL) and set K6_REVENUECAT_MODE=fake ' +
      'after verifying the API runs with REVENUECAT_MODE=fake',
  );
}

// Users seeded by subscriptions-seed.sh: [{ "id": "...", "token": "..." }].
export const users = new SharedArray('users', () => JSON.parse(open(__ENV.K6_SUBS_USERS)));

// Simulated client addresses: the per-client edge limit of the webhook (300/min) would
// otherwise throttle one k6 source long before 50 rps. Needs TRUSTED_PROXY_HOPS=1 on the
// local API, which reads the client address from X-Forwarded-For.
export function source(i) {
  return `198.51.100.${(i % 32) + 1}`;
}

export function fail(message) {
  throw new Error(message);
}
