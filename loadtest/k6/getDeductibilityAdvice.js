import http from 'k6/http';
import { check } from 'k6';

const baseURL = __ENV.K6_BASE_URL;
const token = __ENV.K6_BEARER_TOKEN;
const taxpayerID = __ENV.K6_TAXPAYER_ID;
if (!/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(baseURL || '') || __ENV.K6_PROVIDER_MODE !== 'fake') {
  throw new Error('Use a localhost API and set K6_PROVIDER_MODE=fake after verifying its provider wiring');
}

export const options = {
  vus: Number(__ENV.K6_VUS || 5),
  duration: __ENV.K6_DURATION || '2m',
  thresholds: {
    http_req_duration: ['p(95)<=5000'],
    http_req_failed: ['rate<0.01'],
  },
};

export default function () {
  const idempotencyKey = `k6-advice-${__VU}-${__ITER}-${Date.now()}`;
  const response = http.post(
    `${baseURL}/v1/taxpayers/${taxpayerID}/deductibility-advice`,
    JSON.stringify({
      regime_code: '612',
      category_code: null,
      description: 'Servicio sintético de mantenimiento para el taller de prueba',
      amount_cents: 125000,
      payment_method: 'transfer',
      has_cfdi: true,
      paid_on: '2026-09-12',
    }),
    {
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': idempotencyKey,
      },
    },
  );
  check(response, { 'advice returns 200': (r) => r.status === 200 });
}
