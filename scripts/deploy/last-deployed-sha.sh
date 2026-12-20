#!/usr/bin/env bash
# Plan-job finder for the last SHA deployed to staging (deploy.yml, PR epic gate M2).
# Walks the newest successful deploy.yml runs on dev and stops at the first whose staging
# deploy job ($JOB_NAME) succeeded: a run that decided deploy=false also succeeds, with
# that job skipped. The SHA is the run name's last word (deploy.yml run-name).
# Writes sha=<40-hex or empty> to $GITHUB_OUTPUT; empty means "none found", which the
# decision (plan-decision.sh) treats as "deploy".
#
# Env: REPO (owner/name), JOB_NAME (deploy.yml STAGING_DEPLOY_JOB, the rendered name of
# the deploy job for staging), RUNS_TO_SCAN, GITHUB_OUTPUT. Needs gh (GH_TOKEN with
# actions:read).
set -euo pipefail

: "${REPO:?}" "${JOB_NAME:?}" "${RUNS_TO_SCAN:?}" "${GITHUB_OUTPUT:?}"
export JOB_NAME # read by the jq filter below as env.JOB_NAME

sha=""
for run in $(gh run list --repo "$REPO" --workflow deploy.yml --branch dev \
  --status success --limit "$RUNS_TO_SCAN" --json databaseId -q '.[].databaseId'); do
  conclusion=$(gh run view "$run" --repo "$REPO" --json jobs \
    -q '.jobs[] | select(.name == env.JOB_NAME) | .conclusion' 2>/dev/null || true)
  if [ "$conclusion" = success ]; then
    sha=$(gh run view "$run" --repo "$REPO" --json displayTitle -q '.displayTitle | split(" ") | last')
    break
  fi
done
echo "sha=$sha" >>"$GITHUB_OUTPUT"
echo "last deployed to staging: ${sha:-none found}"
