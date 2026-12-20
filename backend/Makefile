GO            ?= go
GOLANGCI_LINT ?= golangci-lint
# Pinned scanner; CI and local runs use the same version (bump via PR, two-week rule).
GOVULNCHECK   := golang.org/x/vuln/cmd/govulncheck@v1.8.0
PKGS          := ./...
GEN_DIR       := adapter/http/gen
GEN_FILES     := $(GEN_DIR)/*.gen.go
# Extra `go test` flags, e.g. GOTEST_FLAGS="-covermode=atomic -coverprofile=coverage.out" in CI.
GOTEST_FLAGS  ?=
# Coverage gate (P0-19): business logic only; generated code and commands are left out.
COVER_PROFILE ?= coverage.out
COVER_MIN     ?= 80
# Anchored to the module path: only the top-level cmd/ and the generated server are left
# out, never a business package that happens to have a cmd/ or gen/ directory (P0-30).
COVER_EXCLUDE ?= ^github.com/romodevx/control-contable/backend/(adapter/http/gen|cmd)/

.DEFAULT_GOAL := check

.PHONY: check fmt fmt-check lint test golden test-integration test-contract cover cover-check vuln tidy generate codegen-check init-env db-up db-down db-reset db-roles-check rcfake-up migrate-up migrate-down migrate-status flags api worker backfill-withholdings access-key-rotate db-psql-app

## check: fmt-check + lint + unit tests (what CI runs)
check: fmt-check lint test

## fmt: format code (gofmt + goimports, as configured in .golangci.yml)
fmt:
	$(GOLANGCI_LINT) fmt

## fmt-check: fail if any file needs gofmt
fmt-check:
	@out="$$(gofmt -l .)"; if [ -n "$$out" ]; then echo "gofmt needed:"; echo "$$out"; exit 1; fi

## lint: golangci-lint v2 (depguard Dependency Rule, forbidigo float/time.Now bans, gosec)
lint:
	$(GOLANGCI_LINT) run $(PKGS)

## test: unit tests, including the internal/archtest Dependency Rule check
test:
	$(GO) test -race -count=1 $(GOTEST_FLAGS) $(PKGS)

## golden: the tax engine golden gate, verbose: every skip reason and pending_strategy count
## (the same tests already gate `make test`; there is no update flag, PLAN M5-07)
golden:
	$(GO) test -count=1 -v -run '^TestGolden' ./internal/taxengine/

## test-integration: tests behind the `integration` build tag (real PostgreSQL via testcontainers-go; needs Docker), contract tests included
test-integration:
	$(GO) test -race -count=1 -tags=integration $(GOTEST_FLAGS) $(PKGS)

## test-contract: only the contract suites (responses vs ../docs/api/openapi.yaml + coverage meta-test; needs Docker)
test-contract:
	$(GO) test -race -count=1 -tags=integration -run 'Contract' $(PKGS)

## cover: unit tests with a coverage summary
cover:
	$(GO) test -count=1 -coverprofile=coverage.out $(PKGS)
	$(GO) tool cover -func=coverage.out | tail -1

## cover-check: fail if COVER_PROFILE's business-logic coverage (COVER_EXCLUDE left out) is below COVER_MIN%
cover-check:
	$(GO) run ./cmd/covergate -profile '$(COVER_PROFILE)' -min $(COVER_MIN) -exclude '$(COVER_EXCLUDE)'

## vuln: govulncheck (pinned) over every package; fails on vulnerabilities reachable from our code
vuln:
	$(GO) run $(GOVULNCHECK) $(PKGS)

## tidy: go mod tidy
tidy:
	$(GO) mod tidy

## generate: regenerate adapter/http/gen from ../docs/api/openapi.yaml (oapi-codegen strict std-http server + flag map)
generate:
	$(GO) generate ./$(GEN_DIR)/...

## codegen-check: regenerate and fail if any *.gen.go differs from what is committed (drift check; hand-written files in GEN_DIR are not judged)
codegen-check: generate
	@out="$$(git status --porcelain -- '$(GEN_FILES)')"; if [ -n "$$out" ]; then \
		echo "adapter/http/gen is out of date with docs/api/openapi.yaml; run 'make generate' and commit:"; \
		echo "$$out"; git --no-pager diff --stat -- '$(GEN_FILES)'; exit 1; fi

# ---- Local stack (LOCAL ONLY; infra/local) ---------------------------------------------

LOCAL_DIR    := ../infra/local
LOCAL_ENV    := $(LOCAL_DIR)/.env
COMPOSE      := docker compose -f $(LOCAL_DIR)/compose.yaml --env-file $(LOCAL_ENV)
ASSERT_LOCAL := $(LOCAL_DIR)/scripts/assert-local.sh $(LOCAL_ENV)
RUNTIME_ROLES := cc_app cc_webhook cc_worker

# First run only: random passwords (never the well-known placeholders), mode 0600. The
# roles get them when the data volume is first initialised; an older volume keeps its old
# passwords, so run `make db-reset` after deleting .env.
$(LOCAL_ENV):
	$(LOCAL_DIR)/scripts/init-env.sh $(LOCAL_DIR)/.env.example $@
	@echo "created $@ with random local passwords"

## init-env: create infra/local/.env with random local passwords if it does not exist (db-up does it too)
init-env: $(LOCAL_ENV)

## db-up: start local postgres 18 (loopback only) and wait until healthy
db-up: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	$(COMPOSE) up -d --wait postgres

## rcfake-up: start the dev-only RevenueCat REST v2 fake on loopback port 8081
rcfake-up: $(LOCAL_ENV)
	$(COMPOSE) up -d --build rcfake

## db-down: stop the local stack, keeping its data volume
db-down: $(LOCAL_ENV)
	$(COMPOSE) down

## db-reset: LOCAL ONLY. Destroy the data volume and re-bootstrap roles from scratch
db-reset: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	$(COMPOSE) down --volumes
	$(COMPOSE) up -d --wait postgres

## db-roles-check: connect over TCP as each runtime role and assert NOSUPERUSER/NOBYPASSRLS/NOREPLICATION/no memberships/not owner/no maintenance-DB access
# PGPASSWORD is exported and passed to `exec -e` by name, so it never appears on an argv.
db-roles-check: $(LOCAL_ENV)
	@set -e; . $(LOCAL_ENV); for role in $(RUNTIME_ROLES); do \
	  case $$role in cc_app) pw=$$CC_APP_PASSWORD;; cc_webhook) pw=$$CC_WEBHOOK_PASSWORD;; cc_worker) pw=$$CC_WORKER_PASSWORD;; esac; \
	  PGPASSWORD="$$pw"; export PGPASSWORD; \
	  $(COMPOSE) exec -T -e PGPASSWORD postgres \
	    psql --no-psqlrc -h 127.0.0.1 -U $$role -d "$${CC_DB_NAME:-control_contable}" -f /bootstrap/check-runtime-role.sql; \
	done

## db-psql-app: LOCAL ONLY. Run SQL from stdin as cc_app (RLS applies), e.g. the docs/runbooks/auth.md procedures; PSQL_ARGS="-v user_id=…"
# Same password handling as db-roles-check. Shared environments run the same SQL as cc_app
# through their own connection (see docs/runbooks/auth.md), never through this target.
db-psql-app: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@set -e; . $(LOCAL_ENV); PGPASSWORD="$$CC_APP_PASSWORD"; export PGPASSWORD; \
	  $(COMPOSE) exec -T -e PGPASSWORD postgres \
	    psql --no-psqlrc -v ON_ERROR_STOP=1 -h 127.0.0.1 -U cc_app -d "$${CC_DB_NAME:-control_contable}" $(PSQL_ARGS)

# Owner URL for cmd/migrate on the LOCAL stack only, built from infra/local/.env inside the
# recipe so the password never appears in make's output. Shared environments set
# MIGRATE_DATABASE_URL from the secret manager instead.
MIGRATE = set -e; . $(LOCAL_ENV); \
	APP_ENV=dev MIGRATE_DATABASE_URL="postgres://cc_owner:$${CC_OWNER_PASSWORD}@$${CC_DB_HOST}:$${CC_DB_PORT}/$${CC_DB_NAME}?sslmode=disable" \
	$(GO) run ./cmd/migrate

## migrate-up: LOCAL ONLY. Apply every pending goose migration as cc_owner
migrate-up: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(MIGRATE) up

## migrate-down: LOCAL ONLY. Roll back the most recent migration as cc_owner
migrate-down: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(MIGRATE) down

## migrate-status: LOCAL ONLY. List migrations as applied or pending
migrate-status: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(MIGRATE) status

# Owner URL for cmd/flags on the LOCAL stack only (same construction as MIGRATE). Shared
# environments set DATABASE_URL_OWNER from the secret manager instead.
FLAGS = set -e; . $(LOCAL_ENV); \
	APP_ENV=dev DATABASE_URL_OWNER="postgres://cc_owner:$${CC_OWNER_PASSWORD}@$${CC_DB_HOST}:$${CC_DB_PORT}/$${CC_DB_NAME}?sslmode=disable" \
	$(GO) run ./cmd/flags

# Runtime URLs for cmd/api and cmd/worker on the LOCAL stack only, built from
# infra/local/.env inside the recipe (passwords never echoed). API_PORT 3000 is
# control-contable's slot in the project registry (8080, the config default for
# Cloud Run, is often taken locally).
API_PORT ?= 3000
RUN_ENV  = set -e; . $(LOCAL_ENV); APP_ENV=dev
DB_URL   = postgres://$(1):$${$(2)}@$${CC_DB_HOST}:$${CC_DB_PORT}/$${CC_DB_NAME}?sslmode=disable

## api: LOCAL ONLY. Run cmd/api (APP_ENV=dev, PORT=API_PORT) as cc_app against the local stack
api: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(RUN_ENV) PORT=$(API_PORT) DATABASE_URL="$(call DB_URL,cc_app,CC_APP_PASSWORD)" \
		SUBSCRIPTIONS_DATABASE_URL="$(call DB_URL,cc_webhook,CC_WEBHOOK_PASSWORD)" \
		AUTH_EMAIL_PEPPER="$${CC_AUTH_EMAIL_PEPPER}" AUTH_EMAIL_KEY="$${CC_AUTH_EMAIL_KEY}" \
		AUTH_CODE_KEY="$${CC_AUTH_CODE_KEY}" AUTH_ACCESS_TOKEN_KEY="$${CC_AUTH_ACCESS_TOKEN_KEY}" \
		AUTH_ACCESS_TOKEN_KEY_ID="$${CC_ACCESS_TOKEN_KEY_ID:-k1}" AUTH_OUTBOX_KEY="$${CC_AUTH_OUTBOX_KEY}" \
		AUTH_ACCESS_TOKEN_PREVIOUS_KEY="$${CC_AUTH_ACCESS_TOKEN_PREVIOUS_KEY:-}" \
		AUTH_ACCESS_TOKEN_PREVIOUS_KEY_ID="$${CC_ACCESS_TOKEN_PREVIOUS_KEY_ID:-}" \
		RFC_ENC_KEY="$${CC_RFC_ENC_KEY:-}" RFC_INDEX_PEPPER="$${CC_RFC_INDEX_PEPPER:-}" \
		PUSH_TOKEN_ENC_KEY="$${CC_PUSH_TOKEN_ENC_KEY:-}" PUSH_TOKEN_INDEX_PEPPER="$${CC_PUSH_TOKEN_INDEX_PEPPER:-}" \
		$(GO) run ./cmd/api

## access-key-rotate: LOCAL ONLY. New access-token signing key + kid in infra/local/.env; the old one only verifies (restart make api)
access-key-rotate: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(LOCAL_DIR)/scripts/rotate-access-key.sh $(LOCAL_ENV)

## worker: LOCAL ONLY. Run cmd/worker (APP_ENV=dev) as cc_worker against the local stack
worker: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(RUN_ENV) DATABASE_URL="$(call DB_URL,cc_worker,CC_WORKER_PASSWORD)" \
		SUBSCRIPTIONS_DATABASE_URL="$(call DB_URL,cc_webhook,CC_WEBHOOK_PASSWORD)" AUTH_OUTBOX_KEY="$${CC_AUTH_OUTBOX_KEY}" \
		$(GO) run ./cmd/worker

## backfill-withholdings: LOCAL ONLY. WH-08 backfill as cc_worker: dry run; ARGS="-apply" writes
backfill-withholdings: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(RUN_ENV) DATABASE_URL="$(call DB_URL,cc_worker,CC_WORKER_PASSWORD)" $(GO) run ./cmd/backfill-withholdings $(ARGS)

## flags: LOCAL ONLY. Module flag admin as cc_owner, e.g. make flags ARGS="list" | ARGS="enable module_auth" | ARGS="apply-preset demo_core"
flags: $(LOCAL_ENV)
	@$(ASSERT_LOCAL)
	@$(FLAGS) $(or $(ARGS),list)
