# Messaging domain

**Status:** Implemented semantics  
**Execution:** `docs/messaging-architecture.md`  
**Provider contract:** `architecture/messaging-bale-safir.md`

Customer messaging is a **human-initiated, one-to-one** operational action. It is not a campaign engine, chatbot, bulk aggregate, or automatic outreach. It is not booking, appointment scheduling, or a discount entity. Composer placeholders such as “فردا ساعت n” are message **content only**.

## Concepts

**MessageRequest** is the durable salon intent: which recipient, which immutable text, requested when, by which salon user, and optionally which Opportunity context. It is tenant-scoped. It does not depend on Bale. It is created **before** admin dispatch. There is one queue for all salon-originated requests (including VIP).

`MessageRequest.recipientPhoneNumber` is the immutable intended execution destination. Customer-origin requests copy the current canonical `Customer.phoneNumber` while creating the intent; VIP dispatch copies `VipRequestRecipient.phoneNumber`. A later Customer edit changes future intents only. `Customer.phoneNumber` remains current CRM contact detail, the VIP recipient remains the campaign snapshot, and MessageDelivery records the outcome against the MessageRequest destination. Idempotent replay returns the original request and destination. No phone is copied to audit or outbox payloads.

Historical customer-origin requests made before destination capture have a null destination: current Customer.phone can only suggest a value, not prove what was intended then. Reads show an empty execution destination for these rows, and admin dispatch/manual completion is rejected. A legacy Bale delivery with a missing or malformed snapshot fails as `DESTINATION_UNVERIFIED` without a provider call. Historical VIP requests already carry the recipient snapshot. The migration's defensive linked-recipient VIP backfill has no reachable row under the predecessor CHECK, which already required a VIP destination; it never reads mutable inventory. A new request always requires a canonical `09` plus nine digits, and the database rejects destination edits after insert.

MessageRequest may optionally carry Opportunity context. When present, `actionId` and `opportunityType` are **both** populated. When absent, **both** are NULL and the request is **manual outreach** (or VIP, which uses `vipRequestId` instead of a customer). Manual outreach is a first-class path, not an error, not a degraded Opportunity, and not a fake OpportunityAction.

| Mode | `actionId` / `opportunityType` | `customerId` | `vipRequestId` |
| --- | --- | --- | --- |
| Opportunity message | both set | set | null |
| Manual outreach | both null | set | null |
| VIP outreach | both null | null | set + recipient snapshot |

Mixed opportunity context (only one of the two set) is invalid (`message_requests_opportunity_context_consistent`: `(action_id IS NULL) = (opportunity_type IS NULL)`). Recipient origin is XOR (customer vs VIP snapshot).

**MessageDelivery** is fulfillment: `BALE` (Bale Safir adapter) or `MANUAL` (human operator). It is created when a platform admin selects a delivery mode. Salon users cannot choose the mode.

**Platform admin** is not OWNER/MANAGER/STAFF. Admins live in `platform_admins` and authenticate with JWT claim `scp=platform` (no tenant id). Local development: `pnpm db:bootstrap-admin`.

## Two salon-customer origins, one pipeline

Opportunity and manual outreach share MessageRequest, the Tehran-day limit, idempotency, transactional outbox, the admin queue, MessageDelivery, and the worker/provider infrastructure. They differ only in business origin/context.

```text
Opportunity path:
Customer → intelligence Opportunity → OpportunityAction → MessageRequest → admin queue → Manual / Bale → MessageDelivery → worker / provider

Manual outreach path:
Customer → MessageRequest (no Opportunity, no OpportunityAction) → admin queue → Manual / Bale → MessageDelivery → worker / provider
```

APIs (STAFF+, JWT tenant; required `Idempotency-Key`; body `{ text }`):

- Opportunity: `POST /intelligence/opportunities/:opportunityType/customers/:customerId/messages`
- Manual: `POST /customers/:customerId/messages`

Manual multi-customer selection is Flutter session state (max 30 in the UI) until a MessageRequest exists. After submit, the durable request is the source of truth. `GET /messages/manual-outreach` lists this salon’s Tehran-day manual requests (both NULL opportunity context) in one tenant-scoped page. Flutter may keep unsent session selections and merge them with that list. Submitted items stay visible, are not editable, and show the current `MessageRequest.status`. There is no campaign and no bulk message aggregate.

`GET /messages/history` lists **all** ordinary (customer-bound, `vipRequestId` null) MessageRequests for the authenticated salon, newest first, with cursor pagination. It is the Opportunities «ارسال پیام عادی» serving path. It excludes VIP. Bodies are omitted. Salon-facing display status maps durable request/delivery facts to `QUEUED` / `PROCESSING` / `SENT` / `FAILED` / `CANCELLED`; `SENT` is a recorded send, not delivery or read.

## Business rules

- Queueing succeeds even when Bale credentials are missing or the provider is down.
- At most one **new** salon MessageRequest per salon + customer + **Asia/Tehran** calendar day (`countsTowardDailyLimit = true`). Historical 1:1 backfill from pre-queue `message_deliveries` is stored with `countsTowardDailyLimit = false` and may share a Tehran day. Stored timestamps remain UTC `timestamptz`.
- Opportunity and manual outreach **share** that daily allowance. An opportunity message and a manual outreach message cannot both consume the same customer’s day. VIP does not count toward it (`countsTowardDailyLimit = false`).
- Idempotency (`Idempotency-Key` + SHA256 payload hash) is separate from the daily limit. Opportunity send uses `OPPORTUNITY_MESSAGE_SEND`; manual uses `MANUAL_OUTREACH_MESSAGE_SEND`.
- Message text is persisted as requested. It is never regenerated from a later template. Stored text is immutable after create.
- Sending a message does not complete an OpportunityAction, create a Visit, or create a Transaction.
- Customer delete is refused while message history exists (same family of protection as financial history).
- Retention: requests and deliveries are kept as operational history. They are not swept by the outbox/idempotency retention job. Recommended review: 24 months, then archive; do not silent-delete to hide history. **Archive job is not implemented.**
- A platform-wide stop is **implemented** for future sends. It is not proof that the recipient originally consented, and it is not a legal-compliance claim. Identity is the canonical `09` + 9 digits destination. Only a Platform Admin registers or lifts it, with reason code `RECIPIENT_REQUEST` and an append-only event. A salon refusal is `GLOBAL_MESSAGE_STOP` / «ارسال پیام به این شماره مجاز نیست» and does not name another salon or list. The stop is effective when its transaction commits. That transaction holds the phone advisory lock, then cancels unsent `QUEUED`/`DISPATCHED` requests and records `message_global_stop_outcomes`. Canonically `SENT` rows stay `SENT`. Lifting does not retry or reopen blocked work. A provider call that already returned before the stop commits cannot be recalled. If the worker process dies during the provider HTTP call, the transaction rolls back, `SENT` is not written, and a stop committed afterward prevents a second call. A file already exported outside the app cannot be recalled. A durable VIP skip stays on that original request after lift, so later dispatch and a newly generated export still omit that recipient. The VIP execution label describes that durable skip and does not say the stop is still active; the active-stop sentence is shown only while the stop itself is active. A new VIP request locks the list’s canonical phones in sorted order before reserving the list, so a stop that commits before that snapshot cannot be included. The new export omits a stop or skip that committed before it acquired that phone's lock.

## Salon-visible statuses

Existing send/get-one/list-by-customer message DTOs still collapse admin dispatch for backward compatibility:

| Request status | `POST` / `GET /messages/:id` / `GET /customers/:id/messages` | UI (composer confirmation) |
| --- | --- | --- |
| QUEUED, DISPATCHED | QUEUED | پیام در صف ارسال قرار گرفت |
| SENT | SENT | پیام با موفقیت ارسال شد |
| FAILED | FAILED | existing failure copy |
| CANCELLED | CANCELLED | لغو شده |

Manual outreach inbox and customer activity expose the durable `MessageRequest.status` directly (no second status model):

| Request status | `GET /messages/manual-outreach` and activity `MANUAL_MESSAGE` | Salon UI |
| --- | --- | --- |
| QUEUED | QUEUED | در صف ارسال |
| DISPATCHED | DISPATCHED | ارسال به اجرا |
| SENT | SENT | ارسال شد |
| FAILED | FAILED | ارسال ناموفق |
| CANCELLED | CANCELLED | لغو شده |

`ارسال شد` is not shown merely because the salon user queued a request. Customer activity is a read projection of visits, transactions, opportunity actions, and manual MessageRequests (one row per request, current status). It does not include outbox, worker, or audit internals, and it does not return message bodies.

`GET /customers/:customerId/activity` is STAFF+, JWT tenant, 404 if the customer is not in the salon, cursor `{ occurredAt, createdAt, type, id }` descending, page 200. Opportunity activity omits `DISMISSED` Actions (suppression, not completed work).

Daily limit: HTTP 409 `MESSAGE_DAILY_LIMIT_REACHED`.

## VIP outreach

VIP is a separate product capability. It does **not** create salon `Customer` rows and does not use a second queue.

**VipTargetList** is a platform-admin owned list of phone contacts (optional display name; max 100 per import; more than 100 data rows rejects the whole file). Excel must include `شماره تلفن`; `نام` is optional. Empty or absent names persist as null — they are not invented. Optional `regionCode` (`01`–`14`) is canonical Tehran inventory identity; historical test lists stay null and are excluded from `GET /vip/regions` and `GET /vip/lists?regionCode=`. Status: `PENDING` (imported) → `ACTIVE` / `INACTIVE`; `IN_USE` is occupancy of the latest reserver. Admin availability is `ACTIVE`/`IN_USE`. Round capacity is three distinct occupying salons in `reservation_round`, stored as `vip_list_round_slots`. Opening a Flutter screen does not reserve. Abandoned `AWAITING_SAMPLE_WORK` reservations expire after 30 minutes and release their provisional slot; GET does not expire them.

**VipSalonEntitlement** is a **product entitlement placeholder**, not a billing or subscription system. Platform admin grants or revokes VIP access per salon. It does not verify payment, create invoices, or pretend a purchase occurred. Flutter cannot forge it. Server checks the entitlement row (`FOR UPDATE` on mutating VIP salon operations). Non-entitled salons receive 403 on VIP mutations/lists and `entitled: false` on `GET /vip/capability`. Audit: `VIP_ENTITLEMENT_GRANTED` / `VIP_ENTITLEMENT_REVOKED`.

**VipRequest** is the salon request: selected list, actual recipient quantity (`min(100, usable contacts, remaining credits)`, 1–100), geographic range text (template parameter only, not geospatial), quota, sample-work metadata. Historical package group values remain in API data, while the salon form shows all requestable lists together. Thus a 52-contact list can create a 52-recipient request, or a 20-recipient request when only 20 quota remains. Recipients are snapshotted at create time (`VipRequestRecipient`) including the generated Persian template. A usable contact is a target row that is not on an active global stop. Later list edits and later stops do not change the historical requested quantity. A list admits at most three distinct occupying salons per reservation round. Occupying is unresolved work: an unexpired draft, or a submitted/processing request with any in-flight recipient. The third occupying reservation makes the list effectively unavailable; stored status stays `IN_USE` rather than `INACTIVE`. `POST /admin/vip/lists/:id/reopen` starts a new round. Flutter offers it at full capacity; the API accepts an admin-enabled catalog list in a canonical region with an occupant or an existing slot in the current round. The same salon cannot request a list while it has unresolved work for it. After every recipient is terminal (`SENT`, `FAILED`, `CANCELLED`, or `GLOBALLY_STOPPED`), that salon no longer occupies the slot and may request again in the same round if admin availability and remaining capacity permit. Two recorded sends out of 100 do not close the request.

Purchased credits have no time reset. Approved 50,000,000 IRR receipts contribute 500 each. All submitted requests consume their quantity. Unexpired drafts reserve temporarily, and cancelled/expired unsubmitted drafts release reservations. Five 100-recipient requests can be submitted the same day. Each final request has an independent 30-day fulfillment deadline. Manual admin SENT records fulfill the send obligation.

A salon may have many submitted or processing requests. `GET /vip/capability` returns at most the 10 most recent as `inProgressRequests` (`createdAt DESC, id DESC`) and `inProgressRequestsHasMore` when older rows exist. The 10-row bound is an API response limit in the capability use case, not shared domain policy. That summary does not hide the region form, does not load recipients or deliveries, and is not a full history. `GET /vip/capability`, `GET /vip/regions`, and `GET /vip/lists` do not run reservation expiry. Overdue drafts stay stored until the background recovery tick, or until that salon's own reserve, upload, or submit. Reserve reclaims only the named list. Quota and browse availability treat an overdue hold as expired without writing. `GET /vip/requests` is the **read-only** paginated full-history path for Opportunities «پیام‌های VIP»: every `VipRequest` for the salon (including after entitlement revocation, with `entitled: false`); live progress and distinct intention/linked-visit recipient counts for that request; no `expireStaleReservations` write on this GET—overdue drafts keep stored status and display derives from `reservedUntil`; target phones stay private; cancelled drafts without a recipient snapshot report metrics as unavailable. New VIP mutations still require an active entitlement. At most one `AWAITING_SAMPLE_WORK` draft may exist per salon (`activeDraft`; `currentRequest` is the same draft). A partial unique index and the locked transaction enforce it. A submitted request keeps its reserved list and recipient snapshots. `IN_USE` is occupancy of the latest reserver. Requestability uses round capacity, not a flip back to `ACTIVE` and not persisted `INACTIVE`. There is no successful terminal VIP-request status; adding one is a separate follow-up. Recipient-level terminal outcomes release the occupying slot so the salon may request again when capacity remains. Public registration does not create an entitlement.

Sample work: 1–3 images, magic-byte validated, stored in MinIO/S3-compatible object storage. A pending upload durably reserves one of the three positions before PUT. The database intent records digest, media type, size, generation, key, owner token, and lease; no database transaction remains open during storage I/O. The API reads the object back and verifies digest/type/size before it creates committed metadata. An expired attempt releases its position; the client resends the bytes to resume it. The durable per-request SHA uniqueness preserves the duplicate-content contract while the request/history exists. Replay by `Idempotency-Key` is guaranteed only for `IDEMPOTENCY_RETENTION_DAYS` (default 7), not indefinitely.

Pre-Phase-10 successful uploads stored an idempotency record pointing directly to committed sample metadata, without an upload intent. A matching legacy replay resolves that exact tenant/request/sample and verifies the historical object before returning the existing response; it creates no new intent or object. Missing or altered bytes fail verification. New uploads still use durable intents. After the idempotency record is pruned, the old key has no replay guarantee; duplicate committed content is rejected rather than uploaded again.

Abandoned-generation cleanup records a durable settlement horizon. The worker performs an early idempotent DELETE and a required final DELETE after that horizon, so a late PUT is reconciled even if its API process exited. Deployment must configure the horizon above the object store and proxy's maximum accepted PUT lifetime; a client timeout alone is not that bound.

Before each intent commits, the API fixes a storage-signed PUT authorization for its generation key with an expiry no later than the upload lease. A paused old process reuses that authorization rather than obtaining a fresh one; disposable MinIO rejected a PUT started after expiry and terminal cleanup. This fences the last permissible PUT **start** without relying on an API-process pause bound. A PUT accepted before expiry can finish later, so the separate settlement horizon must still exceed the measured target storage/proxy completion lifetime. Target expiry behavior, clock synchronization, logging of signed request queries, and bucket versioning remain deployment checks; a finite cleanup setting alone does not establish them.

`AVAILABLE` and `verifiedAt` prove that the recorded bytes were readable and matched metadata at that instant. They do not prove continuing MinIO reachability or prevent later external deletion. Submit reads and verifies every committed sample outside the database transaction, then locks the request, confirms the sample set is unchanged, and checks the reservation against a fresh final decision time. The same time stamps submission and successful verification; expiry during storage reads cannot submit or commit its success evidence. PostgreSQL cannot atomically cover MinIO: an object can disappear after that read and before/after commit. Authenticated download verifies again and refreshes `verifiedAt`; mismatch/unavailability fails without returning bytes. Historical rows migrate with `verifiedAt = NULL` and are not thereby verified.

**Manual dispatch** creates existing `MessageRequest` rows (`customerId` null, `vipRequestId` set, `countsTowardDailyLimit` false) that appear in ارسال پیام VIP (not mixed into ordinary salon folders). Those VIP rows are **manual-only** until VIP Bale is explicitly implemented: `select-bale` / Bale retry on `vipRequestId IS NOT NULL` is rejected and does not create a delivery or call Safir. Campaign-level **Bale for VIP** records `BALE_NOT_IMPLEMENTED` and does not call Safir or create deliveries.

Platform admin messaging has two destinations: **ارسال پیام عادی** (`GET /admin/messages/normal/salons`) and **ارسال پیام VIP** (`GET /admin/vip/outreach/salons`). Both are derived salonId folders. Ordinary folders exclude `vipRequestId`. VIP folders group `VipRequest` by salon. Request display titles are derived (`vipOutreachRequestDisplayTitle`); identity remains `VipRequest.id`. Sent counts use canonical delivery `SENT` + `submittedAt`. That count is a recorded send, not confirmed provider delivery; a `MANUAL` row is an operator mark. Total requested is historical (includes cancelled). `POST /admin/message-queue/:id/cancel` is durable `MessageRequest.status = CANCELLED` for `QUEUED` (no delivery) or manual `PENDING` only — not a hard delete, not allowed for SENT or Bale in-flight. Worker claim excludes `CANCELLED`. Per-recipient «ارسال دستی شد» reuses `mark-manual-sent` (orchestrates select-manual when still `QUEUED`). Capabilities `canCancel` / `canMarkManualSent` are server-owned.

Salon and admin `progress` copy is a read-only projection of the stored request status plus those recipient buckets. After submission the salon uses «درخواست شما ثبت شد، به محض تأیید ادمین ارسال می‌شود» only while no recipient has a recorded outcome. Open work with any recorded outcome says the request is being handled and points to the per-recipient counts. Closed work with no recorded send says handling ended without a recorded send. Closed work with a recorded send says handling ended and points to each recipient’s result. A manual `SENT` mark is one of those recorded sends, not provider delivery. Admin headlines stay split so an operator can see whether dispatch has not started, manual handling is open, closed handling recorded no send, closed handling includes a recorded send, or Bale created no message. Neither projection writes a status or treats a manual mark as delivery. The Opportunities row state is unchanged; a VIP row with delivery mode `MANUAL` and state `SENT` is labeled «ارسال دستی ثبت شده» instead of «ارسال شده». Draft expiry copy is used only when `CANCELLED`, `cancelledAt`, and a null `submittedAt` show that the reservation close happened before submission.

VipRequest dispatch transitions are serialized on the request row: `SUBMITTED → BALE_NOT_IMPLEMENTED`, `SUBMITTED → MANUAL_QUEUED`, or deliberate fallback `BALE_NOT_IMPLEMENTED → MANUAL_QUEUED`. Repeating the Bale placeholder after `BALE_NOT_IMPLEMENTED` is a no-op; Bale can never overwrite `MANUAL_QUEUED`. Manual recipient messages, recipient links, audit, and outbox rows commit in the same transaction as the manual transition. `AWAITING_SAMPLE_WORK` may become `SUBMITTED` or `CANCELLED` under the existing reservation workflow.


## Paid VIP fulfillment

Every approved 50,000,000 IRR receipt buys 500 send credits without a time reset. A salon may submit the balance in one day or over time. Each final request has its own 30-day deadline measured from submittedAt. Requests and failed sends are not completed sends. Platform-admin manual SENT records count as execution under CONTRACT_V2. Read/view/response/visit/revenue outcomes are not promised. Expired unsubmitted drafts release credit while already submitted work retains its purchased allocation. A new accepted agreement and receipt can purchase another 500 credits while product access remains active.

Failed-recipient replacement preserves the previous snapshot and execution history through a forward pointer. The replacement is queued for manual execution within the same request and original deadline. Counts and reservation expiry use vip_current_request_recipients, so each fulfillment slot has one current recipient. Replacement replays are naturally idempotent on the previous recipient. The admin endpoint selects an unused, non-stopped, canonical mobile from an enabled catalog list in the same region. It rechecks phone stops under the shared phone lock, refuses successful/in-flight sends and recipients with visit-intention history, and retains/reclaims the bounded list slot. Existing explicit VIP revocations stay effective after later payments.
