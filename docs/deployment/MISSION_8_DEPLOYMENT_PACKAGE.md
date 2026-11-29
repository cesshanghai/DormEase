# Mission 8 — Final Deployment Preparation Package

## Readiness Verdict

**NOT READY — SPECIFIC BLOCKER.** The project target and local deployment commands are explicit, and Mission 7's local Node tests pass. However, Rules/Functions emulator verification is unavailable, the Admin Hosting build and updated Tenant Android release do not exist, and the live receipt sequence has not been reconciled. Deploying current Rules before compatible Admin and Tenant clients are available can break current users. Do not deploy yet.

## 1. Mission 7 Verification

### Work orders

- The Rules now separate enabled Tenant maintenance requests from Admin work orders.
- Tenant creation is constrained to the existing tenant-owned pending-request schema and validates the tenant's identity and room fields.
- Admin work orders validate the role, schema, category, priority, status, assignment/staff state, and report fields. Tenant writes cannot include Admin-only fields.
- Emulator regression cases were added for internal/assigned Admin work orders, valid Tenant requests, unauthorized/anonymous users, forged Admin work orders, and invalid data.
- **Source confirmed; Firestore Rules runtime test not run.**

### Announcements

- Rules permit Admin access to all existing audiences, anonymous access to `public`/`guests`, and enabled Tenant access to `public`/`tenants`.
- `Db.announcements()` uses a Firestore `whereIn` filter for `public`/`tenants`, then sorts those authorized results locally. The Tenant view no longer downloads guest-only announcements for client-side filtering.
- Emulator cases cover allowed and denied document reads and filtered queries by role.
- **Source confirmed; Rules/query runtime test not run.**

### Receipt allocation

- Allocation is Admin-only and remains transactional. An existing bill receipt number is returned idempotently.
- Missing/invalid counters fail closed. Before a new allocation, the transaction checks for an existing bill receipt number greater than the counter and refuses a stale counter.
- Same-bill retry is idempotent; the shared counter serializes concurrent allocations.
- Unit tests cover sequential, missing, and invalid counter inputs. Emulator tests cover missing/stale counter, same-bill retries, and concurrent distinct allocations.
- **Pure tests passed; transaction tests were added but not run.** This check cannot account for paper receipt books, so reconciliation remains required below.

## 2. Exact Deployment Target

**Firebase project:** `dormease-1e968` (confirmed live project). `.firebaserc` contains the named `live` alias and no default alias. Deployment scripts include the full project ID. Emulator scripts explicitly use `demo-dormease`.

Admin and Tenant Firebase options both identify `dormease-1e968`. The Functions deployment source is `functions/`; the Firestore Rules file is `firestore.rules`.

## 3. Deployment Scope

| Component | Include now? | Exact source and reason |
|---|---|---|
| Firestore Rules | Required, but **hold** | `firestore.rules`; contains the work-order and audience authorization fixes. Deploy only after emulator checks and compatible client rollout. |
| Cloud Functions | Required, but **hold** | `functions/`; provides the callable room/tenant/billing/receipt/security operations. Receipt allocation must not be exposed before counter reconciliation. |
| Hosting | **Exclude** | `firebase.json` points to `build/web`, but `build/web/index.html` is absent. A reviewed Admin Web build is needed before Hosting release. |
| Firestore indexes | **Exclude** | No index manifest is configured. Current Tenant announcement filter is on one field and sorts locally. Add indexes only after a verified query requires them. |
| Android app | Not a Firebase CLI component | The updated Tenant Android client needs a separate build/distribution before the stricter Rules are released. No build was run here. |

Functions package details: Node.js 22, `firebase-admin@12.7.0`, and `firebase-functions@6.6.0` are present in the local dependency tree/lockfile. Firebase currently lists Node.js 22 as supported. [Firebase runtime documentation](https://firebase.google.com/docs/functions/manage-functions)

The Functions source ignore list now excludes `**/*.test.js`, `reset-password.js`, and `create-emulator-admin.js` from the deployment package. Runtime helpers such as `receipt_counter.js` remain included. No test/helper or password-reset utility is an exported callable. The package exports the current callable handlers from `functions/index.js` (including tenant lifecycle/provisioning, room/tenant management, billing/payment, receipt allocation, guest application, and public QR operations).

Functions deployment requires a Blaze billing plan; the live project's plan, IAM, and API enablement have not been checked. [Firebase Functions deployment requirements](https://firebase.google.com/docs/functions/)

## 4. Deployment Commands — Future Approved Mission Only

Run from `C:\Dev\DORM_EASE\DormEase-App`. These commands were **not executed**:

```powershell
npm.cmd --prefix functions run deploy
npm.cmd --prefix functions run deploy:rules
```

- `deploy` runs `firebase deploy --only functions --project dormease-1e968`.
- `deploy:rules` runs `firebase deploy --only firestore:rules --project dormease-1e968`.
- No Hosting or index command is included in this package because no reviewed Hosting build or index manifest exists.

Prerequisites include an operator authenticated to the confirmed project with the appropriate least-privilege deployment roles, Firebase CLI availability, confirmed Functions billing/API/IAM setup, passed local Rules/Functions tests, and a saved rollback snapshot. No prerequisite was checked remotely.

## 5. Receipt Reconciliation Before Deployment

Receipt generation for **new, unnumbered bills must remain unavailable** until an owner-approved reconciliation is complete. Do not treat the existence of a counter document as proof it matches physical receipts.

Using authorized read-only access in a separate approved operation, the owner/operator must:

1. Inspect existing `bills` records with a `receiptNo`; confirm the stored values are valid numbers, find the highest, and identify any duplicates or malformed values. Do not renumber historical receipts.
2. Check the last number used in the physical/manual receipt book, if one is used.
3. Read the current `counters/receipt.last`, if that document exists.
4. Set the initial counter to the highest verified value among the existing digital receipts, physical/manual register, and current counter. If values are missing or inconsistent, stop for owner resolution; do not guess.
5. Only after that review, have an authorized operator initialize/update `counters/receipt.last` through trusted Admin access. Client writes are denied by Rules. Verify the written value before permitting new allocations.

No live bill, counter, or physical receipt values were accessed in Mission 8. The source guard detects a missing counter and numeric receipt values above a stale counter, but it cannot discover an unrecorded physical receipt-book number.

## 6. Recommended Deployment Sequence

Deployment across services is **not atomic**. Use this order in a later approved mission:

1. Back up the currently deployed Rules, record existing Function names/regions and versions, save the Hosting release, and reconcile the receipt counter as described above.
2. Run the Rules and callable emulator regression suite plus current Node unit tests.
3. Build and review the Admin Web artifact; prepare and distribute a compatible Tenant Android release. Existing clients may still use direct writes or unfiltered announcement reads that the pending Rules will deny.
4. Deploy Functions first, after receipt reconciliation and Functions prerequisites are confirmed.
5. Deploy the reviewed Hosting release and distribute/install the compatible Android build. Verify those clients while the current Rules still allow the prior behavior where applicable.
6. Deploy `firestore.rules` last, then verify Admin and Tenant workflows with approved QA accounts and records.

### Rollback

- **Functions:** redeploy the saved prior source/revision. This does not reverse writes already made by callable invocations.
- **Rules:** redeploy the saved Rules file. This may restore older, weaker access; use only the exact backup.
- **Hosting:** restore the saved prior Hosting release. Android rollback requires stopping distribution and publishing/installing a compatible corrected build.
- If Functions succeeds but Rules fails, Functions remain deployed; pause client rollout and decide whether to retain or redeploy the previous Functions revision.
- If Rules succeeds but clients fail, restore Rules immediately and roll back Hosting; halt Android distribution and prepare a compatible release.
- Deleted records, changed credentials, payments, and receipt allocations already performed are not automatically reversed by deployment rollback.

## 7. Immediate Post-Deployment Testing Plan

Run only after deployment and only with owner-approved QA accounts/records. These actions create live maintenance documents or may trigger other writes. Do not use real tenant records, real payment proofs, or unapproved accounts. If no designated QA account, room, staff member, or tenant exists, defer write tests until the owner approves and prepares durable synthetic records.

### Admin

1. Sign in and confirm Dashboard loads.
2. Create one clearly labeled internal work order against an approved QA room.
3. Create one assigned work order using an approved active QA staff member.
4. Review an approved QA tenant's maintenance request.
5. Check public, tenant-only, and guest-only announcements using existing approved test records. Confirm a Tenant cannot read guest-only content.
6. Smoke-test room/tenant callable workflows and bill/payment views without settling, deleting, or editing real financial records.

### Tenant

1. Sign in with an approved QA tenant account; verify the correct Tenant app and access gate.
2. Check profile and room assignment read-only.
3. Confirm public and tenant-only announcements appear, and guest-only announcements do not.
4. Submit a maintenance request only using an approved QA tenant; this creates a live maintenance record and may upload a photo to Cloudinary.

### Receipts

Do not open an unnumbered bill in a way that triggers receipt allocation until counter reconciliation and initialization are confirmed. Test only an approved synthetic/QA bill after initialization; never allocate a test receipt on a real tenant bill.

## 8. Remaining Blockers

1. **Receipt sequence is unverified.** Owner must reconcile digital receipts, physical/manual numbering, and the live counter before Functions exposing allocation can be deployed or used.
2. **Rules emulator verification is pending.** Current Auth/Firestore/Functions emulator ports were unavailable, and no emulator was started or downloaded.
3. **Compatible clients are not packaged.** `build/web/index.html` is absent, and no updated Tenant Android build/release is prepared. Rules deployment before compatible clients risks breaking current Admin/Tenant installations.
4. **Live Functions prerequisites and deployed state are unverified.** Blaze plan, APIs/IAM, current Function names/regions, and current Rules/Hosting release were not inspected.

## 9. Local Verification Results

| Check | Result |
|---|---|
| Node syntax (`index.js`, receipt helper/tests, emulator integration test) | Passed |
| Existing Node unit suite | Passed: 26/26 |
| Mission 7 receipt counter unit tests | Passed within the 26 tests |
| Project/alias/script consistency | Passed: project options and deploy scripts use `dormease-1e968`; emulator scripts use `demo-dormease` |
| Functions dependencies/runtime declaration | Passed locally: Admin 12.7.0, Functions 6.6.0, Node 22 |
| Firebase config parse / deployment source paths | Passed |
| Index manifest check | No index manifest configured |
| Hosting artifact check | Not ready: `build/web/index.html` absent |
| `git diff --check` | Passed; line-ending warnings only on pre-existing generated platform files |
| Emulator Rules/callable tests | Not run; local emulator ports/artifacts unavailable |
| Live Firebase access/deployment | Not run |

## Final Decision

**NOT READY — SPECIFIC BLOCKER.** The deployment target and commands are explicit, but do not deploy until receipt reconciliation is complete, Rules/emulator regression tests pass, and compatible Admin Web/Tenant Android clients are ready for rollout. No Firebase CLI, remote operation, live data access, or deployment occurred.
