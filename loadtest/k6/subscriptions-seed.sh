#!/usr/bin/env bash
# Seeds N users through the LOCAL API for the subscription k6 scripts and writes
# [{"id": "...", "token": "..."}] to $K6_SUBS_USERS. Local only: it refuses any base URL
# that is not localhost / 127.0.0.1. Every secret is generated here at run time; none is
# committed.
#
# Needs the API and the worker running locally (the worker delivers the dev emails, whose
# verification codes appear in its log) and jq. The verification code is read from the
# worker log file given in K6_WORKER_LOG.
set -euo pipefail

base="${K6_BASE_URL:?set K6_BASE_URL (http://127.0.0.1:PORT)}"
log="${K6_WORKER_LOG:?set K6_WORKER_LOG to the worker log file}"
out="${K6_SUBS_USERS:?set K6_SUBS_USERS to the output JSON path}"
count="${K6_SEED_USERS:-30}"
case "$base" in
  http://localhost|http://localhost:*|http://127.0.0.1|http://127.0.0.1:*) ;;
  *) echo "REFUSED: K6_BASE_URL must be localhost or 127.0.0.1, got $base" >&2; exit 1 ;;
esac

password="$(openssl rand -base64 24)"
run="$(date +%s)"
json='Content-Type: application/json'
users='[]'
for i in $(seq 1 "$count"); do
  email="k6.sub.${run}.${i}@example.com"
  source="198.51.100.$((i + 100))" # its own simulated client: past the per-client sign-up limit
  before="$(grep -c 'dev email: verification code' "$log" || true)"
  curl -fsS -o /dev/null -X POST "$base/v1/auth/register" -H "$json" -H "X-Forwarded-For: $source" \
    -d "{\"email\":\"$email\",\"accepted_documents\":[{\"kind\":\"privacy_notice_integral\",\"version\":\"v1\"},{\"kind\":\"terms\",\"version\":\"v1\"}]}"
  code=""
  for _ in $(seq 1 60); do
    if [ "$(grep -c 'dev email: verification code' "$log" || true)" -gt "$before" ]; then
      code="$(grep 'dev email: verification code' "$log" | tail -1 | jq -r .verification_code)"
      break
    fi
    sleep 1
  done
  [ -n "$code" ] || { echo "no verification code for user $i" >&2; exit 1; }
  session="$(curl -fsS -X POST "$base/v1/auth/verify-email" -H "$json" -H "X-Forwarded-For: $source" \
    -d "{\"email\":\"$email\",\"code\":\"$code\",\"password\":\"$password\",\"name\":\"K6 User $i\"}")"
  users="$(jq -c --argjson s "$session" '. + [{id: $s.user.id, token: $s.tokens.access_token}]' <<<"$users")"
done
printf '%s\n' "$users" >"$out"
echo "seeded $count users in $out (tokens live 15 minutes)"
