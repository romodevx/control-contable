#!/usr/bin/env bash
# Table test for plan-decision.sh (PR epic gate M2). git is a stub on PATH driven by
# STUB_ANCESTOR (yes|no) and STUB_DIFF (the changed paths); every call is logged.
# Usage: scripts/deploy/plan-decision_test.sh
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
decide="$script_dir/plan-decision.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

tip=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
older=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
last=cccccccccccccccccccccccccccccccccccccccc
tag=dddddddddddddddddddddddddddddddddddddddd

mkdir -p "$work/bin"
cat >"$work/bin/git" <<'STUB'
#!/usr/bin/env bash
echo "git $*" >>"$STUB_LOG"
case "$1" in
  merge-base) [ "${STUB_ANCESTOR:-no}" = yes ] ;;
  diff) printf '%s\n' "${STUB_DIFF:-}" ;;
  *) exit 64 ;;
esac
STUB
chmod +x "$work/bin/git"

failures=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

# decide KEY=VALUE...: runs the script with those env vars; sets rc, out.
decide() {
  : >"$work/out"
  : >"$work/log"
  rc=0
  env -i PATH="$work/bin:$PATH" STUB_LOG="$work/log" GITHUB_OUTPUT="$work/out" \
    WORKFLOW_SHA="$tip" "$@" "$decide" >/dev/null 2>&1 || rc=$?
  out="$(cat "$work/out")"
}
expect() { # <desc> <environment> <sha> <build> <deploy>
  [ "$rc" = 0 ] || { fail "$1: exit $rc, want 0"; return; }
  local want="environment=$2
sha=$3
build=$4
deploy=$5"
  [ "$out" = "$want" ] || fail "$1: want [$want], got [$out]"
}
expect_fatal() { # <desc>
  [ "$rc" != 0 ] || fail "$1: want a failure, got exit 0 ($out)"
  grep -q '^deploy=true' <<<"$out" && fail "$1: must not decide to deploy"
  return 0
}
no_git() { # <desc>
  [ ! -s "$work/log" ] || fail "$1: must not call git, got: $(cat "$work/log")"
}

run_event() { decide EVENT=workflow_run REF=refs/heads/dev "$@"; }

# workflow_run
run_event RUN_SHA="$older" LAST_SHA="$last" STUB_ANCESTOR=yes STUB_DIFF=backend/main.go
expect "superseded head" staging "$older" false false
no_git "superseded head"

run_event RUN_SHA="$tip" LAST_SHA="$last" STUB_ANCESTOR=yes STUB_DIFF=backend/main.go
expect "backend change since last deploy" staging "$tip" true true
grep -q "git diff --name-only $last HEAD" "$work/log" || fail "must diff from the last deployed SHA"

run_event RUN_SHA="$tip" LAST_SHA="$last" STUB_ANCESTOR=yes \
  STUB_DIFF=$'docs/runbooks/deploy-gcp.md\nbackend/x_test.go\nbackend/internal/a/testdata/f.json\nbackend/README.md\nmobile/app.ts'
expect "tests, testdata and docs only" staging "$tip" false false

run_event RUN_SHA="$tip" LAST_SHA="$last" STUB_ANCESTOR=yes STUB_DIFF=$'docs/a.md\n.github/workflows/deploy.yml'
expect "deploy workflow change" staging "$tip" true true

run_event RUN_SHA="$tip" LAST_SHA="$last" STUB_ANCESTOR=yes STUB_DIFF=$'.github/workflows/backend.yml\ninfra/gcp/main.tf'
expect "other workflows and infra" staging "$tip" false false

run_event RUN_SHA="$tip" LAST_SHA="" STUB_ANCESTOR=yes STUB_DIFF=docs/a.md
expect "no last deployed SHA" staging "$tip" true true
no_git "no last deployed SHA"

run_event RUN_SHA="$tip" LAST_SHA=not-a-sha STUB_ANCESTOR=yes STUB_DIFF=docs/a.md
expect "malformed last SHA" staging "$tip" true true
no_git "malformed last SHA"

run_event RUN_SHA="$tip" LAST_SHA="$last" STUB_ANCESTOR=no STUB_DIFF=docs/a.md
expect "last SHA not an ancestor (rewritten history)" staging "$tip" true true

# workflow_dispatch
decide EVENT=workflow_dispatch REF=refs/heads/dev INPUT_ENV=staging
expect "staging dispatch builds the dev head" staging "$tip" true true
no_git "dispatch"

decide EVENT=workflow_dispatch REF=refs/heads/dev INPUT_ENV=staging INPUT_TAG="$tag"
expect "staging dispatch of a built tag" staging "$tag" false true

decide EVENT=workflow_dispatch REF=refs/heads/main INPUT_ENV=staging
expect_fatal "staging dispatch from main"

decide EVENT=workflow_dispatch REF=refs/heads/main INPUT_ENV=production INPUT_TAG="$tag"
expect "production promotion" production "$tag" false true

decide EVENT=workflow_dispatch REF=refs/heads/dev INPUT_ENV=production INPUT_TAG="$tag"
expect_fatal "production from dev"

decide EVENT=workflow_dispatch REF=refs/heads/main INPUT_ENV=production
expect_fatal "production without image_tag"

decide EVENT=workflow_dispatch REF=refs/heads/dev INPUT_ENV=staging INPUT_TAG=abc123
expect_fatal "short image_tag"

if [ "$failures" -gt 0 ]; then
  echo "plan-decision: $failures failure(s)"
  exit 1
fi
echo "plan-decision: all cases pass"
