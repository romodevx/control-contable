#!/usr/bin/env bash
# Plan-job decision: what to deploy, where, and whether to build (deploy.yml, PR epic
# gate M2). Writes environment, sha, build and deploy to $GITHUB_OUTPUT.
#
# workflow_run (a green `backend` run of a dev push; staging):
#   RUN_SHA != WORKFLOW_SHA            -> deploy=false. The run executes on the dev tip, so
#                                         its attestation would name the tip, not RUN_SHA.
#                                         backend.yml runs on EVERY dev push, so the tip has
#                                         its own run, and that run diffs from the last
#                                         deployed SHA: it deploys RUN_SHA's change too.
#   LAST_SHA usable (40-hex ancestor)  -> deploy only if LAST_SHA..HEAD touched runtime
#                                         backend code (PATTERN minus IGNORE). Diffing from
#                                         what staging runs, not HEAD^1, keeps a docs-only
#                                         tip from hiding an earlier backend change.
#   otherwise                          -> deploy (first deploy, rewritten history).
# workflow_dispatch: staging from dev (builds WORKFLOW_SHA, or promotes INPUT_TAG without
# building); production from main only, INPUT_TAG required, never builds.
#
# Env: EVENT, REF, RUN_SHA, LAST_SHA, INPUT_ENV, INPUT_TAG, WORKFLOW_SHA, GITHUB_OUTPUT;
# PATTERN and IGNORE default to the runtime-code rules below. Runs git in the checkout of
# RUN_SHA (HEAD), with full history.
set -euo pipefail

: "${EVENT:?}" "${WORKFLOW_SHA:?}" "${GITHUB_OUTPUT:?}"
REF="${REF:-}" RUN_SHA="${RUN_SHA:-}" LAST_SHA="${LAST_SHA:-}"
INPUT_ENV="${INPUT_ENV:-}" INPUT_TAG="${INPUT_TAG:-}"
# Runtime code only: tests, test data and docs never trigger a deploy.
PATTERN="${PATTERN:-^(backend/|\.github/workflows/deploy\.yml$)}"
IGNORE="${IGNORE:-(_test\.go$|/testdata/|\.md$)}"

is_sha() { printf '%s' "$1" | grep -qE '^[0-9a-f]{40}$'; }
fatal() { echo "::error::$1"; exit 1; }

deploy=true build=true
if [ "$EVENT" = workflow_run ]; then
  env=staging sha="$RUN_SHA"
  if [ "$RUN_SHA" != "$WORKFLOW_SHA" ]; then
    echo "::notice::$RUN_SHA is superseded by the dev tip $WORKFLOW_SHA: skipping. The tip's own run deploys both (it diffs from the last deployed SHA); if the tip is red, fix it or dispatch staging from dev."
    deploy=false
  elif is_sha "$LAST_SHA" && git merge-base --is-ancestor "$LAST_SHA" HEAD 2>/dev/null; then
    if ! git diff --name-only "$LAST_SHA" HEAD | grep -vE "$IGNORE" | grep -qE "$PATTERN"; then
      echo "No runtime backend change since $LAST_SHA (deployed): nothing to deploy."
      deploy=false
    fi
  else
    echo "No usable last deployed SHA (${LAST_SHA:-none}): deploying."
  fi
else
  env="$INPUT_ENV"
  if [ -n "$INPUT_TAG" ] && ! is_sha "$INPUT_TAG"; then
    fatal "image_tag must be a full 40-character commit SHA"
  fi
  if [ "$env" = production ]; then
    [ "$REF" = refs/heads/main ] || fatal "production deploys run from main only"
    [ -n "$INPUT_TAG" ] || fatal "production needs image_tag (a SHA already on staging)"
    sha="$INPUT_TAG" build=false
  else
    [ "$REF" = refs/heads/dev ] || fatal "staging deploys run from dev only"
    sha="${INPUT_TAG:-$WORKFLOW_SHA}"
    [ -z "$INPUT_TAG" ] || build=false
  fi
fi
[ "$deploy" = true ] || build=false
{
  echo "environment=$env"
  echo "sha=$sha"
  echo "build=$build"
  echo "deploy=$deploy"
} >>"$GITHUB_OUTPUT"
echo "env=$env sha=$sha build=$build deploy=$deploy"
