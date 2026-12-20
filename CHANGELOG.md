# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `GET /v1/subscription` (`getSubscription`): the caller's access and plan, 600 reads per hour
  per user, behind `module_subscriptions` (M7-4.1).
- `POST /v1/subscription/sync` (`syncSubscription`): the app's RevenueCat pull after a purchase
  or restore. It requires `Idempotency-Key` (the same key within 24 h replays without a read, and
  concurrent requests with one key in one instance make one read), allows 30 per hour per user, answers 503 when
  RevenueCat is unreachable and 400 for any request body (M7-4.2).
- `cmd/comp`: the operator CLI that grants, revokes and lists comped `pro`. It runs as the
  operator's own login under `cc_comp_admin`, dry run by default, and takes its environment from
  the database's one-row `deployment_marker` table (M7-4.3; runbook `docs/runbooks/subscriptions.md`).
- Subscriptions log metrics and alert policies (`infra/gcp/modules/app/monitoring_subscriptions.tf`),
  including a reconcile-worker absence alert and a sync-share exhaustion alert (M7-4.5).
- The router's `BodylessOperations` option: listed operations refuse any request body with 400.

### Changed

- Account deletion purges the user's subscription data in its own transaction. Inbox rows that
  also name another user are kept with the deleted user's id replaced by the keyed hash, and the
  purge's candidate scan is indexed (M7-4.6, M7-1 F2).
- The entitlement audit source is set by the database trigger, never the caller, and a comp
  reason must have at least three non-blank characters (M7-1 F1).
- `deployment_marker`: one row naming the database's environment, written by `cc_owner` once per
  environment after the migrations (statement in the subscriptions runbook).
