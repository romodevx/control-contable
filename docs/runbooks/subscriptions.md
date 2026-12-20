# Runbook: subscriptions (`module_subscriptions`)

Decisions: [ADR-0019](../adr/0019-subscriptions-revenuecat.md). Threat model:
[threat-model-M7-subscriptions.md](../security/threat-model-M7-subscriptions.md). This page grows
with M7; M7-7.4 completes it (key rotation, RevenueCat outage, alias-conflict resolution,
re-enable, backlog).

## Comped entitlements (`cmd/comp`)

`comp` is complimentary `pro` for demos, QA, App Review and support goodwill (ADR-0019 D10).

```text
comp grant  -user <uuid> (-until YYYY-MM-DD | -forever) -reason <text> [-apply] [-confirm <env>] [-confirm-forever <uuid>]
comp revoke -user <uuid> -reason <text> [-apply] [-confirm <env>]
comp list
```

| | |
|---|---|
| Login | The operator's **own** database login in `COMP_DATABASE_URL`: a Cloud SQL IAM database user through the Cloud SQL Auth Proxy with IAM authentication in shared environments (grants: [deploy-gcp.md](deploy-gcp.md)); `cc_comp_operator` locally. Never a runtime or owner login: the command refuses a superuser, BYPASSRLS or owner login |
| Role | Every statement runs after `SET LOCAL ROLE cc_comp_admin`, whose policy admits only the named user's `comp` row |
| Operator | The audit row records PostgreSQL's `session_user`, never `$USER` or a flag |
| Environment | `APP_ENV` (`dev`, `staging`, `production`); `PUSH_TOKEN_INDEX_PEPPER` outside dev, for the keyed user hash of the log line |

Rules the command enforces:

- **Dry run by default.** `grant` and `revoke` print the effect and write nothing until `-apply`.
- **Typed confirmation.** Writing anywhere but a dev database on a loopback or socket host needs
  `-confirm=<APP_ENV>` typed exactly (`-confirm=production`). The Auth Proxy listens on
  loopback, so production through the proxy still needs it. A `-confirm` that does not match
  `APP_ENV` refuses everywhere.
- **Dates.** `-until 2027-01-31` grants through the end of that UTC day; it must be today or
  later and at most 365 days ahead.
- **Open-ended.** `-forever` outside dev also needs `-confirm-forever=<the same user id>`.
- **Reason.** 3–200 characters, required for grant and revoke. It reaches the audit row through
  `app.audit_reason` in the same transaction (the database refuses a comp change without one,
  and labels every comp change `comp_cli`) and is **never logged**. Account deletion redacts it.
- **Log line.** `comp_entitlement_changed` with `action`, `user_hash` (keyed hash, never the
  id), `forever` and `environment`.

`list` shows every current comp from the audit trail, open-ended first. A comp granted before
the audit trail existed (before M7-1) has no audit row and is not listed: grant it again through
the command to bring it under audit.

Local example (the compose stack's operator login):

```bash
cd backend && APP_ENV=dev COMP_DATABASE_URL='postgres://cc_comp_operator@localhost:5432/control_contable?sslmode=disable' \
  go run ./cmd/comp grant -user <uuid> -until 2027-01-31 -reason "App Review demo"
```
