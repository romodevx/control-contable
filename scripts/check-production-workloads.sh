#!/usr/bin/env bash
set -euo pipefail

dockerfile=backend/Dockerfile
terraform=infra/gcp/modules/app/main.tf

grep -Eq 'for cmd in api worker migrate; do' "$dockerfile"
if grep -q 'rcfake' "$dockerfile"; then
  echo "rcfake must not appear in the production Dockerfile" >&2
  exit 1
fi

targets=$(sed -n 's/^FROM runtime-base AS //p' "$dockerfile" | sort)
expected_targets=$(printf 'api\nmigrate\nworker')
if [[ "$targets" != "$expected_targets" ]]; then
  echo "production Dockerfile targets must be api, worker, migrate; got: $targets" >&2
  exit 1
fi

workloads=$(awk '
  /workloads = \{/ { in_workloads = 1; next }
  in_workloads && /^  }/ { exit }
  in_workloads && /^[[:space:]]+[a-z]+[[:space:]]*=/ {
    key = $1
    print key
  }
' "$terraform" | sort)
if [[ "$workloads" != "$expected_targets" ]]; then
  echo "Terraform workload keys must be api, worker, migrate; got: $workloads" >&2
  exit 1
fi

# No Terraform resource of any kind may reference the fake or its image (a separate
# google_cloud_run_v2_* resource would not appear among the workloads keys above).
if grep -rIl -e 'rcfake' -e 'Dockerfile.rcfake' infra/gcp >/dev/null; then
  echo "infra/gcp must not reference rcfake:" >&2
  grep -rIn -e 'rcfake' -e 'Dockerfile.rcfake' infra/gcp >&2
  exit 1
fi

# The fake's image must not bake APP_ENV: cmd/rcfake reads it from the runtime
# environment, which only infra/local/compose.yaml sets to dev.
if grep -Eiq '^[[:space:]]*(ENV|ARG)[[:space:]].*APP_ENV' backend/Dockerfile.rcfake; then
  echo "backend/Dockerfile.rcfake must not set APP_ENV" >&2
  exit 1
fi

# A linked package never shows up in an image's file list, so inspect the production
# binaries' dependency graphs. The Terraform CI job has no Go toolchain; there the
# same rule runs as cmd/rcfake TestProductionBinariesDoNotLinkTheFake in backend CI.
if command -v go >/dev/null 2>&1; then
  deps=$(cd backend && go list -deps ./cmd/api ./cmd/worker ./cmd/migrate)
  if grep -q 'rcfake' <<<"$deps"; then
    echo "production binaries link the RevenueCat fake:" >&2
    grep 'rcfake' <<<"$deps" >&2
    exit 1
  fi
else
  echo "go not found: dependency check left to backend CI (cmd/rcfake TestProductionBinariesDoNotLinkTheFake)"
fi
