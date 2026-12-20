#!/usr/bin/env bash
# Reduce one Artifact Analysis result to the public scan evidence (deploy.yml, PR-1
# security S2/S3). Usage: scan-summary.sh <describe.json> <image-name> <digest>
# <describe.json> is `gcloud artifacts docker images describe <ref> --show-all-metadata
# --format=json`. Prints one JSON object on stdout:
#   {image, digest, scan_status, scanned_at, recorded_at, counts: {CRITICAL, HIGH, MEDIUM, LOW}}
# and nothing else: no CVE ids, packages or versions (the repository is public; the full
# report stays in Artifact Analysis, runbook deploy-gcp §6.1).
#
# Fails closed (exit 2) when the output cannot be parsed, when the vulnerability summary
# has an unknown shape, when its CRITICAL count disagrees with the CRITICAL occurrences
# found in the output (a renamed or reshaped field must not read as "0"), or when the
# scan has no time or is older than MAX_SCAN_AGE_DAYS (N2: continuous analysis stops for
# images idle 30 days, so an old "0 CRITICAL" says nothing about today).
#
# Env: MAX_SCAN_AGE_DAYS (default 7); SCAN_NOW (ISO-8601 UTC, default now; for tests).
set -euo pipefail

readonly DEFAULT_MAX_SCAN_AGE_DAYS=7
readonly SECONDS_PER_DAY=86400
max_age_days="${MAX_SCAN_AGE_DAYS:-$DEFAULT_MAX_SCAN_AGE_DAYS}"
now="${SCAN_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
[[ "$max_age_days" =~ ^[0-9]+$ ]] || { echo "MAX_SCAN_AGE_DAYS must be a whole number of days" >&2; exit 64; }

[ "$#" = 3 ] || { echo "usage: $0 <describe.json> <image-name> <digest>" >&2; exit 64; }
file="$1" image="$2" digest="$3"

# Occurrences by structure (kind VULNERABILITY anywhere), each counted once by name.
# summary_critical: the CRITICAL count of package_vulnerability_summary in either known
# shape (gcloud: vulnerabilities.<SEVERITY>[]; API: counts[].{severity,totalCount}),
# null when the summary is absent, error on any other shape.
# shellcheck disable=SC2016 # jq program, not shell
program='
  def sev: .vulnerability.effectiveSeverity // .vulnerability.severity;
  def count_of($s): map(select(sev == $s)) | length;
  ([.. | objects | select(.kind? == "VULNERABILITY")] | unique_by(.name // tostring)) as $vulns
  | ([.. | objects | select(.kind? == "DISCOVERY")] | first) as $disc
  | (.package_vulnerability_summary) as $sum
  | (if $sum == null then null
     elif ($sum | type) != "object" then error("vulnerability summary is not an object")
     elif ($sum.vulnerabilities | type) == "object" then
       ($sum.vulnerabilities.CRITICAL // []) | if type == "array" then length
         else error("summary CRITICAL is not a list") end
     elif ($sum.counts | type) == "array" then
       [$sum.counts[] | select(.severity == "CRITICAL") | (.totalCount | tonumber)] | add // 0
     else error("unknown vulnerability summary shape") end) as $summary_critical
  | ($vulns | count_of("CRITICAL")) as $critical
  | ($disc.discovery.lastScanTime // $disc.updateTime // null) as $scanned_at
  | def epoch: sub("\\.[0-9]+"; "") | fromdateiso8601;
    if $summary_critical != null and $summary_critical != $critical then
      error("CRITICAL count mismatch: summary \($summary_critical), occurrences \($critical)")
    elif $scanned_at == null then
      error("the scan has no time: cannot tell whether it is current")
    elif (($now | epoch) - ($scanned_at | epoch)) > $max_age_seconds then
      error("stale scan from \($scanned_at): older than \($max_age_seconds / 86400) days")
    else
      { image: $image, digest: $digest,
        scan_status: ($disc.discovery.analysisStatus // "NONE"),
        scanned_at: $scanned_at,
        recorded_at: $now,
        counts: { CRITICAL: $critical, HIGH: ($vulns | count_of("HIGH")),
                  MEDIUM: ($vulns | count_of("MEDIUM")), LOW: ($vulns | count_of("LOW")) } }
    end'

if ! jq -ce --arg image "$image" --arg digest "$digest" --arg now "$now" \
  --argjson max_age_seconds "$((max_age_days * SECONDS_PER_DAY))" "$program" "$file"; then
  echo "::error::$image@$digest: vulnerability scan output could not be verified; failing closed" >&2
  exit 2
fi
