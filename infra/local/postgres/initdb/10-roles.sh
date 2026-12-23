#!/usr/bin/env bash
# Runs once, on an empty data directory (docker-entrypoint-initdb.d).
# Passes the role passwords to psql as variables so they never appear in a file.
set -euo pipefail

psql --no-psqlrc -v ON_ERROR_STOP=1 \
  --username "$POSTGRES_USER" \
  --dbname "$POSTGRES_DB" \
  -v db_name="$KT_DB_NAME" \
  -v kt_owner_password="$KT_OWNER_PASSWORD" \
  -v kt_app_password="$KT_APP_PASSWORD" \
  -v kt_webhook_password="$KT_WEBHOOK_PASSWORD" \
  -v kt_worker_password="$KT_WORKER_PASSWORD" \
  -f /bootstrap/roles.sql
