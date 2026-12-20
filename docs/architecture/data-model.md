# Data model — Control Contable

| Field | Value |
|---|---|
| Status | PROPOSED (Phase 2 Design) |
| Date | 2026-10-13 |
| Database | PostgreSQL 18 |
| Related | [ADR-0001](../adr/0001-stack.md), [ADR-0002](../adr/0002-tax-engine.md), [C4](c4.md) |

## Conventions

- **Primary keys**:
  - `uuid` defaulting to PostgreSQL 18's native `uuidv7()`, which is time-ordered and
    index-friendly. Clients may supply the id on create, so a retried POST is idempotent
    and returns the existing row.
  - Catalog tables use natural keys (`regime_code`, `category_code`).
- **Money**: `bigint` centavos (`*_cents`). Rates are `numeric(9,6)` in the catalog and
  tax-input tables, converted to the domain fixed-point `Rate` (ADR-0002). There is no
  `float`/`real` column anywhere.
- **Dates**: `date` for user business dates (`invoiced_on`, `collected_on`, `paid_on`); `timestamptz` for audit.
  `period` columns are `char(7)` `YYYY-MM` with a CHECK constraint.
- **Ownership**: every user-scoped table, including children, carries `user_id`. Children
  reference parents with **composite FKs** `(parent_id, user_id)`, so a child can never
  point at another user's parent, even with a bug in the app.
- **Deletion**:
  - `ON DELETE CASCADE` from `users` for account deletion (US-A4).
  - Soft delete (`deleted_at`) on incomes, expenses and personal_deductions supports Undo. The worker purges
    soft-deleted rows after 30 days *(owner: retention policy, PRD §8)*, together with dead auth state
    (refresh-token families expired or revoked over 24 h ago, sign-ups expired over 24 h ago, ended
    verification-failure windows): `purge_soft_deleted`, M9-08, [runbook](../runbooks/records-purge.md).

## ERD

```mermaid
erDiagram
    users ||--o{ refresh_tokens : has
    users ||--o{ consents : gives
    legal_documents ||--o{ consents : "version accepted"
    users ||--o{ entitlements : holds
    users ||--|| user_usage : counts
    users ||--o{ taxpayers : manages
    taxpayers ||--o{ taxpayer_regimes : "is registered in"
    regimes ||--o{ taxpayer_regimes : catalog
    regimes ||--o{ regime_compatibility : "a/b"
    taxpayer_regimes ||--o{ taxpayer_tax_inputs : "per fiscal year"
    taxpayers ||--o{ personal_deductions : "PF only, per fiscal year"
    taxpayers ||--o{ salary_statements : "PF only, per fiscal year"
    taxpayer_regimes ||--o{ annual_filed_payments : "per fiscal year + month"
    taxpayers ||--o{ annual_inputs : "per fiscal year"
    taxpayer_regimes ||--o{ incomes : records
    taxpayer_regimes ||--o{ expenses : records
    expense_categories ||--o{ expenses : classifies
    expense_categories ||--o{ category_regime_rules : hints
    regimes ||--o{ category_regime_rules : hints
    users ||--o| subscriptions : "RevenueCat state"
    taxpayers ||--o{ estimate_views : "viewed months"
    corpus_versions ||--o{ corpus_documents : contains
    corpus_documents ||--o{ corpus_passages : split_into
    economic_activity_catalogs ||--o{ economic_activities : contains
    economic_activity_catalogs ||--o{ activity_category_hints : versions
    expense_categories ||--o{ activity_category_hints : suggests
    category_regime_rules ||--o{ rule_legal_refs : cites
    corpus_versions ||--o{ rule_legal_refs : owns
    users ||--o{ devices : registers
    users ||--o| reminder_settings : configures
    users ||--o{ notification_log : receives
    flag_presets ||--o{ flag_preset_flags : "turns on"
    feature_flags ||--o{ flag_preset_flags : "member of"

    users {
        uuid id PK
        bytea email_hash UK "HMAC blind index"
        bytea email_encrypted "AES-256-GCM"
        smallint email_key_id
        text password_hash "argon2id PHC"
        text name
        text status "active|suspended"
        timestamptz email_verified_at
        timestamptz created_at
    }
    refresh_tokens {
        uuid id PK
        uuid user_id FK
        uuid family_id
        bytea token_hash UK "sha256"
        timestamptz expires_at
        timestamptz absolute_expires_at
        timestamptz rotated_at
        timestamptz revoked_at
    }
    consents {
        uuid id PK
        uuid user_id FK
        text document_kind
        text document_version
        timestamptz accepted_at
    }
    legal_documents {
        text kind PK "privacy_notice_integral|privacy_notice_simplified|terms"
        text version PK
        text url "https"
        bytea content_sha256 "required once approved"
        timestamptz effective_at UK "unique per kind; API published_at"
        text review_status "pending_legal_review|approved"
    }
    trial_registry {
        bytea email_hash PK "HMAC; survives account deletion"
        timestamptz first_trial_at
    }
    email_verifications {
        bytea email_hash PK "HMAC; one pending sign-up per email"
        bytea code_hash "HMAC (server key) of the 6-digit code"
        jsonb pending "password_hash, name, accepted document versions"
        smallint attempts
        timestamptz expires_at
    }
    entitlements {
        uuid id PK
        uuid user_id FK
        text kind "trial|pro|comp"
        timestamptz starts_at
        timestamptz ends_at "null = open (comp)"
        text source "registration|revenuecat|admin"
        text rc_product_id "revenuecat only"
        text rc_original_transaction_id "revenuecat only"
    }
    user_usage {
        uuid user_id PK
        int incomes_created
        int expenses_created
    }
    feature_flags {
        text key PK "module_<name>"
        boolean enabled
        text description
        timestamptz updated_at
    }
    flag_presets {
        text name PK
        text description
    }
    flag_preset_flags {
        text preset_name PK,FK
        text flag_key PK,FK
    }
    taxpayers {
        uuid id PK
        uuid user_id FK
        text person_type "fisica|moral"
        text display_name
        bytea rfc_encrypted "AES-256-GCM"
        smallint rfc_key_id
        bytea rfc_hash "HMAC; UK(user_id,rfc_hash)"
        text rfc_masked "e.g. GOMA******AB3"
        boolean rfc_check_digit_valid "false = accepted with warning (D-RFC)"
        uuid economic_activity_catalog_version FK "nullable; current or historical SAT catalog"
        text economic_activity_code "nullable; composite FK with catalog version"
        text economic_activity_label "nullable; trimmed NFC, 1–80 chars"
        text economic_activity_source "nullable; manual|ai|csf"
        timestamptz economic_activity_confirmed_at "nullable; server clock"
        timestamptz archived_at
    }
    regimes {
        text code PK "c_RegimenFiscal"
        text person_type PK "626 and 610 exist for both"
        text name
        text treatment "full|partial|informational"
        text periodicity "NULL only if needs_cpa_review"
        text explanation "M5-19"
        jsonb option_defs "CHECK: openapi RegimeOptionDef[]"
        jsonb required_inputs "CHECK: openapi TaxInputDef[]"
        date valid_from
        date valid_to
        text legal_basis
        text source_url
        boolean needs_cpa_review
        text review_note
    }
    regime_compatibility {
        text person_type PK
        text regime_a PK "regime_a < regime_b"
        text regime_b PK
        boolean allowed "needs_cpa_review => true (allowed with a warning)"
        text reason
        text legal_basis
        text source_url
        boolean needs_cpa_review
        text review_note
    }
    taxpayer_regimes {
        uuid taxpayer_id PK
        text regime_code PK
        uuid user_id FK
        text person_type FK "copied from taxpayer (composite FK)"
        jsonb options "validated vs regimes.option_defs"
        char7 start_period
        char7 end_period "archived"
        boolean needs_cpa_review_ack "user acknowledged the CPA-review warning"
    }
    taxpayer_tax_inputs {
        uuid user_id FK "UK (user, taxpayer, regime, year, key, month) NULLS NOT DISTINCT"
        uuid taxpayer_id FK
        text regime_code FK
        smallint fiscal_year "2022..2100"
        text input_key "from regimes.required_inputs"
        smallint month "1-12, money_monthly only"
        text kind "derived: money|money_monthly|rate|boolean"
        bigint value_cents
        numeric value_rate "[0, 1], <= 6 decimals"
        boolean value_bool
        timestamptz updated_at
    }
    personal_deductions {
        uuid id PK
        uuid user_id FK
        uuid taxpayer_id FK "composite FK with person_type = fisica"
        smallint fiscal_year "generated: year of paid_on"
        text category "10 categories, AR B.2"
        bigint amount_cents "1..max"
        date paid_on "2026-01-01..2100-12-31"
        text payment_method "electronic|cash"
        text beneficiary "self|spouse|ascendant|descendant"
        text donee_type "donation only"
        text student_label "tuition only"
        text tuition_level "tuition only"
        bigint scholarship_cents "tuition only"
        text cfdi_uuid "optional, upper case"
        timestamptz deleted_at "soft delete"
    }
    salary_statements {
        uuid id PK
        uuid user_id FK
        uuid taxpayer_id FK "composite FK with person_type = fisica"
        smallint fiscal_year "2026..2100"
        text employer_label "optional alias, no RFC"
        bigint accumulable_cents
        bigint exempt_cents
        bigint isr_withheld_cents
        boolean simultaneous
        boolean left_before_year_end
        boolean payer_not_withholding
    }
    annual_filed_payments {
        uuid user_id PK "PK (user, taxpayer, regime, year, month)"
        uuid taxpayer_id FK
        text regime_code FK
        smallint fiscal_year "2026..2100"
        smallint month "1-12"
        bigint amount_cents
    }
    annual_inputs {
        uuid user_id PK "PK (user, taxpayer, year)"
        uuid taxpayer_id FK
        smallint fiscal_year "2026..2100"
        bigint prior_year_accumulable_income_cents "NULL = unknown"
        bigint other_exempt_income_cents
        boolean told_employer_will_file
    }
    incomes {
        uuid id PK
        uuid user_id FK
        uuid taxpayer_id FK
        text regime_code FK
        text description
        text counterparty_type "deprecated: dropped after WH-08"
        text counterparty_kind "Q1, ADR-0008"
        text operation_kind "Q2"
        boolean residential_rent "true => exempt"
        boolean via_platform "Q4"
        bigint amount_cents
        text iva_rate "rate_16|rate_8|rate_0|exempt"
        bigint iva_cents
        bigint isr_withheld_cents "derived (WH-06)"
        bigint iva_withheld_cents "derived (WH-06)"
        text[] withholding_rule_ids "derived"
        text withholding_table_version "derived"
        boolean withholding_cpa_unverified "derived"
        date invoiced_on
        date collected_on
        date booked_on "derived: ISR date"
        text platform_activity
        text cfdi_uuid
        timestamptz deleted_at
    }
    expenses {
        uuid id PK
        uuid user_id FK
        uuid taxpayer_id FK
        text regime_code FK
        text category_code FK
        text description
        bigint amount_cents
        text iva_rate
        bigint iva_cents
        text payment_method
        boolean has_cfdi
        text cfdi_uuid "upper case; not unique (warning)"
        boolean deductible "effective verdict"
        boolean deductible_overridden "deductible_source = user"
        boolean cash_over_limit "assessed on write (LISR 27 fr. III)"
        bigint creditable_iva_cents "assessed on write (LIVA 5): paid part"
        bigint creditable_iva_withheld_cents "withheld part (LIVA 5 fr. IV)"
        text supplier_kind "E1, PM taxpayers only"
        text supplier_regime "E2, iff pf_with_activity"
        text operation_kind "E3"
        boolean residential_rent "true => exempt"
        bigint isr_withheld_cents "withheld from supplier; derived (WH-07)"
        bigint iva_withheld_cents "withheld from supplier; derived (WH-07)"
        text[] withholding_rule_ids "derived"
        text withholding_table_version "derived"
        boolean withholding_cpa_unverified "derived"
        date paid_on
        timestamptz deleted_at
    }
    expense_categories {
        text code PK
        text name
        int sort_order UK
        text legal_basis
        text source_url
        boolean needs_cpa_review
    }
    category_regime_rules {
        text regime_code PK
        text person_type PK
        text category_code PK
        text deductibility
        boolean default_deductible
        boolean iva_creditable_default
        text cash_payment_rule "over_limit|any_cash|not_applicable"
        text default_operation_kind "E3 default; moral rows only"
        text note
        text legal_basis
        boolean needs_cpa_review
    }
    subscriptions {
        uuid user_id PK
        text state "none|active|grace_period|billing_retry|paused|expired"
        text product_id
        text period "weekly|monthly|yearly"
        text store "app_store|play_store"
        text environment "production|sandbox"
        text rc_subscription_id
        timestamptz expires_at
        boolean will_renew
        text management_url
        timestamptz rc_state_at "out-of-order guard"
        bytea last_sync_key_hash
        timestamptz last_full_read_at
        timestamptz last_attempt_at "reconcile order (0600)"
        int read_failures "consecutive failed reconcile reads"
        timestamptz last_synced_at
    }
    revenuecat_events {
        text event_id PK
        text type
        text environment
        text app_user_id
        uuid_array user_ids
        timestamptz event_at
        jsonb projection "allowlisted (ADR-0019 D4)"
        bytea body_sha256
        timestamptz received_at
        timestamptz processed_at
        timestamptz next_attempt_at
        smallint attempts
        text outcome
    }
    deployment_marker {
        boolean singleton PK
        text environment "local|dev|staging|production"
        timestamptz set_at
    }
    estimate_views {
        uuid user_id PK
        uuid taxpayer_id PK
        date period PK
        char64 records_fingerprint
        char64 figures_fingerprint
        text engine_version
        text parameter_set
        timestamptz viewed_at
    }
    devices {
        uuid id PK "installation id"
        uuid user_id FK
        text platform
        bytea token_ciphertext
        smallint token_key_id
        bytea token_hmac UK
        text app_version
        timestamptz last_seen_at
    }
    reminder_settings {
        uuid user_id PK
        boolean enabled
        smallint early_day
        boolean on_due_date
        time send_time
        boolean show_amounts
    }
    notification_log {
        uuid id PK
        uuid user_id FK
        date period "first of month"
        text kind "early|due"
        text channel "push"
        text status "pending|sent|failed|skipped"
        smallint attempts
        timestamptz claimed_at
        timestamptz sent_at
        text error_class
    }
    corpus_versions {
        uuid id PK
        smallint fiscal_year
        text version
        text status "draft|approved|active|retired"
        timestamptz approved_at
        text approved_by
        text approval_note
        text content_digest "canonical SHA-256; write-once"
    }
    corpus_documents {
        uuid id PK
        uuid corpus_version_id FK
        text code
        text publisher
        date dof_date
        date effective_from
        text official_url "https"
        text source_sha256 "pinned SHA-256"
        timestamptz retrieved_at
    }
    corpus_passages {
        uuid id PK
        uuid document_id FK
        text passage_key UK "per document"
        text reference
        integer ordinal
        text text
        text normalized_text
        text content_sha256 "lowercase SHA-256 of exact UTF-8 text"
        tsvector search_vector "Spanish; GIN"
    }
    rule_legal_refs {
        uuid corpus_version_id PK,FK
        text regime_code PK,FK
        text person_type PK,FK
        text category_code PK,FK
        text passage_key PK
        text confidence
    }
    economic_activity_catalogs {
        uuid id PK
        text version UK
        text status "draft|approved|active|retired"
        text source_description
        text official_url
        char64 source_sha256
        date retrieved_at
        char64 content_digest "write-once"
        timestamptz approved_at
        text approved_by
        text approval_note
    }
    economic_activities {
        uuid catalog_version PK,FK
        text code PK
        text group_name
        text subgroup_name
        text description
        text includes
        tsvector tsv "Spanish, accent-folded; GIN"
    }
    activity_category_hints {
        uuid catalog_version PK,FK
        text group_name PK
        text category_code PK,FK
        numeric confidence
        boolean reviewed
    }
    holiday_years {
        smallint year PK
        date seeded_on
        text source_note
    }
    holidays {
        date day PK
        smallint year FK "generated"
        text name
        text basis "cff_12|rmf_2_1_6"
        boolean moves_due_date
        text source_url
        date verified_on
    }
```

Tax parameters (tariffs, rates) are **not** tables. Per ADR-0002 they are versioned YAML
embedded in the binary. The `tax_parameter_sets` and `tax_tables` tables first proposed
in MODULES.md M5 are dropped (MODULES.md updated to match).

## Key constraints and indexes

| Table | Constraint / index | Purpose |
|---|---|---|
| taxpayers | `UNIQUE (user_id, rfc_hash)`; `UNIQUE (id, user_id)` | US-T2 no duplicate RFC per user; composite-FK target |
| taxpayers | `rfc_check_digit_valid boolean NOT NULL` (no default) | D-RFC: a módulo 11 mismatch is accepted with a warning, so the stored RFC records the verdict; every RFC write states it |
| taxpayers | Nullable economic activity catalog version + code (composite FK), label (1–80 chars), source (`manual\|ai\|csf`) and confirmation timestamp; all-null or all-present CHECK | LG-2.2; catalog version remains referenced for auditability; existing taxpayer RLS applies |
| taxpayers | `CHECK person_type IN ('fisica','moral')`; `UNIQUE (user_id, id, person_type)` | person_type is immutable (no UPDATE grant on the column + `taxpayers_forbid_identity_change` trigger) |
| taxpayers | `taxpayer_count_for_create()`: locks the context user `FOR NO KEY UPDATE`, returns its taxpayer count (archived included); refuses REPEATABLE READ | Atomic cap of 10 (OD-2, S-5): concurrent creates of one user serialize |
| taxpayer_regimes | PK `(taxpayer_id, regime_code)`; trigger `taxpayer_regimes_check_compatible` raises 23P01 when two regimes with `regime_compatibility.allowed = false` overlap in `[start_period, end_period]`; refuses REPEATABLE READ (25000) | One row per regime (reopen on re-add); DB backstop of 422 `invalid_regime_combination` |
| taxpayer_regimes | FK `(taxpayer_id, user_id, person_type) → taxpayers(id, user_id, person_type)`; FK `(regime_code, person_type) → regimes` | Ownership integrity. A moral can never hold a física-only regime, and 626 resolves to RESICO PF or PM |
| incomes / expenses | FK `(taxpayer_id, regime_code, user_id) → taxpayer_regimes`; taxpayer_tax_inputs: same FK | A record must belong to a regime its taxpayer holds |
| taxpayer_tax_inputs | `UNIQUE NULLS NOT DISTINCT (user_id, taxpayer_id, regime_code, fiscal_year, input_key, month)` (its btree is the only index: RLS, estimate read path, upsert, both cascades); `kind` derived by trigger `taxpayer_tax_inputs_derive_kind` from `regimes.required_inputs` (unknown key → 23514); `CHECK` exactly the value column of the kind, `month` only for `money_monthly`; money in `[0, NonNegativeCents.maximum]`; rate in `[0, 1]`, scale ≤ 6 | MODULE-tax-engine §2.8, S-1, OQ-T1 (M5-20). No PK: `month` is NULL for annual inputs |
| personal_deductions | FK `(user_id, taxpayer_id, person_type) → taxpayers` with `person_type` pinned to `'fisica'` (default + CHECK, no grant); `fiscal_year` GENERATED from `paid_on`; CHECKs: category enum, `amount_cents ≥ 1`, `paid_on` in 2026..2100, `donee_type` iff donation, tuition fields iff tuition, labels trimmed/NFC/≤ 40, `cfdi_uuid` upper-case format; `INDEX (user_id, taxpayer_id, fiscal_year, category, paid_on, id) WHERE deleted_at IS NULL` + full `(user_id, taxpayer_id)` for cascades + partial `deleted_at` | MODULE-annual §2.6, §5 (ANN-03). A row for a persona moral is a 23503 (backstop of 422 `person_type_not_allowed`) |
| salary_statements | Same PF-only composite FK; amounts in `[0, NonNegativeCents.maximum]`; `employer_label` ≤ 60, no employer RFC column; `INDEX (user_id, taxpayer_id, fiscal_year, id)` | MODULE-annual §2.6, §9 data minimization |
| annual_filed_payments | PK `(user_id, taxpayer_id, regime_code, fiscal_year, month)` (only index); FK `(user_id, taxpayer_id, regime_code) → taxpayer_regimes`; month 1-12; amount ≥ 0 | MODULE-annual §2.5 source 1; PUT replaces the year's set per regime |
| annual_inputs | PK `(user_id, taxpayer_id, fiscal_year)` (only index); FK `(user_id, taxpayer_id) → taxpayers`; `prior_year_accumulable_income_cents` NULL = unknown (OQ-A5) | MODULE-annual §2.6 |
| incomes / expenses | `CHECK amount_cents >= 0`, `iva_cents >= 0`, withholdings ≥ 0 | Whether an `iva_rate` is valid on the record date (e.g. `rate_8` until 2026-12-31) is checked in the use case through the engine's `RateCatalog` port, because validity is date-ranged parameter data (ADR-0002 §3), not a DB constraint |
| incomes | `CHECK collected_on IS NOT NULL OR invoiced_on IS NOT NULL`; `amount_cents >= 1`; withholdings bounded by their base; zero-IVA rates carry no IVA; no withholding by `persona_fisica` / `publico_general` | Per-regime requirement (cash vs. accrual) enforced in the use case |
| incomes | `booked_on NOT NULL`, derived by trigger `incomes_derive_booked_on` from `regimes.income_basis` (`invoiced_on` accrual, `collected_on` cash); no grant to write it | MODULE-incomes §2.2: the list period and ISR date; a cash income without `collected_on` fails NOT NULL |
| incomes | `INDEX (user_id, taxpayer_id, booked_on, id) WHERE deleted_at IS NULL` | List, totals and ISR aggregates; keyset pagination `(booked_on DESC, id DESC)` |
| incomes | `INDEX (user_id, taxpayer_id, collected_on, id) WHERE collected_on IS NOT NULL AND deleted_at IS NULL` | IVA aggregates (IVA is always cash) |
| incomes | `INDEX (user_id, taxpayer_id, cfdi_uuid) WHERE cfdi_uuid IS NOT NULL AND deleted_at IS NULL`; `INDEX (user_id, taxpayer_id, regime_code)` | Duplicate-UUID warning (not unique, OQ-9); composite-FK cascade and `LatestRecordPeriod` |
| expenses | `INDEX (user_id, taxpayer_id, paid_on, id) WHERE deleted_at IS NULL` | Same |
| incomes / expenses | `INDEX (deleted_at) WHERE deleted_at IS NOT NULL` | Purge job |
| expenses | `CHECK amount_cents BETWEEN 1 AND NonNegativeCents.maximum`; `rate_0`/`exempt` → `iva_cents = 0`; withholdings within their base; `payment_method` enum; `cfdi_uuid IS NULL OR has_cfdi`, upper-case 8-4-4-4-12; `paid_on >= 2022-01-01`; description trimmed, NFC, ≤ 200 | MODULE-expenses §2.1, SE-2 (M4-03) |
| expenses | `INDEX (user_id, taxpayer_id, cfdi_uuid) WHERE cfdi_uuid IS NOT NULL AND deleted_at IS NULL`; `INDEX (user_id, taxpayer_id, regime_code)` (composite FK) | `duplicate_cfdi_uuid` lookup; cascades reach soft-deleted rows. cc_app has no DELETE: delete is soft, rows leave by cascade or purge |
| category_regime_rules | PK `(regime_code, person_type, category_code)`; FK `(regime_code, person_type) → regimes`; `default_deductible` only for `deductible`/`partially_deductible`; `cash_payment_rule = not_applicable` iff never deductible | Complete matrix (one row per category × regime); the PK serves the per-regime categories lookup (M4-02) |
| economic_activity_catalogs | One globally active version; forward-only lifecycle; approval evidence and content SHA-256 are write-once | Historical Anexo 6 codes stay available for taxpayer references |
| economic_activities | PK `(catalog_version, code)`; `tsv` generated with Spanish config after lowercase accent folding; GIN `economic_activities_tsv_gin` | Bounded active-catalog full-text search |
| activity_category_hints | PK `(catalog_version, group_name, category_code)`; FK category to `expense_categories`; confidence in `[0,1]` | CPA-reviewed suggestion only; never changes a verdict |
| entitlements | `UNIQUE (user_id, kind)` | One trial / pro / comp row each |
| entitlements | `CHECK (kind, source)` ∈ trial/registration, pro/revenuecat, comp/admin; only comp may be open-ended; trial `ends_at <= starts_at + 168 h`; RevenueCat ids iff `source = 'revenuecat'` | Kind and provenance cannot drift; no trial longer than 7 days (PRD §7) |
| users | `UNIQUE (email_hash)`; `CHECK` 32-byte hash, ciphertext framed with `email_key_id` as its key_id prefix, argon2id PHC `password_hash` | One account per email; the email is never stored in clear (P0-14 crypto) |
| user_usage | `CHECK` counters ≥ 0 + `BEFORE UPDATE` trigger refusing any decrease | PRD §7: deleting a record does not return its trial slot |
| email_verifications | `INDEX (expires_at)` | Purge job range scan |
| refresh_tokens | `INDEX (family_id)` | Revoke a family in one statement |
| revenuecat_events | PK `event_id` | Idempotency |
| notification_log | `UNIQUE (user_id, period, kind, channel)`; `CHECK` period first of month, `attempts` 1-3, `sent` iff `sent_at` (and ≥ 1 device); trigger: sent / failed / skipped are final | Exactly-once reminders keyed on the period, not the due date (a holidays fix cannot resend), M9-02 |
| devices | `UNIQUE (token_hmac)`; `INDEX (user_id, last_seen_at)`; token ciphertext framed like the RFC's | One installation per token (claim lookup); RLS, LRU cap of 10, "has a device" probe |
| reminder_settings | `CHECK` `early_day` 1-16 or NULL, `send_time` whole minutes, enabled ⇒ some reminder selected; partial `INDEX (early_day, user_id) WHERE enabled` and `(user_id) WHERE enabled AND on_due_date` | `422 no_reminder_selected` at the DB too; one index per `due_reminder_users` branch (EXPLAIN ANALYZE at 50k users: 3-8 ms per batch of 500) |
| holidays | PK `day`; generated `year` → `holiday_years`; `basis` ∈ cff_12 / rmf_2_1_6; https `source_url` | Only seeded years hold days; every row cites its source (M9-03) |

The leading `user_id` in every index matches the RLS predicate. Each critical query
(the estimate aggregate, list pages, the dashboard) gets `EXPLAIN ANALYZE` in its module PR.

**Trial-cap algorithm.** The check is atomic, with no race between count and insert. The
following runs in the same transaction as the insert:

```sql
UPDATE user_usage SET incomes_created = incomes_created + 1
WHERE user_id = $1 AND ($2 /* has active pro|comp */ OR incomes_created < 5)
RETURNING incomes_created;   -- 0 rows → 402 entitlement_required
```

Deleting a record does not decrement the counter (PRD §7). Trial expiry by time is checked
against `entitlements.ends_at`.

## Database roles

| Role | Privileges | Used by |
|---|---|---|
| `cc_owner` | Owns schema; runs goose migrations | `cmd/migrate` only |
| `cc_app` | DML on user tables (subject to RLS), SELECT on catalogs. **NOBYPASSRLS, not owner** | API |
| `cc_webhook` | **LOGIN, NOBYPASSRLS, not owner**, its own pool (`SUBSCRIPTIONS_DATABASE_URL`, statement timeout 2 s) in the API and the worker, refused at boot unless `current_user` and `session_user` are both `cc_webhook`. SELECT, INSERT on `revenuecat_events` and UPDATE of `user_ids`, `processed_at`, `next_attempt_at`, `attempts`, `outcome` only; SELECT, INSERT, UPDATE, DELETE on its own `subscriptions` row; SELECT and the `kind = 'pro'` INSERT/UPDATE/DELETE on `entitlements` (RLS on `app.current_user_id`, set per transaction); EXECUTE `subscription_existing_users(uuid[])`, `subscription_pro_holder(text)`, `revenuecat_event_identities(text, jsonb)`; `rate_limit_take` on the RevenueCat token bucket only. It cannot read `users`, write `comp` rows or touch `entitlement_audit` (REVOKE ALL) | The RevenueCat write path: webhook handler, `syncSubscription`, reconcile job (M7-1, M7-3) |
| `cc_worker` | EXECUTE `subscription_reconcile_candidates(text, interval, timestamptz, integer)` and `subscription_sweep_stats()` (ids and counts only), `revenuecat_event_identities(text, jsonb)`, `purge_revenuecat_events()`, `purge_entitlement_audit()`; `rate_limit_take` on the RevenueCat token bucket; `due_reminder_users()`, `purge_soft_deleted()`, `purge_ai_idempotency_keys()`. Reminders (M9-02, `20261021101000`), own rows only: SELECT + DELETE `devices`, SELECT `reminder_settings`, SELECT + INSERT + UPDATE (state columns) `notification_log`; SELECT `holidays`, `holiday_years`. Withholdings backfill (WH-08, `20261018100000`): EXECUTE `withholding_backfill_users()` (user ids only); SELECT own `taxpayers` (profile columns, never the RFC ciphertext), `taxpayer_regimes`, `incomes`, `expenses`; SELECT the catalogs; UPDATE own `incomes` / `expenses` facts and derived withholding columns only | Worker, `cmd/backfill-withholdings` |
| `cc_auth_definer` | **NOLOGIN, NOBYPASSRLS.** Owns the auth definer functions; column grants + policies scoped to the email HMAC bound by the running function (`app.auth_email_hash`). Also owns `claim_push_token` (M9-02, the API-side definer): its `devices` policies match the caller's own rows (`app_user_id()`, EXECUTE granted to it) plus, while a claim runs, the rows holding the installation id / token HMAC the claim binds (`app.device_claim_id`, `app.device_claim_hmac`, cleared before return). `cc_owner` is a member `WITH INHERIT FALSE, SET TRUE` (ownership transfer only) | Auth definer functions (M1-03), device claim (M9-02) |
| `cc_worker_definer` | **NOLOGIN, NOBYPASSRLS.** Owns the worker's cross-user definer functions (`withholding_backfill_users()`, WH-08; `purge_soft_deleted(integer)`, M9-08; `purge_ai_idempotency_keys(integer)`, AI-2.2c; `purge_revenuecat_events(integer)`, `purge_revenuecat_events_for_user(uuid, text)`, `subscription_reconcile_candidates(...)`, `subscription_sweep_stats()`, `subscription_existing_users(uuid[])`, `subscription_pro_holder(text)`, `revenuecat_event_identities(text, jsonb)`, M7); one policy shows `users(id)` only; M7 reconciliation policies expose subscriptions and entitlements only to its no-login definer functions, through column grants: `subscriptions(user_id, state, expires_at, last_full_read_at, will_renew, last_attempt_at)`, `entitlements(user_id, kind, rc_original_transaction_id)`, and on `revenuecat_events` SELECT `(event_id, user_ids, app_user_id, projection, received_at)`, UPDATE `(app_user_id, user_ids, projection)` (the deletion pseudonymization, 0800) and DELETE. The M9-08 policies (SELECT + DELETE) match only rows past the purge cutoffs on `incomes`, `expenses`, `personal_deductions`, `refresh_tokens`, `email_verifications`, `email_verification_failures`; the AI-2.2c policies match `ai_idempotency_keys` older than 24 hours. `due_reminder_users(...)` (M9-02): SELECT-only policies (`*_due_reminders`) on enabled `reminder_settings`, `devices(user_id)`, live `taxpayers(user_id)` and the dedupe columns of `notification_log`. `cc_owner` is a member `WITH INHERIT FALSE, SET TRUE` | Worker definer functions |
| `cc_reseal_definer` | **NOLOGIN, NOINHERIT, NOBYPASSRLS.** Owns only the key re-seal definer functions (ADR-0012, `20261209100000`): `reseal_pending_users`, `reseal_pending_taxpayers`, `reseal_pending_devices`, `key_usage()`, `key_reseal_cursor(text)`, `key_reseal_save_cursor(text, text)`, EXECUTE `cc_worker`. SELECT-only `*_key_reseal` policies `USING (true)` on `users`, `taxpayers`, `devices`, gated on the role itself; column grants: ids, `user_id`, key ids and hash versions (never a ciphertext, hash or name). Read-write via its policy on `key_reseal_progress` (RLS enabled and forced). `cc_owner` is a member `WITH INHERIT FALSE, SET TRUE` | Key re-seal definer functions |
| `cc_legal_loader` | **NOLOGIN, NOBYPASSRLS, NOINHERIT, no role memberships.** Corpus: SELECT, INSERT on `corpus_versions`; UPDATE `updated_at` only; SELECT, INSERT, UPDATE on `corpus_documents`; SELECT, INSERT on `corpus_passages`; SELECT, INSERT, DELETE on `rule_legal_refs`; no UPDATE on `corpus_passages` or `rule_legal_refs`. Activity catalog: SELECT, INSERT on catalogs, activities and hints; UPDATE `updated_at`, `content_digest` only on catalogs; no DELETE or child UPDATE. No privileges on user tables. `cc_owner` may `SET ROLE cc_legal_loader` with `INHERIT FALSE` | Reviewed offline public-catalog loads |
| `cc_comp_admin` | **NOLOGIN, NOBYPASSRLS, NOINHERIT.** RLS confines SELECT/INSERT/UPDATE/DELETE on `entitlements` to the current user's `comp` row; SELECT on `entitlement_audit` and on `deployment_marker` (the database's environment, which the comp CLI trusts instead of `APP_ENV`; only `cc_owner` writes it, migration 1100). The local-only `cc_comp_operator` login and shared IAM operator logins receive SET membership only; `cc_owner` has membership for migrations | `cmd/comp` operator pool |
| `cc_audit_definer` | **NOLOGIN, NOBYPASSRLS, NOINHERIT.** Owns the entitlement audit trigger and redaction/retention definers; only its trigger can insert audit rows, and redaction is the only reason update path | Entitlement audit functions |

`SECURITY DEFINER` functions (`SET search_path = pg_catalog, public, pg_temp`, every
reference schema-qualified, narrow return types) are the only ways to read across users.
The auth ones (M1-03) are owned by `cc_auth_definer`, not `cc_owner`: under FORCE RLS a
`cc_owner`-owned function sees no `users` row. Each binds its email HMAC argument to
`app.auth_email_hash` (transaction-local) and the role's policies match only that row;
EXECUTE goes to `cc_app` only.
- `auth_lookup_credentials(email_hash)` returns `(id, password_hash, status)` and is used
  by login only.
- `due_reminder_users(now, due_today, after, limit)` (M9-02, owner `cc_worker_definer`, EXECUTE
  `cc_worker`) returns `(user_id, period, kind)` only, keyset by user id (≤ 1000 per call):
  users with reminders enabled, a device and a live taxpayer whose reminder of today (in
  America/Mexico_City) is due by `now` and has no `notification_log` row, or a `pending`
  one whose 10-minute lease expired with fewer than 3 attempts. `due_today` (is today the
  moved due date?) comes from the Go fiscal kernel, so the CFF 12 rule is not duplicated in SQL.
- `claim_push_token(user, installation_id, platform, ciphertext, key_id, token_hmac,
  app_version)` (M9-02, owner `cc_auth_definer`, EXECUTE `cc_app`) registers an installation
  for `app_user_id()` only (another `user` → 42501): deletes any other row holding that
  installation id or token HMAC (another user's, or the caller's stale reinstall), upserts the
  caller's row, evicts beyond 10 devices by `last_seen_at`, and returns only whether the row
  was created (201) or refreshed (200), never anything about a previous owner.
- `purge_soft_deleted(batch_size)` (M9-08, owner `cc_worker_definer`, EXECUTE `cc_worker`)
  deletes up to `batch_size` rows per target past its cutoff, which the function computes
  itself (records 30 days after soft delete, dead auth state after 24 h), and returns one
  `(target, purged)` count per target.
- `purge_ai_idempotency_keys(batch_size)` (AI-2.2c, owner `cc_worker_definer`, EXECUTE
  `cc_worker`) deletes up to one batch of `ai_idempotency_keys` older than the 24-hour replay
  window. It runs in a separate transaction from `purge_soft_deleted`.
- `trial_registry_check_and_insert(email_hash)` returns true on an email's first trial
  only, ever (the registry survives account deletion).
- `email_verification_upsert(email_hash, code_hash, pending, expires_at)` (expiry within
  1 hour; a resend replaces the code and resets attempts) and
  `email_verification_consume(email_hash, code_hash)` returning `(outcome, pending)`:
  `verified` (row deleted, single use), `invalid`, `expired`, or `locked` after 5 wrong
  attempts on the code, or after 15 wrong codes for the email within 24 h (counted in
  `email_verification_failures`, which resends, expiry and deletion do not reset, so
  register-and-guess cycles cannot brute-force the code). The caller commits every
  non-`verified` outcome so the attempt counts. `verifyEmail` then creates `users`,
  `user_usage` (zeroed counters, so the trial-cap UPDATE always finds its row),
  `consents` and the trial `entitlements` row in one transaction under the new
  user's context.

## RLS policy outline

**Session context.** The `TxManager` runs, inside every transaction:

```sql
SELECT set_config('app.current_user_id', $1, true);
```

This is the parameterizable equivalent of `SET LOCAL`. Policies use the helper:

```sql
CREATE FUNCTION app_user_id() RETURNS uuid STABLE LANGUAGE sql
AS $$ SELECT nullif(current_setting('app.current_user_id', true), '')::uuid $$;
```

Policies compare `user_id = (SELECT app_user_id())`, so the value is evaluated once per
query as an initplan. An unset context yields NULL, so no rows match: the default fails
closed.

Every table below has `ENABLE` + `FORCE ROW LEVEL SECURITY` in its first migration.

| Table | SELECT | INSERT (WITH CHECK) | UPDATE | DELETE | Notes |
|---|---|---|---|---|---|
| users | `id = app_user_id()` | `id = app_user_id()` | same | same | Registration sets the context to the new UUID before INSERT |
| refresh_tokens | `user_id = app_user_id()` | same | same | same | Token format `<user_id>.<secret>` sets the context before lookup |
| consents | owner | owner | — (append-only, no grant) | cascade only | |
| entitlements | owner | owner + kind | owner + kind | owner + kind | cc_app: SELECT, INSERT `kind = 'trial'` only, `starts_at` within 5 min of `now()`; cc_webhook: SELECT, DML on `kind = 'pro'` only; cc_comp_admin (FORCE applies): SELECT and DML on `kind = 'comp'` only under current-user context |
| user_usage | owner | owner | owner | — | |
| taxpayers | owner | owner | owner | owner | |
| taxpayer_regimes | owner | owner | owner | — | DELETE archives (end_period); rows leave only by cascade |
| taxpayer_tax_inputs | owner | owner | owner (value columns only) | owner | DELETE is the replace of PUT; cc_worker/cc_webhook get nothing |
| personal_deductions | owner | owner | owner | — | Soft delete and restore = UPDATE of `deleted_at`; rows leave by cascade or the purge job |
| salary_statements | owner | owner | owner | owner | Hard delete |
| annual_filed_payments | owner | owner | owner (`amount_cents` only) | owner | DELETE is the replace of PUT |
| annual_inputs | owner | owner | owner (value columns only) | — | PUT is an upsert |
| incomes | owner | owner | owner | — | Soft delete and restore = UPDATE of `deleted_at`; rows leave by cascade or the purge definer (M9-08) |
| expenses | owner | owner | owner | owner | |
| subscriptions | owner | owner (cc_webhook) | owner (cc_webhook) | — | cc_app: SELECT only. The webhook sets `app.current_user_id` to the event's `app_user_id` (our user id) before touching `subscriptions` / `entitlements` |
| estimate_views | owner | owner | owner (what was seen; key immutable) | — | Write = one upsert; rows leave only by cascade (users, taxpayers). cc_worker/cc_webhook get nothing |
| devices | owner (no token columns for cc_app) | — | — | owner | cc_app and cc_worker never INSERT/UPDATE: registration is `claim_push_token`, which moves an installation id or token held by any other row to the caller (M9-02). cc_worker: SELECT (token, to send) + DELETE (UNREGISTERED) own |
| reminder_settings | owner | owner | owner (preference columns) | — | PUT is an upsert; cc_worker: SELECT own |
| notification_log | owner (cc_worker) | owner (cc_worker) | owner (cc_worker; state columns only) | — | cc_app gets nothing; retention (13 months) belongs to the platform purge |

"owner" = `user_id = (SELECT app_user_id())`.

**No user-scoped RLS (global, read-only to `cc_app`).** feature_flags, flag_presets, legal_documents
(ENABLE, one `SELECT TO cc_app` policy; v1 rows are placeholders pending legal review),
regimes, regime_compatibility, expense_categories, category_regime_rules, holidays and
holiday_years (M9-03: `SELECT TO cc_app, cc_worker`, the two roles that compute a due date). Writes
happen through migrations only. Flag toggles happen through an admin migration or CLI as
`cc_owner`.

Flag tables (baseline migration, P0-10) have no user-scoped policy, since their rows have no
owner, but they do ENABLE (not FORCE) row level security as defense in depth:
- `feature_flags`: `SELECT` granted to `cc_app` (gate, `GET /v1/flags`) and `cc_worker`
  (skips jobs of disabled modules); one `FOR SELECT TO cc_app, cc_worker USING (true)`
  policy and no write policy, so a mistaken write grant is still refused. `cc_webhook`: none.
- `flag_presets`, `flag_preset_flags`: owner-only (no grant, no policy). Membership is a
  junction table, not a `text[]`, so foreign keys keep every preset pointing at real flags.

**Service-only (no grant to `cc_app`).**
- `trial_registry`: through the definer function only (ENABLE, not FORCE; policies for
  `cc_auth_definer` only).
- `email_verification_failures`: per-email wrong-code counter over a 24 h window (M1-03);
  through `email_verification_consume` only (ENABLE, not FORCE; `cc_auth_definer`
  policy only). The purge job drops rows whose window ended.
- `email_verifications`: through the definer functions only (pre-account, so no `user_id`
  exists to key RLS on). Rows expire; the purge job removes them. The table ships in P0-11
  with ENABLE (not FORCE) RLS; its only policy (M1-03) is for `cc_auth_definer`, so a
  mistaken runtime grant still sees no row.
- `revenuecat_events`: ENABLE + FORCE RLS with role-gated policies only (`cc_webhook` SELECT /
  INSERT / UPDATE; `cc_worker_definer` SELECT / DELETE for the purges). It is not
  user-readable, and its allowlisted projection holds no RFC or financial data.
- `entitlement_audit`: ENABLE + FORCE RLS; written only by `cc_audit_definer` (trigger and
  definers; its UPDATE policy admits only `reason = 'redacted'` on the current user's rows),
  read by `cc_comp_admin`. No foreign key to `users`: the evidence survives deletion.
- `deployment_marker`: ENABLE + FORCE RLS, one row (`singleton`); `cc_owner` writes it after
  migrations in each shared database, `cc_comp_admin` reads it. No runtime role sees it.

**Mandatory RLS isolation tests** (testcontainers, per table, in every migration PR):
- user A's context cannot SELECT, UPDATE or DELETE user B's rows;
- an INSERT with B's `user_id` under A's context fails;
- an unset context returns 0 rows;
- `cc_app` cannot `SET row_security = off` and has no BYPASSRLS;
- composite FKs reject cross-user parents.
