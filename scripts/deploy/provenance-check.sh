#!/usr/bin/env bash
# Build-job provenance check for each image name given (deploy.yml, PR-1 security S1).
# For <name>, writes <name>_digest and <name>_attest to $GITHUB_OUTPUT:
#   no <name>:$SHA in the registry      -> digest empty, attest=true (build, then attest)
#   digest whose provenance verifies    -> attest=false (nothing to do)
#   digest with no attestation at all   -> attest=true ONLY on a re-run (RUN_ATTEMPT > 1)
#                                          when an earlier attempt of THIS run recorded
#                                          pushing exactly that digest (RECORDED_DIR)
#   anything else                       -> exit 1: an attestation that fails verification
#                                          (other signer, ref or commit), an API error, or
#                                          a digest this run did not push. Never attested.
# Recovery for the fatal cases: runbooks/deploy-gcp.md §6.2.
#
# Env: REGISTRY, SHA (full commit), REPO (owner/name), RUN_ATTEMPT, RECORDED_DIR (holds
# */<name>.digest files downloaded from this run's build-digests-* artifacts; may be
# empty), GITHUB_OUTPUT. Needs docker (buildx), gh (GH_TOKEN with attestations:read).
set -euo pipefail

: "${REGISTRY:?}" "${SHA:?}" "${REPO:?}" "${RUN_ATTEMPT:?}" "${RECORDED_DIR:?}" "${GITHUB_OUTPUT:?}"

signer="$REPO/.github/workflows/deploy.yml"

# registry_digest <name>: the digest <name>:$SHA points to, or "" when the tag is absent.
# A registry error also reads as absent: the build then fails on the immutable tag push.
registry_digest() {
  docker buildx imagetools inspect "$REGISTRY/$1:$SHA" --format '{{json .Manifest}}' 2>/dev/null |
    jq -r '.digest // empty' 2>/dev/null || true
}

# verified <name> <digest>: signed by deploy.yml, from dev, built from commit $SHA.
verified() {
  gh attestation verify "oci://$REGISTRY/$1@$2" --repo "$REPO" \
    --signer-workflow "$signer" --source-ref refs/heads/dev --source-digest "$SHA" \
    >/dev/null 2>&1
}

# attestation_count <digest>: attestations stored for the digest in this repository;
# 0 on 404. Any other API failure exits: "none" and "failed" must not be confused.
attestation_count() {
  local err count
  err="$(mktemp)"
  if count=$(gh api "repos/$REPO/attestations/$1" --jq '.attestations | length' 2>"$err"); then
    rm -f "$err"
    echo "${count:-0}"
    return
  fi
  if grep -q 'HTTP 404' "$err"; then
    rm -f "$err"
    echo 0
    return
  fi
  cat "$err" >&2
  rm -f "$err"
  return 1
}

# recorded_by_this_run <name> <digest>: an earlier attempt of this run pushed <digest>.
recorded_by_this_run() {
  local file
  [ "$RUN_ATTEMPT" -gt 1 ] || return 1
  for file in "$RECORDED_DIR"/*/"$1.digest"; do
    [ -f "$file" ] || continue
    [ "$(tr -d '[:space:]' <"$file")" = "$2" ] && return 0
  done
  return 1
}

check() {
  local name="$1" digest attest count
  digest="$(registry_digest "$name")"
  if [ -z "$digest" ]; then
    attest=true
  elif verified "$name" "$digest"; then
    attest=false
  else
    if ! count="$(attestation_count "$digest")"; then
      echo "::error::$name@$digest: cannot list its attestations; refusing (runbook deploy-gcp §6.2)"
      return 1
    fi
    if [ "$count" -gt 0 ]; then
      echo "::error::$name@$digest has $count attestation(s) that fail verification (signer, ref or commit $SHA); refusing (runbook deploy-gcp §6.2)"
      return 1
    fi
    if ! recorded_by_this_run "$name" "$digest"; then
      echo "::error::$name:$SHA -> $digest has no provenance and was not pushed by this run; refusing (runbook deploy-gcp §6.2)"
      return 1
    fi
    echo "$name@$digest: pushed by an earlier attempt of this run, attestation missing: re-attesting"
    attest=true
  fi
  echo "$name: digest=${digest:-missing} attest=$attest"
  {
    echo "${name}_digest=$digest"
    echo "${name}_attest=$attest"
  } >>"$GITHUB_OUTPUT"
}

for name in "$@"; do
  check "$name"
done
