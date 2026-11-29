# Mission 7 — Deployment Blocker Remediation

## Status

The three Mission 6 blockers have been corrected locally or reduced to a concrete owner action. **Do not deploy yet:** Rules behavior has not been emulator-verified, and the live receipt counter still requires owner-approved reconciliation.

## 1. Admin Work-Order Creation

**Local correction implemented.** `firestore.rules` now has separate strict create predicates for Admin work orders and Tenant requests:

- Admin path requires an Admin profile, exact Admin work-order fields, a supported category/priority, valid description/photo/status/timestamp, and coherent internal-versus-tenant reporter data. An assigned work order must reference an active staff record whose name matches; unassigned work orders must be pending.
- Tenant path accepts only the existing Tenant request schema, checks the caller's enabled tenant profile, tenant ID/name/current room number, supported category, valid Cloudinary photo, and pending status. Admin-only fields such as `internal`, `priority`, and staff assignment are rejected for Tenant writes.
- Existing Admin update/delete and tenant-owned request read behavior remains in place.

Regression scenarios were added to the emulator integration suite for Admin internal creation, Admin assigned creation, a valid tenant request, anonymous/other-tenant denial, Tenant attempts to submit Admin-only work-order fields, and invalid category data.

**Resolution:** Corrected in source; runtime Rules verification is pending because the local Firestore emulator is unavailable.

## 2. Announcement Audience Authorization

**Local correction implemented.** Firestore Rules now enforce the existing audience meanings:

- Admins can read all announcement audiences.
- Anonymous guests can read `public` and `guests` announcements.
- Enabled tenant accounts can read `public` and `tenants` announcements.
- Tenants cannot read `guests`; anonymous users cannot read `tenants`.

`Db.announcements()` now queries only `public` and `tenants` from Firestore, then sorts those authorized records by date locally. Tenant security no longer depends on client-side filtering, and this avoids adding a new audience-plus-date composite-index requirement. The public room portal retains its existing `public`/`guests` query. Integration assertions cover individual reads and audience-filtered list queries for anonymous, tenant, and Admin contexts.

**Resolution:** Corrected in source; runtime Rules/query verification is pending emulator availability.

## 3. Receipt Allocation Safety

**Fail-closed correction implemented.** The callable still allocates inside a Firestore transaction, preserving same-bill idempotency and serializing concurrent allocations through `counters/receipt`. It now:

- Rejects allocation for a bill without a receipt number when the counter document is missing.
- Rejects invalid, negative, non-integer, or exhausted counter values.
- Checks transactionally for any existing bill receipt number greater than the counter before allocating, and fails with an Admin reconciliation message if the counter is stale.
- Leaves an already-numbered bill idempotently readable even if the counter later needs reconciliation.

Pure unit tests cover sequential helper values, missing counter, and invalid counter states. The emulator integration test now covers missing-counter failure, stale-counter failure, idempotent same-bill retries, and concurrent distinct allocations.

**Resolution:** Unsafe zero initialization is removed. **Owner action remains required before first live allocation:** using authorized read-only operational access, determine the highest receipt number already stored in bills and the last number issued from any physical receipt book. Then have an authorized operator initialize `counters/receipt.last` to the greater verified value using trusted Admin access, not a client write. Do not allocate live receipts until this reconciliation and initialization are complete. No live values were inspected or changed here.

## Files Changed

- `firestore.rules` — strict role- and schema-specific maintenance creation; audience-aware reads.
- `lib/core/services/db.dart` — tenant announcement query now requests only tenant-authorized audiences.
- `functions/index.js` — receipt counter missing/stale checks in the allocation transaction.
- `functions/receipt_counter.js` — new pure counter validation helper.
- `functions/receipt_counter.test.js` — new helper tests.
- `functions/emulator.integration.test.js` — work-order, audience, and receipt regression scenarios.
- `functions/package.json` — includes receipt counter tests in `test:unit`.
- `docs/deployment/MISSION_7_BLOCKER_REMEDIATION_REPORT.md` — this report.

All other pre-existing working-tree modifications were preserved.

## Tests Executed

| Check | Result |
|---|---|
| Node syntax (`index.js`, receipt helper/tests, emulator integration test) | Passed |
| Node unit suite | Passed: 26/26 |
| Receipt counter missing/invalid/sequential helper tests | Passed |
| `git diff --check` | Passed; only pre-existing generated-file line-ending warnings |
| Dart formatting (`lib/core/services/db.dart`) | Blocked: Dart launcher produced no output within the 10-second limit and was interrupted |

## Tests Blocked

The Firestore/Auth/Functions emulator integration tests were **not run**. Local ports `9099`, `8080`, and `5001` were closed; `.firebase/emulators` and the Rules unit-testing package were absent in the workspace. No emulator was started and nothing was downloaded. Node syntax and pure unit tests do not prove Firestore Rules or transaction behavior.

## Deployment Impact and Remaining Concrete Gates

1. Do not deploy Rules until the new maintenance and announcement Rules tests run successfully in local emulators.
2. Do not allocate a live receipt until the verified maximum and physical receipt-book sequence are reconciled and the counter is initialized by an authorized operator.
3. Dart formatting could not be verified because the local launcher stalled. No Dart source behavior was otherwise changed beyond the announcement query.

No Firebase CLI command, deployment, remote operation, live read/write, account operation, or receipt allocation occurred.
