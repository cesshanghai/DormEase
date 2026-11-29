# Mission 6 — Final Deployment Review & Go/No-Go

## Final Verdict

**NOT READY — SPECIFIC BLOCKERS.** Do not deploy the pending Rules/Functions/Hosting changes to the live project yet. The project targeting is explicit, but the Rules currently deny a legitimate Admin maintenance workflow, audience restrictions are broader for signed-in tenants than their UI labels imply, the Hosting artifact is absent, and the live receipt counter/data state and existing deployed versions have not been checked. No live or emulator access was performed.

## 1. Actual Pending Changes Reviewed

Focused review of the current working-tree state covered `.firebaserc`, `firebase.json`, `firestore.rules`, `functions/package.json`, `functions/index.js`, `functions/reset-password.js`, `lib/firebase_options.dart`, all three Firebase bootstrap entrypoints, `lib/core/firebase_emulators.dart`, and the relevant Db/UI callers for Rooms, Tenants, Billing/Receipts, Maintenance, Announcements, Guest Applications, and lifecycle operations.

The working tree also has many existing modified and untracked app, dependency, generated, and documentation files. They were preserved. This is a review of relevant deployment paths, not a claim that every unrelated presentation-only diff was line-reviewed.

## 2. Firebase Target Confirmation

| Target | Current value | Finding |
|---|---|---|
| Confirmed live Firebase project | `dormease-1e968` | Matches owner confirmation and inspected Flutter/Android project configuration |
| Project number | `480125179885` | Matches owner confirmation and the local Android configuration |
| CLI alias | `live` → `dormease-1e968` | `.firebaserc`; no `default` alias |
| Functions deployment script | `--project dormease-1e968` | Explicit |
| Rules deployment script | `--project dormease-1e968` | Explicit |
| Hosting deployment script | `--project dormease-1e968` | Explicit |
| Emulator start/test scripts | `--project demo-dormease` | Explicit local test identity; not the live project |
| Admin/Tenant Firebase options | `dormease-1e968` | Same generated options are used by `main_admin.dart`, `main_tenant.dart`, and `main.dart` |

`configureFirebaseEmulators()` checks the initialized project ID and refuses a mismatch. When emulator routing is enabled, it points Auth, Firestore, and Functions to loopback/emulator-host addresses; it does not change the initialized project ID. The emulator scripts use `demo-dormease`, so Flutter-to-emulator tests still need matching SDK project identity before they can be considered verified. No command in this review contacted Firebase.

The `functions` package `logs` script is not project-pinned. It is not a deployment command, but should use `--project dormease-1e968` before operators rely on it with no default alias.

## 3. Live-Data Impact Assessment

**Deploying these resources does not itself run a migration or mutate Firestore documents or Auth users.** The current Functions exports are callable functions; no scheduled or Firestore-triggered migration was found. However, deployed code exposes explicit operations that can affect live data when invoked:

- `refreshLateFees` recalculates and writes `lateFee`/`overdueDays` for unpaid bills. The Admin Payments page calls it when opened. It skips bills whose status is `paid`.
- `generateBilling` creates monthly bill documents when an Admin requests it.
- Payment verification, cash payment, manual payment, proof rejection, and bill deletion mutate bill/payment records on explicit Admin action. `deleteBill` deletes the selected bill without a status check.
- Receipt viewing can call `allocateReceiptNumber`, which writes `counters/receipt` and `bills/{id}.receiptNo`. If the counter is missing/stale, it starts at `0` and does not find the current maximum receipt number. **Before enabling allocation on live bills, verify the highest already-issued receipt and seed/confirm the counter through an approved process.** Current live counter and bill values were not inspected.
- `manageTenant` can delete a tenant profile, user profile, reservations, and Auth account after Admin request when it finds no bill or maintenance history. It refuses deletion when bill/maintenance history exists. This is an explicit action, not deployment behavior.
- `resetTenantPassword` callable changes a tenant Auth password and sets `mustChangePassword` on explicit Admin request. The local utility is separately guarded by typed live-project confirmation.
- `manageRoom` updates room data and updates tenant `roomNumber` snapshots when an Admin renames a room. Assignment fields/reservations are maintained by explicit callable operations.
- Guest conversion/provisioning and tenant lifecycle callables create/update/delete only as explicit Admin workflows request them.

No automatic user-role rewrite, bulk tenant update, account reset, payment rewrite, or room/bed migration is performed merely by deploying these files. Existing records can be affected later by the listed workflows.

## 4. Firestore Rules Review

### Confirmed deployment blocker: Admin work-order creation is denied

`lib/admin/maintenance_page.dart` calls `Db.logWorkOrder()` for Admin-created work orders. `lib/core/services/db.dart` writes a maintenance document directly; an internal work order uses the Admin UID as `tenantId`, and an assigned work order uses status `in_progress`. But `firestore.rules:97-103` permits creation only when `tenantAccountEnabled()` is true and `status == 'pending'`. `tenantAccountEnabled()` requires the caller's profile role to be `tenant`, so Admin creation is denied in every case. The Admin UI even reports that Rules should allow Admin work orders, but the pending Rules do not. Rules and this client path need a reviewed compatible authorization condition before deployment.

### Confirmed audience enforcement gap

`firestore.rules:107-112` permits every signed-in account to read every announcement document. `Db.announcements()` filters out `guests` only in the client (`lib/core/services/db.dart:123-125`); that is presentation filtering, not authorization. A tenant can directly read documents marked “Guests only.” Anonymous reads are limited to `public`/`guests`, and Admin announcement writes validate supported audiences. Decide whether “Guests only” is a true access boundary; if so, role-aware Rules and a server-compatible tenant query are required before deployment.

### Other relevant Rules findings

- **Admin authorization:** Rules and callable checks read `users/{uid}.role`; client profile changes cannot affect protected `role` and lifecycle/onboarding fields. Admin profile name/contact/signature updates remain allowed. No role-changing Admin client flow was found.
- **Tenant access:** tenant and bill reads require the caller's own UID plus an enabled tenant profile; moved-out access is disabled through the profile flag. User owner profile reads remain available.
- **Rooms, tenants, guest applications, reservations:** room reads require sign-in; direct room/tenant/reservation writes are denied. Guest applications are Admin-readable and client writes are denied; public submissions use a callable. This matches current Db callables.
- **Bills/receipts:** direct client bill creation/deletion is denied; financial and receipt fields are protected from Admin client updates. Tenant proof upload is limited to their own pending bill with no existing proof. `sendReminder` remains an Admin direct update to non-financial reminder fields. Receipt allocation uses an Admin callable.
- **Maintenance:** tenant-owned pending requests remain supported. Admin updates/deletes remain allowed, but Admin create is blocked as described above.
- **Guest QR:** direct anonymous room reads are denied; the public callable returns only room number, capacity, and status.
- **Staff:** Admin direct CRUD remains allowed, consistent with `staff_page.dart`.

Rules were inspected statically only. No Rules compiler or emulator result is available in this mission.

## 5. Cloud Functions Review

- `functions/package.json` declares Node.js 22 and installed dependencies resolve locally as `firebase-admin@12.7.0` and `firebase-functions@6.6.0`. Firebase currently lists Node.js 22 as a supported Functions runtime. [Firebase runtime documentation](https://firebase.google.com/docs/functions/manage-functions)
- The exported operations are callable Functions; protected operations check authentication and Admin profile authorization, while public room details and guest application submission are intentionally public. Tenant late-fee refresh is scoped to the authenticated tenant's bills.
- Room/tenant/lifecycle/billing/receipt writes use transactions in the reviewed paths. These transaction behaviors have not been tested against a live project or the current emulator setup.
- Functions deployment requires the project to be on the Blaze plan; this project's billing plan and required APIs/IAM were not remotely checked. Firebase states that Cloud Functions deployment requires Blaze and uses Cloud Build/Artifact Registry. [Firebase Functions deployment requirements](https://firebase.google.com/docs/functions/)
- Deploying this source can create/update the callable exports, but the currently deployed function names/regions were not inspected. Review any Firebase CLI stale-function deletion prompt and abort removals until individually approved.
- The password-reset utility's confirmation guard is present; it was not executed against Firebase.

## 6. Exact Deployment Scope

| Component | Proposed? | Reason / gate |
|---|---|---|
| **A. Firestore Rules** | Yes, after correction and compatibility checks | Required to enforce protected callable writes. Do not deploy until Admin maintenance creation is fixed and audience policy is decided. Also stage after compatible Admin Web and Android clients are available; older clients using direct writes may be denied. |
| **B. Cloud Functions** | Yes, after emulator tests and live preflight | Required for Admin room/tenant/billing/lifecycle/receipt callables and public QR/guest submission. Confirm Blaze, APIs, IAM, regions, and deployed function inventory. |
| **C. Hosting** | Yes, only if the new Admin Web source is ready | New Admin client uses the callable architecture. `build/web/index.html` is currently absent, so build/review the artifact before Hosting deploy. Android Tenant code requires a separately built/distributed app; Hosting does not release it. |
| **D. Firestore indexes** | No current deployment | No `firestore.indexes.json` or index declaration exists. Add/deploy only if verified query errors demonstrate a required composite index. |

Prepared commands (not run), from the app workspace:

```powershell
npm --prefix functions run deploy
npm --prefix functions run deploy:hosting
npm --prefix functions run deploy:rules
```

Each script explicitly uses `--project dormease-1e968`. Recommended order is Functions, then Hosting and the reviewed Android release, then Rules after old-client compatibility is resolved. The services are not deployed atomically.

## 7. Rollback Strategy

Before deployment, save the currently deployed Rules, record Functions names/regions and source revision, record the Hosting release, and capture the current receipt counter/max-issued receipt number.

- **Functions:** redeploy the recorded prior source/revision with an explicit project. A deployed callable may already have been invoked; redeploy does not reverse its data changes.
- **Rules:** restore the saved Rules file and deploy only Rules with the explicit project. Rollback can restore access but may also restore weaker prior protections.
- **Hosting:** use Firebase Hosting release rollback to restore the recorded previous Admin release. Android requires a separately distributed corrected/previous compatible build; it cannot be rolled back via Hosting.
- **Functions succeed, Rules fail:** the new Functions remain deployed, while old Rules remain. The app may still use old direct-write paths; pause rollout and either complete Rules only after fixing the blocker or redeploy prior Functions if needed.
- **Rules succeed, app breaks:** restore the saved Rules immediately and roll back Hosting; stop Android distribution and prepare a compatible app release. Existing app sessions/installed versions may continue using old behavior.
- **Not automatically reversible:** deleted bills/tenant/Auth accounts, changed passwords, assigned receipt numbers, and any callable writes already made. These require verified backups/reconciliation; deployment rollback alone cannot restore them.

## 8. Remaining Verification Limitations

- No Firebase CLI commands, remote inspection, deployment, or live data access occurred.
- Firebase Emulator integration/Rules tests were not run; no emulator startup was attempted.
- Node unit tests do not verify Firestore Rules or callable transactions.
- Dart formatting/analysis is unverified; the local Dart launcher stalled in the previous bounded check. No long Flutter build was run.
- Admin Hosting artifact is absent.
- Current live rules, functions, Hosting release, receipt counter, existing client versions, Firebase billing plan, Auth settings, and Functions IAM/API state remain unverified.

## 9. Bounded Local Verification Results

| Check | Result |
|---|---|
| Node syntax (`index.js`, `reset-password.js`) | Passed |
| Node unit tests | Passed: 23/23 |
| Functions dependency tree (`npm.cmd ls --omit=dev --depth=0`) | Passed: Admin 12.7.0; Functions 6.6.0 |
| Project/alias/deploy-script consistency | Passed: live alias and deploy scripts use `dormease-1e968`; emulator scripts use `demo-dormease` |
| `git diff --check` | Passed, with line-ending warnings on pre-existing generated Linux/macOS/Windows plugin files |
| Rules compilation / emulator tests | Not run |
| Dart analysis/format | Not verified |
| Hosting build | Not run; current `build/web/index.html` absent |
| Live Firebase operations | Not run |

## Final Decision

**NOT READY — SPECIFIC BLOCKERS.** First correct/test the Admin maintenance-create Rules/client mismatch, settle the signed-in announcement audience policy, and preflight the live receipt counter. Then verify Rules and callable behavior locally, confirm billing/IAM/current deployed versions, build and review Hosting plus the Android release, and stage deployment with Rules last. No deployment or live data operation occurred during this review.
