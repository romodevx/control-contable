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
