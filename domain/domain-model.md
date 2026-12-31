# Domain model

**Status:** Current domain (reconciled with schema and use-cases)  
**Physical tables:** `architecture/data-model.md`  
**Money:** `domain/financial-domain.md`  
**Messaging:** `docs/messaging-domain.md`

Do not treat Campaign, Product, ProductPrice, Supplier, or Appointment as current entities. They are not in the schema.

---

## 1. Loop

```text
Salon (tenant)
  User (operator)
  Customer (salon client)
    Visit          ← business fact
    Transaction    ← financial fact
        TransactionItem + Service
  Intelligence     ← derived on read
  OpportunityAction ← durable human response
  MessageRequest   ← durable send intent
  MessageDelivery  ← execution
```

VIP lives on the tenant but **not** on Customer:

```text
PlatformAdmin
  VipTargetList / VipTargetContact
VipSalonEntitlement
  VipRequest / VipRequestRecipient / VipSampleWork
    → MessageRequest (customerId null, vipRequestId set)
```

---

## 2. Fact vs derived vs execution

| Layer | Concepts | Source of truth? |
| --- | --- | --- |
| Business facts | Salon, User, PlatformAdmin, Customer, Visit, Service | Yes |
| Financial facts | LedgerTransaction (`transactions`), TransactionItem | Yes (amount header) |
| Derived intelligence | status, signals, opportunities, segments, revenue metrics | No — computed |
| Human/operational facts | OpportunityAction | Yes (the salon responded) |
| Recovery fact | ReturnCommitment | Yes (agreed return after SENT outreach; salon user or platform admin actor). Not a Visit or appointment |
| Intent | MessageRequest, VipRequest | Yes (requested) |
| Execution | MessageDelivery, VipSampleWork object storage | Yes (how it was fulfilled) |
| Infrastructure | OutboxEvent, AuditLog, IdempotencyRecord | Yes (ops), not business meaning |

---

## 3. Aggregates

### Salon

Tenant. Owns users, customers, services, visits, transactions, actions, messages, VIP requests. Status `ACTIVE` | `SUSPENDED`. Access `PRODUCT` | `AWAITING_AGREEMENT` | `AWAITING_PAYMENT`. Access is not status and not VIP entitlement. Both awaiting states authenticate only an onboarding session. Duplicate names allowed. Phone-owned salons are created with one owner and `additionalUsersAllowed=false`.

### Agreement acceptance

A published `AgreementVersion` is an immutable copy of a source-controlled contract. The publish command uses `CONTRACT_V2`; earlier V1 evidence keeps its version and digest. A presentation is the server rendering of that version with four user-declared fields. An acceptance is a separate fact: the owner explicitly confirmed that rendered document. For an onboarding owner, acceptance moves the salon from `AWAITING_AGREEMENT` to `AWAITING_PAYMENT`. A repeat purchase by a product owner preserves `PRODUCT`. Acceptance does not create a payment, a visit, a transaction, or a message. Corrections are a new version and a new acceptance.

### User

Salon operator. One salon. Roles `OWNER` | `MANAGER` | `STAFF`. Status `ACTIVE` | `DISABLED`. The login identity is a globally unique canonical phone (`09` + 9 digits). Email, when stored, is optional contact and is not a login. The phone cannot also belong to a platform admin. `ACTIVE` does not by itself grant product access. Last active OWNER cannot be removed/demoted. MANAGER may create/disable STAFF only where the salon allows additional users. OWNER assigns any role on those salons. A phone-owned salon rejects another user. Historical salon rows are not migrated into the phone-first database.

`createdBy` on actions/messages/VIP requests points at a same-salon `users(id, salon_id)` through Phase 8 composite FKs. These enforce new writes; historical rows await explicit FK validation. `ReturnCommitment` creator/updater is XOR: composite salon `(userId, salonId)` **or** `platform_admins.id`, never both, never neither.

### PlatformAdmin

Not a salon user. No tenant. JWT `scp=platform`. The login identity is a canonical phone, unique across salon users. Email is optional contact. Public signup cannot create an admin. The first admin is created by an operator command on a new empty database after that phone is verified, and only while no admin exists. Owns VIP lists and entitlements; dispatches the message queue. Authors support replies on a salon user's conversation; the reply records that admin and does not change messaging or VIP status.

### SupportConversation

One thread per salon user with Platform Admin. Associated with that user's salon for authorization and admin context. A coworker's thread is a different conversation. Messages are immutable text. Not a Customer, MessageRequest, MessageDelivery, or VipRequest.

### Customer

Salon client. Identity: `firstName`, `lastName`, `phoneNumber`. Unique `(salonId, phoneNumber)`. Hard delete only with **no** transactions (including voided) and **no** message history; then visits/actions for that customer may be removed in the same tenant transaction. Audit/outbox rows remain.

### Visit

Completed interaction: `visitedAt` (timestamptz, not in the future beyond small skew). **Not** a booking. No notes column. Optional link from transactions. Multiple visits at the same instant are allowed; duplicates are prevented by idempotency keys, not by unique visitedAt.

### Service

Named offering for line items. Unique `(salonId, name)`. `ACTIVE`/`INACTIVE`. Not inventory, not a price list. Amount is entered per sale.

### LedgerTransaction / TransactionItem

See `domain/financial-domain.md`. Visit link optional. Items RESTRICT-bound to services.

### Opportunity (not a table)

Read-time interpretation: this customer currently qualifies for `REACTIVATION` | `CUSTOMER_RETURN` | `REVENUE_DECLINE`. Must not be stored as the ledger.

### OpportunityAction

Durable record that staff responded to a derived opportunity. Status `OPEN` | `COMPLETED` | `DISMISSED`. Sending a message does not complete it.

`sourceVisitId` snapshots the customer's last visit at open time. It is **not** an FK. It identifies the episode so a new visit can open a new action of the same type. Unique protection: one OPEN per (salon, customer, type); one row per (salon, customer, type, sourceVisitId) via insert `ON CONFLICT DO NOTHING`.

### MessageRequest / MessageDelivery

See `docs/messaging-domain.md`. Intent vs fulfillment. Origins: opportunity (both `actionId` and `opportunityType` set), manual (both null), VIP (`vipRequestId` + recipient snapshot).

### ReturnCommitment

Salon- or platform-admin-recorded fact that a customer agreed to return after an eligible SENT customer (non-VIP) `MessageRequest`/`MessageDelivery`. Stores `expectedAt` (UTC). Not a Visit, appointment, booking, or slot. At most one row per source request and per source delivery. Admin is an actor/provenance source; the row stays tenant-bound to the source message’s salon and customer. `actualVisitId` is **explicit attribution**: set only by arrival (`POST .../arrive`) or correction (`POST .../link-visit`). Independent Visit writes (`POST /visits`, complete-with-sale) do **not** infer a link and do **not** become COMMITMENT_BACKED. `/arrive` refuses to create another Visit (409 `RETURN_COMMITMENT_VISIT_REVIEW_REQUIRED`) when `actualVisitId` is still null and a qualifying later Visit already exists; it does not pick or link that Visit. **Operational openness** is a derived read: `actualVisitId` IS NULL **and** there is no same-salon same-customer Visit with `visitedAt` > source `MessageDelivery.submittedAt` (strict `>`; `createdAt`/`expectedAt` are not the chronology bound). A later Visit can settle follow-up without writing `actualVisitId`. Visit delete unlinks in application code (must not rely on `ON DELETE SET NULL` of composite `(actual_visit_id, salon_id)`). Flutter records/edits `expectedAt` and arrives through the commitment command; it does not invent MISSED/NO_SHOW. Open operational list (`GET /return-commitments/open`) uses that derived predicate, including overdue expected times (overdue ≠ no-show). COMMITMENT_BACKED evidence (explicit `actualVisitId` Visit + associated ledger revenue) outranks OBSERVED last-touch association for the same Visit; an unlinked later Visit remains OBSERVED-eligible.

`VisitIntention` is a separate reported intention to visit. It is not a `ReturnCommitment`, and it does not create COMMITMENT_BACKED or OBSERVED evidence. A linked Visit is the evidence of arrival. An existing customer has returned only when that new Visit is recorded for someone who already had a Visit. A VIP prospect is recorded as acquired only when that Visit is the customer's first Visit and the existing VIP intention is explicitly linked in the same command. Acquisition and return are a current reading of Visit history, ordered by `visitedAt`, then `createdAt` and id. A Visit recorded later with an earlier time keeps the link and changes that reading; it does not freeze an acquisition claim. The link does not mean the VIP message caused the visit or that revenue is attributed to it. An independent Visit does not become VIP acquisition. A new Customer for a VIP arrival is created only inside that successful Visit transaction. A customer intention does not require a SENT message. Its agreed time is `UNKNOWN`, a calendar `DATE`, or an `INSTANT`; unknown and date-only values are not stored as fabricated timestamps and are not overdue. A VIP intention references a same-salon `VipRequest` (and, for Platform Admin manual handling, one recipient) without creating a `Customer`. Salon reads do not include target-list phone or display name. A name or phone is shown only when `contactBasis` is `SALON_SUPPLIED` or `ADMIN_AUTHORIZED`. `WITHHELD` is not consent and is not backfilled from the target list. An Admin disclosure that includes contact details requires both the name and phone and an explicit statement that the prospect authorized sharing them with that salon. A time-only Admin report stays `WITHHELD`. Salon intentions for one VIP request are read in bounded `createdAt DESC, id DESC` pages. A later correction appends a revision and keeps the original claim. Historical VIP rows receive revision 1 from their own stored contact, basis, reporter, and report time; a no-contact inbound row stays `WITHHELD`. Correcting Admin-authorized contact requires a new explicit authorization. Settlement is an explicit Visit link (`/arrive` or `/link-visit`) chosen for that open intention. An independent Visit does not attach itself. Platform Admin may record a customer intention from ordinary message context without creating a delivery or a ReturnCommitment. Deleting that Visit reopens the intention without deleting the report.

There is no weekly owner recovery-outcomes report. COMMITMENT_BACKED and OBSERVED association remains **derived on read** for overall performance, the opportunities workspace, and customer observed-return presentation. Headline money on a commitment-backed Visit is COMPLETED ledger amounts on chronology-eligible linked Visits only. Live derivation; voids and unlinks change later reads. Not a campaign, booking, or incremental-revenue ledger.

Return evidence is selected across the full tenant/customer history before a cursor is applied. For example, a customer message submitted September 9 and Visits on September 10 and 15 select the September 10 Visit as that delivery's **first** OBSERVED return. If the September 10 Visit is explicitly linked to a valid ReturnCommitment, it is shown as COMMITMENT_BACKED in effective evidence; the delivery is not reassigned to September 15. A different eligible message submitted September 14 can select the September 15 Visit. Each Visit first chooses its last-touch eligible SENT non-VIP delivery by `submittedAt` (strictly before `visitedAt`), then delivery `createdAt` and id; visits compete for that delivery by `visitedAt`, then Visit `createdAt` and id. An unlinked later Visit is still a candidate, but cannot reuse a delivery already claimed by an earlier Visit. Effective evidence validates same-salon request/delivery/commitment/Visit customer provenance; an inconsistent historical link remains a stored fact without creating COMMITMENT_BACKED evidence or suppressing another customer's OBSERVED evidence. A provenance-valid explicit link whose Visit predates its own source submission is not COMMITMENT_BACKED, but still suppresses OBSERVED classification of that same Visit under the existing visit-level precedence rule. A later unlinked Visit can settle operational follow-up, but does not fill `actualVisitId`. Completed Visit transactions supply associated revenue once per selected Visit; VOIDED transactions do not. This is association, not causation, and does not rewrite Visit, Transaction, MessageRequest, or MessageDelivery history.

### VIP

- **VipTargetList** — platform list; `PENDING` → `ACTIVE`/`INACTIVE`; `IN_USE` while reserved. Optional canonical `regionCode` (`01`–`14`); null means not regional inventory. Excel import creates `PENDING` with null region and null `catalogMembership`. Platform Admin activation is one PATCH: a canonical region `01`–`14` is required when the list has none, and the write sets `ACTIVE`, that region, and `catalogMembership=ORIGINAL_TEHRAN` together. A list that already has a canonical region keeps it. Omitting `regionCode` or sending the same code activates that list; a different code is a conflict and does not change the row or write a success audit. The activation `UPDATE` enforces the same rule, so a region assigned after the pre-read is not overwritten. Activation is not a region edit. That write is what makes an unreserved list visible to entitled salons in that region. Activation does not grant salon VIP entitlement and does not infer region from phone numbers. Optional `catalogMembership` `ORIGINAL_TEHRAN` is the stored membership flag the salon browse/reserve model still uses; null means the list is not requestable. An already `ACTIVE` list missing region or membership becomes requestable only after that same explicit admin action. Historical lists are not backfilled.
- **VipTargetContact** — phone on a list (optional display name); not a Customer. Phone is the identity.
- **VipSalonEntitlement** — admin-granted product flag; revoke is a timestamp, not a delete of history. Receipt approval / `PRODUCT` access does not grant it. Admin `GET /admin/vip/salons/:salonId/profile` is a live read of entitlement plus all-time VIP/ordinary request and recorded-send counts; it does not write messaging.
- Effective requestability is shared by admin `requestableBySalons`, salon region counts, salon list browse, and reservation. Admin availability is stored `ACTIVE` or `IN_USE` (not `PENDING`/`INACTIVE`) plus `ORIGINAL_TEHRAN` and canonical `regionCode` `01`–`14`. Round capacity is at most three distinct occupying salons in `reservation_round`. Occupying is unresolved work: an unexpired `AWAITING_SAMPLE_WORK` draft, or a submitted/processing request with any recipient still not-yet-queued, queued, or in-pipeline. The third occupying reservation makes the list effectively unavailable; status stays `IN_USE` and is not persisted `INACTIVE`. `IN_USE` is occupancy of the latest reserver, not a closed door. Salon browse also hides a list when that salon has unresolved work for it. `SENT`, `FAILED`, `CANCELLED`, and `GLOBALLY_STOPPED` are terminal. After every recipient is terminal, that salon no longer occupies its slot and may request again in the same round if capacity remains. A cancelled/expired draft is closed and does not keep a round slot. GET does not expire drafts, consume a slot, or change a round.
- Package groups are 30, 50, and 100. A list’s group is the closest of those sizes to its usable contact count; an exact tie uses the larger group; a nonempty count below 30 is group 30; zero usable contacts have no group and cannot be requested. The group is not the recipient quantity. A usable contact is a `vip_target_contacts` row whose stored phone is not an active `platform_message_stops` row. Import already normalizes phones and keeps them unique per list. Cached `contactCount` is not capacity. Stops active at creation are left out of the snapshot. Stops applied after the snapshot remain inside the historical `requestedCount` and are skipped later at execution.
- `effectiveRequestedCount = min(100, usable contacts, remaining credits)`. Remaining quota 0 rejects the create. The client `requestedCount` must equal that server quantity. The confirmed order terms are the list, that quantity, and `geographicRange`. `packageGroup` and the raw usable count are returned for review when the quantity changes. They are not confirmation tokens: a later stop or quota change that leaves the same effective quantity does not conflict. A mismatch is HTTP 409 with `usableContactCount`, `remainingQuota`, `effectiveRequestedCount`, and `packageGroup`, and it does not reserve the list. The snapshot length is that quantity. Historical 30/50/100 rows stay valid. New rows store an integer from 1 through 100. Approved purchases accumulate without a time window. Each qualifying receipt adds 500 credits. A draft reserves its quantity once; submit and dispatch do not deduct it again.
- Each successful reservation inserts one `vip_list_round_slots` row in the list’s current `reservation_round` (slot_no 1–3, one slot per salon in that list/round). The reservation transaction serializes on the list row and rejects a fourth occupying salon; unique constraints protect slot number and salon identity within the round. Mutating expiry and reservation POST delete slots whose requests are no longer occupying. `POST /admin/vip/lists/:id/reopen` increments `reservation_round` for a new three-salon round without cancelling existing requests. Flutter offers this action at zero remaining slots. The API accepts an enabled, classified list when the current round has an occupant or a stored slot row. Replay of the same admin key does not increment again. New round is not required for same-salon reuse after terminal recipients when a slot is free. Deactivation writes `INACTIVE` and blocks new requests without cancelling existing ones. Activation of an occupied `IN_USE` list keeps `IN_USE` and existing requests. `reservedBySalonId` is the latest reserver. `vip_list_round_slots` unique `(list_id, reservation_round, salon_id)` is the database race guard. One awaiting draft per salon remains.
- **VipRequest** — salon request: `requestedCount` is the server-calculated `min(100, usable contacts, remaining credits)` from 1 through 100. Historical 30/50/100 package-group values remain readable; the salon form shows all requestable lists together. Geographic range is **text** (template only); statuses are `AWAITING_SAMPLE_WORK` | `SUBMITTED` | `MANUAL_QUEUED` | `BALE_NOT_IMPLEMENTED` | `CANCELLED`. Reservation TTL is 30 minutes. `reservationRound` records the list round consumed at create. Admin outreach folders group existing VipRequests by `salonId` on read; they are not a new persisted entity.
- **VipRequestRecipient** — immutable snapshot including generated Persian template.
- **VipSampleWork** — metadata; bytes in MinIO.

Purchased credits have no time reset. Approved 50,000,000 IRR receipts contribute 500 each. All submitted requests consume their quantity. Unexpired drafts reserve temporarily, and cancelled/expired unsubmitted drafts release reservations. Five 100-recipient requests can be submitted the same day. Each final request has an independent 30-day fulfillment deadline. Manual admin SENT records fulfill the send obligation.

### ActivationReceipt

Operational evidence that a phone-owned salon uploaded a transfer photograph against an accepted versioned agreement (V1 historical or V2). The photograph becomes `STORED` only after a full JPEG, PNG, or WebP decode; the persisted bytes and SHA-256 stay the original upload. It is not a `Transaction`, not confirmed payment, and not product access. A replacement stays `UPLOADING` until its object is stored and verified; only then does one database transaction mark the previous `STORED` row `SUPERSEDED`, mark the new row `STORED`, and write the `ACTIVATION_RECEIPT_STORED` audit. If that audit insert fails, those phase changes roll back, the new row stays `UPLOADING`, the previous receipt stays usable, and no success audit is visible. The uploaded object can remain because PostgreSQL and object storage are not one transaction. The earlier object is kept. On first activation the salon stays `AWAITING_PAYMENT` until a platform admin approves the current `UNDER_REVIEW` receipt by attesting the exact sentence «واریز را در حساب بانکی بررسی و با این فیش تطبیق داده‌ام». That attestation is the admin’s manual comparison with the bank account. Opening the image does not record it, and a client boolean does not. Rejection keeps the account open and allows another upload while manual transfer is enabled. Earlier receipts and the accepted agreement stay as history.

### OutboxEvent / AuditLog / IdempotencyRecord

Infrastructure. Outbox is at-least-once transport. Most event types have **no side-effect consumer** (no-op, then PROCESSED). Worker executes Bale for `MessageDeliveryActivated` / legacy `MessageSendRequested`. Audit must not store message bodies or secrets.

---

## 4. Intelligence rules (derived)

Defined in `@salon/shared` (`thresholds.ts`, `retention.ts`, `revenue.ts`):

- Default expected return: 35 days (or measured average positive whole-day gaps).
- `AT_RISK` if days since last visit > expected; `INACTIVE` if > 2× expected.
- `REACTIVATION` if overdue and visitCount ≥ 2; `CUSTOMER_RETURN` if overdue and one visit.
- `FREQUENT` signal: ≥ 6 visits and average interval ≤ 28 days.
- Revenue from `COMPLETED` transactions only; `REVENUE_DECLINE` when UTC-month trend is `DECREASING` (previous month must have ≥ 1 completed tx).
- `HIGH_VALUE` not implemented.

Salon-wide intelligence summary covers every tenant Customer through bounded internal batches. Derived segment and opportunity lists globally rank the eligible tenant population before returning cursor pages; an older customer remains eligible regardless of creation order. Results are live derivations, not stored Customer attributes or a snapshot across concurrent writes.

---

## 5. Tenant boundary

Everything salon-owned is keyed by `salon_id`. Platform tables (`platform_admins`, `vip_target_lists`, `vip_target_contacts`) are **not** salon CRM. VIP contacts must not leak into another salon's Customer list. MessageRequest for VIP still has `salon_id` of the requesting salon.

---

## 6. Invariants (selected)

- No future visits (booking).
- Phone canonical `09XXXXXXXXX`.
- Opportunity context on MessageRequest is all-or-nothing (`action_id` null iff `opportunity_type` null).
- Recipient origin XOR: salon customer **or** VIP snapshot, not both, not neither.
- One daily-limit MessageRequest per salon+customer+Tehran date when `counts_toward_daily_limit`.
- One MessageDelivery per MessageRequest.
- Financial rows never cascade-deleted.
- Intelligence must be recomputable from visits + completed transactions.
