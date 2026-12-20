#!/usr/bin/env bash
# Table test for provenance-check.sh (PR-1 security S1). docker and gh are stubs on PATH,
# driven by STUB_* variables; nothing reaches a registry or GitHub.
# Usage: scripts/deploy/provenance-check_test.sh
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
check="$script_dir/provenance-check.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

sha=0123456789abcdef0123456789abcdef01234567
digest=sha256:1111111111111111111111111111111111111111111111111111111111111111
other=sha256:2222222222222222222222222222222222222222222222222222222222222222

# Stubs. docker: imagetools inspect prints STUB_DIGEST as a manifest (nothing = missing).
# gh: `attestation verify` exits per STUB_VERIFY (ok|fail); `api` answers per STUB_API
# (404|error|<count>). Every gh call is logged for assertions on its flags.
mkdir -p "$work/bin"
cat >"$work/bin/docker" <<'STUB'
#!/usr/bin/env bash
[ -n "${STUB_DIGEST:-}" ] || { echo "ERROR: not found" >&2; exit 1; }
printf '{"digest":"%s"}\n' "$STUB_DIGEST"
STUB
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >>"$STUB_LOG"
case "$1 $2" in
  "attestation verify") [ "${STUB_VERIFY:-fail}" = ok ] ;;
  api*)
    case "${STUB_API:-404}" in
      404) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
      error) echo "gh: Server Error (HTTP 502)" >&2; exit 1 ;;
      *) echo "$STUB_API" ;;
    esac ;;
  *) exit 64 ;;
esac
STUB
chmod +x "$work/bin/docker" "$work/bin/gh"

failures=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

# run <attempt> <recorded digest or ""> ; sets rc, out
run() {
  local attempt="$1" recorded="$2"
  rm -rf "$work/recorded" "$work/out" "$work/log"
  mkdir -p "$work/recorded/build-digests-1"
  [ -z "$recorded" ] || printf '%s\n' "$recorded" >"$work/recorded/build-digests-1/api.digest"
  : >"$work/out"
  : >"$work/log"
  rc=0
  PATH="$work/bin:$PATH" STUB_LOG="$work/log" GITHUB_OUTPUT="$work/out" \
    REGISTRY=reg.example/p/r SHA="$sha" REPO=owner/repo RUN_ATTEMPT="$attempt" \
    RECORDED_DIR="$work/recorded" "$check" api >/dev/null 2>&1 || rc=$?
  out="$(cat "$work/out")"
}

expect_ok() { # <desc> <want_attest> <want_digest>
  [ "$rc" = 0 ] || { fail "$1: exit $rc, want 0"; return; }
  grep -qx "api_attest=$2" <<<"$out" || fail "$1: want api_attest=$2, got: $out"
  grep -qx "api_digest=$3" <<<"$out" || fail "$1: want api_digest=$3, got: $out"
}
expect_fatal() { # <desc>
  [ "$rc" != 0 ] || fail "$1: want a failure, got exit 0 ($out)"
  if grep -q 'api_attest=true' <<<"$out"; then fail "$1: must not request an attestation"; fi
}

# 1. No image yet: build it, then attest the new digest.
STUB_DIGEST="" STUB_VERIFY=fail STUB_API=404
export STUB_DIGEST STUB_VERIFY STUB_API
run 1 ""
expect_ok "missing image" true ""

# 2. Image present and verified: nothing to build or attest.
STUB_DIGEST="$digest" STUB_VERIFY=ok
run 1 ""
expect_ok "verified image" false "$digest"
grep -q -- "--source-digest $sha" "$work/log" || fail "verify must bind the commit (--source-digest)"
grep -q -- "--source-ref refs/heads/dev" "$work/log" || fail "verify must bind the ref (--source-ref)"
grep -q -- "--signer-workflow owner/repo/.github/workflows/deploy.yml" "$work/log" ||
  fail "verify must bind the signer workflow"

# 3. Tag present, attestation from another signer (verification fails, one exists): fatal.
STUB_VERIFY=fail STUB_API=1
run 2 "$digest"
expect_fatal "attestation from another signer"

# 4. No attestation, digest pushed by an earlier attempt of this run: re-attest it.
STUB_API=404
run 2 "$digest"
expect_ok "re-run after a failed attestation" true "$digest"

# 5. No attestation and no record of this run pushing it (a pre-created tag): fatal.
run 2 ""
expect_fatal "unattested digest not pushed by this run"

# 6. Recorded digest differs from the registry's (tag repointed or raced): fatal.
run 2 "$other"
expect_fatal "recorded digest differs"

# 7. First attempt never re-attests, even with a matching record.
run 1 "$digest"
expect_fatal "first attempt with an unattested digest"

# 8. Attestations API error: cannot tell "none" from "failed", so fatal.
STUB_API=error
run 2 "$digest"
expect_fatal "attestations API error"

# 9. Empty attestation list (200, zero) counts as none.
STUB_API=0
run 2 "$digest"
expect_ok "empty attestation list" true "$digest"

if [ "$failures" -gt 0 ]; then
  echo "provenance-check: $failures failure(s)"
  exit 1
fi
echo "provenance-check: all cases pass"
