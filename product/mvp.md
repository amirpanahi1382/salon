# Current product scope

**Status:** Repository product scope; live rollout is tracked separately
**Authority for “does it exist?”:** `docs/current-state-system-spec.md`

This file defines **what the product is allowed to be now**. It is not a historical phase checklist.

Objective:

> Can women's beauty salons generate more revenue from existing customers by turning visit/transaction history into actions they actually take?

---

## Implemented MVP

These capabilities exist in the repository (API + schema + tests; Flutter unless noted).

### Salon & access

- Public email registration (`POST /auth/register`) is closed in every registration mode. It does not create a salon. Public salon creation is phone signup, which stays disabled until `PHONE_SIGNUP_ENABLED` is turned on
- Phone completion (`POST /auth/signup/phone/complete`) creates one `AWAITING_AGREEMENT` salon and its phone-owning OWNER. Agreement acceptance can then move that salon to `AWAITING_PAYMENT` when `AGREEMENT_ACCEPTANCE_ENABLED` is on. Manual card transfer and admin receipt review can then activate that salon when `MANUAL_TRANSFER_ENABLED` is on. Signup, agreement, and transfer flags all default off. There is no payment gateway. A receipt photograph is not confirmed payment; only admin approval sets `PRODUCT`, and that approval requires the platform admin’s explicit manual bank attestation
- Login JWT. The visible app sends only phone and password to `POST /auth/login/phone`; the server decides salon user or platform admin. Email registration and email-password login are closed. Email may be stored later as contact and is not an identity. A pending salon receives an onboarding session only
- Forgot-password through phone OTP (`POST /auth/password-recovery/*`). Hidden until `PASSWORD_RECOVERY_HASH_SECRET` is set. OTP is sent only for one ACTIVE salon user on an ACTIVE salon or one ACTIVE platform admin. Does not auto-login. Successful reset invalidates earlier JWTs via `credentials_version`
- Roles: `OWNER`, `MANAGER`, `STAFF`
- Salon profile `GET/PATCH /salon`
- User administration APIs (create, role, status, last-OWNER invariant)
- Tenant isolation from JWT, not client `salonId`

### Customers

- Create, update, list/search (cursor, `ILIKE`), get, delete
- Phone: exactly `09` + 9 digits; same rule on Excel import
- Excel import (`POST /customers/import`) + template; 2 MB / 5,000 rows; no overwrite on duplicate phone
- Customer activity feed (`GET /customers/:id/activity`) — visits, transactions, opportunity actions (not dismissed), manual messages; no message bodies

### Visits & services & money

- Completed visits (`POST /visits`, not future bookings)
- `POST /visits/complete-with-sale` (OWNER/MANAGER) — visit + COMPLETED transaction + item in one DB transaction
- List/filter/export visits (Persian Excel, max 5,000)
- Delete visit (OWNER/MANAGER) unless a transaction references it
- Service catalog name + ACTIVE/INACTIVE; starter Hair/Nail on real registration
- Standalone `POST /transactions` and void (API; Flutter records sales via complete-with-sale)
- IRR `NUMERIC(19,2)`; void instead of rewrite

### Intelligence (derived, on read)

- Statuses: `NEW`, `ACTIVE`, `RETURNING`, `AT_RISK`, `INACTIVE`
- Opportunities: `REACTIVATION`, `CUSTOMER_RETURN`, `REVENUE_DECLINE`
- Signals including `OVERDUE`, `FREQUENT`, `REVENUE_DECLINING`
- Complete salon-wide summary + cursor-paginated, globally ranked opportunities and segments + per-customer intelligence

### Actions

- `OpportunityAction` OPEN / COMPLETED / DISMISSED
- Episode identity via `sourceVisitId` (snapshot of last visit at open; not an FK)
- Idempotent create; concurrent open coalesces

### Messaging (human queue)

- `MessageRequest` + `MessageDelivery` (BALE or MANUAL)
- Opportunity send and **manual outreach** (no fake Opportunity)
- One new salon+customer message per **Asia/Tehran** day (shared across opportunity + manual)
- Platform admin queue; worker sends Bale
- Flutter multi-select (session, max 30) + composer + server-authoritative status after submit
- Return commitment after SENT customer outreach (agreed future return time, not a booking); arrival creates an actual Visit; Flutter shows commitments vs completed visits and associated recorded revenue where present

### VIP outreach

- Admin target lists (Excel, max 100 contacts)
- Salon entitlement grant/revoke (not billing)
- Eligible lists admit three distinct salons with unresolved work per round. Each qualifying approved 50,000,000 IRR receipt buys 500 persistent credits. Reserve up to 100 recipients, bounded by usable contacts and remaining credit. Upload sample work to MinIO and submit; the 30-day fulfillment deadline starts at final submission.
- Recipients and optional percent/IRR offer text are snapshotted at creation. Admin dispatch uses the same manual queue. An eligible replacement for a failed recipient retains the original credit allocation and deadline.
- VIP Bale: placeholder `BALE_NOT_IMPLEMENTED` / queue select-bale rejected

### Platform

- Modular monolith API + worker
- PostgreSQL, transactional outbox, audit, idempotency records
- Health, readiness, metrics, Pino, throttling, Swagger (non-prod)

---

## Partial

| Item | What exists | What does not |
| --- | --- | --- |
| Flutter vs API | Core salon loop + admin queue + VIP UI in current repository HEAD | User admin, salon PATCH, void, segments screen, standalone transactions |
| Campaigns | Per-customer MessageRequest | Campaign aggregate, recipient lists as a first-class entity, send-all |
| Outcome measurement | EVENT owner view + customer OBSERVED/COMMITMENT_BACKED evidence | Cohort analytics, rates, incremental/causal revenue |
| Contact policy | Platform-admin future-send stop for a canonical phone | Initial marketing consent proof and a self-service opt-in/opt-out center |
| VIP Bale | Status + API rejection | Safir send for VIP phones |
| Intelligence scale | SQL aggregates for visits | Uncapped, indexed serving for large tenants |
| Commercial access | Manual receipt approval, repeat purchases, prepaid VIP credit and allocation, separate VIP entitlement | Recurring subscriptions, invoicing, payment gateway |
| Redis | Compose + required env | Application client |
| `GET /auth/owner` | Exists | Product surface; leftover auth probe |
| Phone-first onboarding | OTP possession and completion; one restricted owner; versioned agreement presentation/acceptance; manual card-transfer instructions, receipt upload/review, admin approval, and Flutter screens. All three write-path flags default off | Live OTP/cutover, legal approval, operator publication of `CONTRACT_V2` on the target API, actual bank-transfer verification, and a payment gateway |

---

## First release

The implemented salon loop in this file is the first-release scope: phone login, optional phone signup/onboarding flags, customers, completed visits and sales, derived intelligence, opportunity actions, ordinary and VIP message **intent**, and platform-admin **manual** sending.

First-release operating mode for sending remains **manual admin processing**. The worker Bale path exists for ordinary messages and is not required to operate the first release. VIP Bale stays unimplemented.

Deferred after first release (not implementation tasks now):

- Automatic VIP provider sending
- Automatic activation-receipt deletion in the isolated release runtime. VIP sample recovery already cleans eligible abandoned objects.
- Large-data query tuning (dashboard/revenue-drop spills, indexes, cache, partitions)
- Public-host commissioning and off-host backup operations. The single-server package and encrypted capture/restore procedure are in [the release runbook](../infra/production/README.md).

## Deferred (allowed later, not current work)

- Beauty product price intelligence / Product tables
- Visit/transaction Excel import
- Customer notes, visit notes, service category/price list
- HIGH_VALUE / GROWING_VALUE spend segments
- Cross-sell opportunities from service mix
- Configurable retention thresholds per salon
- Message retention archive policy (recommended 24 months)
- `pg_trgm` / prefix search
- Redis-backed throttle for multi-instance API
- PostgreSQL RLS
- Refresh tokens
- VIP Bale
- Influenced-revenue reporting
- Marketplace, suppliers, ordering
- Attribution / commissions / rewards

---

## Explicitly out of scope

```text
Booking, reservations, calendar, staff scheduling
POS, payment gateway/processing, cash drawer, tax accounting (manual onboarding transfer and receipt review are implemented separately)
Payroll, employee commission engine
Inventory ERP
Supplier marketplace, ratings, checkout, delivery
Generic CRM for non-salons
LLM/autonomous messaging agents
Microservices, Kafka, CQRS, event sourcing, sharding
```

If a change starts to become one of these, stop.

---

## Success condition

The MVP is successful when salons **identify customers, take retention (or VIP) actions, and can see return visits / completed revenue** — not when every long-term wedge exists.

Older drafts that listed Campaign modules and Product Price screens as MVP are **superseded**.
