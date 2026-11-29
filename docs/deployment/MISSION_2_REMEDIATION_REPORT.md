# Mission 2 — Security & Deployment Blocker Remediation

**Status: PARTIALLY IMPLEMENTED — local fixes prepared; emulator verification and environment identification remain blockers.**

**Workspace:** `C:\Dev\DORM_EASE\DormEase-App` only

**Remote operations:** None. No Firebase project, Auth account, Firestore data, Rules, Functions, Storage, or Cloudinary configuration was changed remotely.

## 1. Findings Revalidated

| Original finding | Result | Evidence / outcome |
|---|---|---|
| No separate Development/Staging project identified | **Confirmed** | No `.firebaserc`; no Dev/Prod project selection. The local emulator ID is `demo-dormease`. |
| Only hosted project ID identified as `dormease-1e968` | **Confirmed, classification unknown** | Flutter Firebase options and Android config point to this ID. Source does not establish whether it is Dev, Staging, or Production. |
| No explicit Firebase CLI deployment alias | **Confirmed** | `.firebaserc` is absent; the Functions deploy script does not pin a project. No alias or project ID was invented. |
| Admin role modification vulnerability | **Confirmed and locally corrected** | `firestore.rules` allowed Admin updates to `users/{uid}` except for a list that omitted `role`. No client workflow legitimately edits roles; Admin authorization is based on the Firestore profile role, not custom claims. Role is now protected from direct client updates. Emulator Rules regression tests were added but not run. |
| QR room pages conflict with signed-in read Rules | **Confirmed and locally corrected** | `lib/portal/room_portal.dart` routes explicitly describe public QR pages and read a room document without sign-in. `firestore.rules` required sign-in. Room details now use a callable returning only room number, capacity, and status. Public/guest announcements are readable only when the document audience is `public` or `guests`; unfiltered collection reads remain denied by Rules evaluation. Emulator tests were added but not run. |
| Receipt allocation denied by current Rules | **Confirmed and locally corrected** | The prior client transaction wrote `counters/receipt` and `bills/{id}.receiptNo`; no counter rule existed. Allocation now uses an Admin-checked transaction callable, and clients cannot directly modify `receiptNo`. Emulator tests were added but not run. Receipt layout and user-facing numbering behavior were not redesigned. |
| Firebase Authentication Console configuration unverified | **Not confirmed from local files** | Provider enablement, authorized domains, hosted reset templates, and current remote settings require the selected project’s Firebase Console. No remote inspection was performed. |
| Functions IAM, billing, and remote configuration unverified | **Not confirmed from local files** | These are project-level settings and were not accessed. Node 22 remains declared in the Functions package. |

## 2. Changes Implemented

- **`firestore.rules`** — Added `role` and `receiptNo` to protected direct-client fields. Kept rooms unreadable directly to anonymous clients. Allowed anonymous announcement reads only for records whose audience is `public` or `guests`.
- **`functions/index.js`** — Added public `getPublicRoomDetails`, which validates the room record and returns only `roomNumber`, `capacity`, and `status`. Added Admin-only `allocateReceiptNumber`, which rechecks the Admin profile and allocates/returns the bill’s number in one transaction with the shared counter.
- **`lib/portal/room_portal.dart`** — Replaced anonymous direct room-document streaming with the sanitized callable. Existing room menu/info screens remain; room details load on page entry rather than live-streaming changes.
- **`lib/core/services/db.dart`** — Routed `ensureReceiptNo` through the callable while retaining its existing return behavior.
- **`functions/emulator.integration.test.js`** — Added Rules tests for role escalation, permitted profile changes, public room data, audience-filtered announcement reads, and tests for Admin-only/idempotent/concurrent receipt allocation and denied direct writes. Narrowed teardown so it deletes only records owned by this test run, preserving unrelated local emulator data and any pre-existing receipt counter.
- **`docs/deployment/FIREBASE_DEPLOYMENT_READINESS_AUDIT.md`** — Added a note linking the original audit to these local, not-yet-emulator-verified remediations.
- **`docs/deployment/MISSION_2_REMEDIATION_REPORT.md`** — Added this report.

The worktree already contained many changes before this mission. Those changes were preserved; this task only added targeted edits to the files above and did not revert or reset anything.

## 3. Security Impact

- A client can no longer change `users/{uid}.role`, including changing its own profile or another existing profile. Trusted callable provisioning still creates tenant profiles with the tenant role. No Admin role-management callable was found or added.
- The public room pages no longer receive entire room documents. The callable response is an allowlisted three-field projection; room collection reads remain signed-in-only.
- Anonymous announcement queries can return only public/guest audience records. A broad, unfiltered anonymous query is expected to fail under Firestore Rules.
- Receipt counter and number writes now run through an Admin-authorized server transaction. The transaction preserves a number already assigned, serializes concurrent allocations on the counter document, and writes the bill number atomically. Direct client writes to the counter remain denied by default, and direct `receiptNo` updates are explicitly denied.

These are source-level changes only. Rules and callable behavior have not been executed against an emulator during this mission.

## 4. QR Access Decision

The intended access model is **public QR room information with minimal data**, supported by the explicit public route comments and `portalBaseUrl` use. The room pages display room number, bed capacity, and maintenance status; they do not need monthly rate, assignment version, tenant records, or reservation details. A callable returns only those displayed fields and does not expose the `rooms` collection to anonymous Firestore reads.

Visitor announcements retain the existing public/guest audience behavior. Rules now scope anonymous access by each announcement’s audience; tenant-only announcements remain private. The emulator query tests must still confirm that the current Firestore emulator accepts the filtered `whereIn` query under these Rules.

## 5. Receipt Workflow

`counters/receipt` is the shared monotonic counter. Allocation remains first-open/first-numbered and idempotent: repeated calls for one bill return its existing receipt number; different bills serialize on the counter transaction and receive distinct numbers. The Admin UI continues calling `Db.ensureReceiptNo`; no receipt fields, layout, numbering format, or payment acknowledgement design changed.

The emulator test covers unauthenticated/non-Admin denial, denied direct counter and bill-number writes, repeated/concurrent allocation, and distinct allocation across bills. It was **not run**. If the dorm uses a pre-printed booklet, the current counter must be initialized to the owner-confirmed last issued number through a trusted administrative process before first allocation; no counter was changed in this mission.

## 6. Environment Isolation

- Hosted project ID found in the current app configuration: `dormease-1e968`; its Dev/Prod classification is unknown.
- Local emulator project ID: `demo-dormease`.
- No `.firebaserc`, staging alias, or separate staging Flutter options were added.
- Emulator routing remains opt-in. Admin and Tenant default to the same configured hosted Firebase project if the emulator define is omitted.
- The QR portal base URL remains hardcoded to the configured project’s Hosting domain.

There is no safe local deployment-target change without an owner-confirmed staging project ID. The owner must identify an existing isolated Development/Staging project or explicitly authorize creating one in a later mission. Do not infer that `dormease-1e968` is safe for testing.

## 7. Tests

| Check | Result | Notes |
|---|---|---|
| Node unit tests | **Passed — 23/23** | Existing pure helper suite; no emulator or remote Firebase connection. |
| `node --check functions/index.js` | **Passed** | Callable source syntax. |
| `node --check functions/emulator.integration.test.js` | **Passed** | Added integration test syntax only; it does not execute Rules or transactions. |
| Dart analysis | **Passed** | `dart analyze lib/core/services/db.dart lib/portal/room_portal.dart`; no issues. |
| Dart formatting | **Passed** | Both modified Dart files; formatter reported zero changes. `--suppress-analytics` avoided an unrelated telemetry-profile permission warning. |
| `git diff --check` | **Passed** | Targeted changed tracked files. |
| Firestore Rules / callable emulator tests | **Not run / blocked by environment history** | Emulator download/startup was previously blocked. This mission did not start emulators or retry downloads. The added integration assertions are not evidence of a pass. |
| Flutter build/runtime | **Not run** | No long Flutter build or app runtime attempt was made. |
| Firebase CLI validation / remote state | **Not run** | No project selection, Console inspection, or deployment command. |

## 8. Remaining Deployment Blockers

### P0 — Resolve before any Development/Staging deployment

1. Owner identifies and confirms the isolated Development/Staging Firebase project ID and confirms that it is separate from Production.
2. Run the new and existing Firestore Rules/callable integration tests against local emulators; specifically verify role denial, public QR reads, audience-filtered announcements, and concurrent/idempotent receipt allocation.
3. Add a reviewed, explicit project alias and require explicit `--project <OWNER_APPROVED_STAGING_PROJECT_ID>` for deployment. Do not deploy to `dormease-1e968` until its environment designation is established.
4. Review/backup currently deployed staging Rules and resolve any differences before replacing them.

### P1 — Resolve before live workflow testing

1. Verify staging Email/Password provider, authorized domains, password-reset template, and a trusted initial Admin profile bootstrap.
2. Verify Functions billing plan, APIs, deploy/runtime IAM, and budget alerts.
3. Generate staging-specific Android/Web Firebase options and Android Google Services config; make emulator/staging/production selection explicit and align QR links to the selected environment.
4. Verify a successful Flutter Web build before deploying Hosting. Android build is also not recently verified.
5. Confirm the receipt counter’s initial value with the owner if legacy printed receipt numbers exist.

### P2 — Before enabling dependent integrations

1. Validate Cloudinary staging account and unsigned-upload restrictions.
2. Establish whether custom Firestore indexes are required from actual staging query results; no index manifest is currently configured.

## 9. Deployment Readiness Verdict

**NOT READY.** Three confirmed local defects have targeted fixes and regression tests, but no emulator Rules/transaction result is available and the target Development project is still unidentified. No remote configuration has been changed. The local app configuration can still reach `dormease-1e968` when emulator flags are omitted.

## 10. Deployment Preparation Plan

1. Obtain from the project owner: exact isolated staging project ID, confirmation it is not Production, approved Firebase region, and intended Hosting domain.
2. In a separate approved implementation mission, update `.firebaserc`, add staging-specific `lib/firebase_options.dart` and `android/app/google-services.json`, and make Admin/Tenant environment selection explicit. Update `lib/core/config.dart` QR base URL for that staging environment. Do not guess values.
3. Verify and configure manually in Firebase Console: Email/Password provider, authorized domains, reset-email template, billing plan, required APIs, IAM/runtime service identity, budget alerts, and the trusted Admin bootstrap procedure. Confirm any Firebase Storage needs; current app image uploads use Cloudinary instead.
4. Before deployment, back up current staging Rules and document the existing Firestore schema/counter value. There is no migration or bulk data update proposed by this task.
5. Pass Node unit tests, new Firestore Rules/callable emulator tests, Flutter analysis/format checks, and staging-specific integration smoke tests using synthetic accounts/data.
6. After a separately approved deployment mission, deploy Firestore Rules and Functions to the explicit staging ID first. Verify role boundaries, QR access, receipt allocation, rooms, guest conversion, lifecycle, billing, and onboarding. Deploy Hosting only after a successful Web build.
7. Roll back by restoring the saved staging Rules and prior known-good Functions/Hosting versions. Do not promote automatically to Production.

**Future commands only; not executed. Replace the placeholder with the owner-confirmed Staging ID after all P0 items are resolved:**

```powershell
firebase deploy --only firestore:rules,functions --project <OWNER_APPROVED_STAGING_PROJECT_ID>
firebase deploy --only hosting --project <OWNER_APPROVED_STAGING_PROJECT_ID>
```

The Hosting command is conditional on a successful staging Web build and verified `build/web` output. No current command is safe to run with an unverified target.

## 11. Next Mission

**Local Emulator Security Verification and Staging Isolation**, beginning with the owner supplying the exact Development/Staging project ID. First run the role, QR, receipt, and existing regression integration tests locally; then prepare explicit staging app options and deployment targeting. Do not deploy until the emulator checks pass and the project ID is confirmed.
