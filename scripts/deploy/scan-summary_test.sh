#!/usr/bin/env bash
# Table test for scan-summary.sh (PR-1 security S2, S3) against synthetic fixtures shaped
# like `gcloud artifacts docker images describe --show-all-metadata --format=json`
# (testdata/; placeholder ids such as CVE-0000-0001, no real scan data).
# Usage: scripts/deploy/scan-summary_test.sh
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
summary="$script_dir/scan-summary.sh"
data="$script_dir/testdata"
digest=sha256:1111111111111111111111111111111111111111111111111111111111111111

failures=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

# expect <fixture> <want: "STATUS CRITICAL HIGH MEDIUM" or "refuse">
expect() {
  local fixture="$1" want="$2" out got
  if out=$("$summary" "$data/$fixture" api "$digest" 2>/dev/null); then
    got=$(jq -r '"\(.scan_status) \(.counts.CRITICAL) \(.counts.HIGH) \(.counts.MEDIUM)"' <<<"$out")
    # S2: the public evidence carries no vulnerability details.
    if grep -qE 'CVE-|noteName|packageIssue|example-pkg' <<<"$out"; then
      fail "$fixture: evidence leaks vulnerability details: $out"
    fi
    [ "$(jq -r '.image + " " + .digest' <<<"$out")" = "api $digest" ] || fail "$fixture: image/digest missing: $out"
    [ "$(jq -r '.scanned_at' <<<"$out")" != null ] || fail "$fixture: scanned_at missing: $out"
  else
    got=refuse
  fi
  [ "$got" = "$want" ] || fail "$fixture: want '$want', got '$got'"
}

expect scan-clean.json "FINISHED_SUCCESS 0 0 0"
expect scan-critical.json "FINISHED_SUCCESS 1 1 1"
expect scan-high-only.json "FINISHED_SUCCESS 0 1 0"
expect scan-counts-shape.json "FINISHED_SUCCESS 1 1 0"
# S3: fail closed when the two CRITICAL sources disagree or the output cannot be parsed.
expect scan-drift.json refuse
expect scan-counts-disagree.json refuse
expect scan-unknown-summary.json refuse
expect scan-not-json.txt refuse

if [ "$failures" -gt 0 ]; then
  echo "scan-summary: $failures failure(s)"
  exit 1
fi
echo "scan-summary: all cases pass"
