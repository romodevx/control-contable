#!/usr/bin/env bash
# Table test for last-deployed-sha.sh (PR epic gate M2). gh is a stub on PATH that answers
# `run list` / `run view` by applying the caller's -q filter (with jq) to synthetic runs;
# nothing reaches GitHub.
#
# The job name is NOT hardcoded here: the finder's JOB_NAME is deploy.yml's top-level
# STAGING_DEPLOY_JOB, and the fixture jobs carry the deploy job's `name:` template from
# deploy.yml rendered for staging. Renaming either one makes "finds the deployed run"
# return nothing and fail this test.
# Usage: scripts/deploy/last-deployed-sha_test.sh
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
finder="$script_dir/last-deployed-sha.sh"
workflow="$script_dir/../../.github/workflows/deploy.yml"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
fail() { echo "FAIL: $1"; failures=$((failures + 1)); }

# The single source of the name, and the job it must match.
job_name="$(sed -nE 's/^  STAGING_DEPLOY_JOB: *//p' "$workflow" | tr -d "'\"")"
job_template="$(sed -n '/^  deploy:$/,/^    name:/p' "$workflow" | sed -nE 's/^    name: *//p')"
rendered="${job_template//\$\{\{ needs.plan.outputs.environment \}\}/staging}"
[ -n "$job_name" ] || fail "deploy.yml has no top-level env STAGING_DEPLOY_JOB"
[ -n "$job_template" ] || fail "deploy.yml has no deploy job name"

old=1111111111111111111111111111111111111111
new=2222222222222222222222222222222222222222

# Stub: fixtures live in $STUB_DIR: runs.json (the list) and run-<id>.json (each view).
mkdir -p "$work/bin"
cat >"$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >>"$STUB_LOG"
q="" id=""
case "$1 $2" in
  "run list") file="$STUB_DIR/runs.json" ;;
  "run view") id="$3"; file="$STUB_DIR/run-$id.json" ;;
  *) exit 64 ;;
esac
while [ $# -gt 0 ]; do
  [ "$1" = -q ] && q="$2"
  shift
done
[ -f "$file" ] || { echo "gh: run $id not found" >&2; exit 1; }
jq -r "$q" "$file"
STUB
chmod +x "$work/bin/gh"

# run_view <id> <sha> <job name> <conclusion>: one deploy run's view fixture.
run_view() {
  jq -n --arg sha "$2" --arg name "$3" --arg c "$4" \
    '{displayTitle: ("deploy staging " + $sha), jobs: [{name: "Decide what to deploy", conclusion: "success"}, {name: $name, conclusion: $c}]}' \
    >"$work/fix/run-$1.json"
}
runs() { # <ids...> newest first
  printf '%s\n' "$@" | jq -R 'tonumber | {databaseId: .}' | jq -s . >"$work/fix/runs.json"
}

# find; sets rc, sha
find_sha() {
  : >"$work/out"
  : >"$work/log"
  rc=0
  PATH="$work/bin:$PATH" STUB_LOG="$work/log" STUB_DIR="$work/fix" GITHUB_OUTPUT="$work/out" \
    REPO=owner/repo JOB_NAME="$job_name" RUNS_TO_SCAN=30 "$finder" >/dev/null 2>&1 || rc=$?
  sha="$(sed -n 's/^sha=//p' "$work/out")"
}

reset() { rm -rf "$work/fix"; mkdir -p "$work/fix"; }

# 1. Known fixture: newest run skipped its deploy job, the one before deployed $old.
#    This is the coupling check: it fails if the finder returns nothing.
reset
runs 30 20
run_view 30 "$new" "$rendered" skipped
run_view 20 "$old" "$rendered" success
find_sha
[ "$rc" = 0 ] || fail "known fixture: exit $rc"
[ "$sha" = "$old" ] || fail "known fixture: want $old, got '${sha}' (JOB_NAME '$job_name' vs job '$rendered')"
grep -q -- "--status success" "$work/log" || fail "must list successful runs only"
grep -q -- "--branch dev" "$work/log" || fail "must list dev runs only"

# 2. The newest deployed run wins.
reset
runs 30 20
run_view 30 "$new" "$rendered" success
run_view 20 "$old" "$rendered" success
find_sha
[ "$sha" = "$new" ] || fail "newest deployed: want $new, got '$sha'"

# 3. No run deployed (every deploy job skipped): none found, exit 0 (plan then deploys).
reset
runs 30
run_view 30 "$new" "$rendered" skipped
find_sha
if [ "$rc" != 0 ] || [ -n "$sha" ]; then fail "nothing deployed: want empty sha and exit 0, got rc=$rc sha='$sha'"; fi

# 4. A run view that errors is skipped, not fatal.
reset
runs 40 20
run_view 20 "$old" "$rendered" success
find_sha
[ "$sha" = "$old" ] || fail "unreadable run: want $old, got '$sha'"

# 5. No runs at all.
reset
echo '[]' >"$work/fix/runs.json"
find_sha
if [ "$rc" != 0 ] || [ -n "$sha" ]; then fail "no runs: want empty sha and exit 0, got rc=$rc sha='$sha'"; fi

if [ "$failures" -gt 0 ]; then
  echo "last-deployed-sha: $failures failure(s)"
  exit 1
fi
echo "last-deployed-sha: all cases pass"
