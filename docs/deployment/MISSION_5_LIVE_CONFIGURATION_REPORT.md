# Mission 5 — Live Firebase Configuration & Deployment Preparation

## Verdict

**NOT READY — CONCRETE BLOCKERS.** Local targeting safeguards now explicitly identify the confirmed live project, but this workspace contains substantial uncommitted application, Rules, and Functions changes that have not had emulator/rules runtime verification. Deploying those changes to a project containing real DormEase data without reviewing their live impact is not yet a controlled deployment.

## Changes Implemented

- Added a named `live` alias in `.firebaserc` for `dormease-1e968`; no default project alias is set, so bare CLI deployment commands do not acquire an implicit target.
- Updated `functions/package.json` deployment scripts so Functions, Firestore Rules, and Hosting commands each include `--project dormease-1e968` and run from the workspace root.
- Added a startup guard in `lib/core/firebase_emulators.dart`. All Admin/Tenant entrypoints call this helper after Firebase initialization; it now stops startup if the initialized Firebase project ID is not `dormease-1e968`.
- Added a required explicit live-project confirmation environment value to `functions/reset-password.js`; without it, the utility exits before initializing Firebase Admin or contacting Firebase.
- No application authentication or tenant data behavior was changed. No Firebase command was run.

## Firebase Target Confirmation

| Item | Value | Evidence |
|---|---|---|
| Confirmed live project | `dormease-1e968` | Owner decision; matches local Flutter options and Android config |
| Firebase project number | `480125179885` | Owner decision; Android config project identity matches |
| Firebase CLI alias | `live` → `dormease-1e968` | New `.firebaserc`; no default alias is set |
| Admin app target | `dormease-1e968` | `lib/main_admin.dart` uses shared `DefaultFirebaseOptions` |
| Tenant app target | `dormease-1e968` | `lib/main_tenant.dart` uses shared `DefaultFirebaseOptions` |
| Emulator/test ID | `demo-dormease` | Emulator scripts/tests; not a hosted target |

Flutter options, Android Google Services configuration, and the project identity in `firebase.json` are consistent. The emulator mode remains opt-in; emulator runs must use the `demo-dormease` identity in a consistent Flutter/emulator setup and must not be confused with live mode.

## Deployment Safeguards and Configuration Findings

- Functions deploy script now targets the full project ID explicitly. The repository has a named `live` alias for operator clarity but no default alias; all prepared deployment scripts pass the explicit project ID.
- Rules and Hosting now have separate explicit-target scripts.
- No `firestore.indexes.json` or index manifest exists, and `firebase.json` does not declare one. No indexes deployment is currently configured or needed by the repository configuration. If a verified query later requires a composite index, add and review the manifest before deploying it.
- `firebase.json` includes Functions, Firestore Rules, and Hosting. It does not configure Storage Rules or Auth provider settings.
- Functions declares Node.js 22. Firebase's current Functions documentation lists Node.js 22 as a supported runtime. This is a compatibility check only; remote IAM, billing/plan, API enablement, and deployed runtime state were not inspected. [Firebase Functions runtime documentation](https://firebase.google.com/docs/functions/manage-functions)
- Hosting deploys the existing `build/web` directory. A fresh Admin web build is a pre-deployment requirement; it was not run in this mission.

## Dangerous Utilities Reviewed

- `functions/reset-password.js` — uses Application Default Credentials and changes a tenant's Auth password plus `mustChangePassword` in Firestore. It hardcodes the confirmed live project. A typed environment confirmation for `dormease-1e968` is now required before initialization. **Not executed.**
- `functions/create-emulator-admin.js` — explicitly sets Auth and Firestore emulator hosts and uses `demo-dormease`; appears limited to local emulator seeding. **Not executed.**
- No standalone migration, bulk cleanup, or general production seeding script was found in `functions/`.
- Callable Functions that update production records are application backend operations, not local utility scripts; they were not invoked.

## Tests and Checks

- Node syntax: **Passed** — `functions/index.js`, `functions/reset-password.js`.
- Local config parse: **Passed** — `.firebaserc`, `firebase.json`, and `functions/package.json` parse as JSON.
- Config consistency: **Passed** — Flutter Firebase options contain only `dormease-1e968`; Android project ID matches; configured Firebase resources are Functions, Firestore, and Hosting.
- Local Functions dependencies: **Passed** — `npm.cmd ls --omit=dev --depth=0` found `firebase-admin@12.7.0` and `firebase-functions@6.6.0`, matching the lockfile.
- Node unit tests: **Passed, 23/23** — authorization, billing, room/bed integrity, tenant lifecycle, and tenant onboarding suites.
- Live password-reset guard: **Passed** — a local invocation without the required confirmation exits before Firebase Admin initialization.
- Dart formatting/analysis: **Blocked** — both `dart --disable-analytics format --output=none --set-exit-if-changed lib/core/firebase_emulators.dart` and `dart --disable-analytics analyze lib/core/firebase_emulators.dart` produced no output within 10 seconds and were interrupted. No Flutter build was attempted.
- `git diff --check`: **Passed** — reported only line-ending conversion warnings for pre-existing generated Linux/macOS/Windows plugin registrant files.
- Firebase Rules/runtime tests: **Not run** — no emulator startup or download was attempted, and no hosted project was contacted.
- Deployment: **Not run**.

## Proposed Next Deployment Mission

**Target:** `dormease-1e968` (confirmed live project). Execute only after the project owner reviews the exact source diff and approves the deployment window.

### Components in scope

1. Firestore Rules (`firestore.rules`).
2. Cloud Functions (`functions/`).
3. Hosting (`build/web`) only after a fresh Admin Web build is produced and reviewed.
4. Firestore indexes: none currently configured; do not deploy index changes unless a verified requirement and reviewed manifest are added.
5. No Auth provider configuration or Storage Rules are configured for CLI deployment in current `firebase.json`.

### Pre-deployment gates

1. Review the complete pending diff, especially Firestore Rules, payment/receipt, tenant lifecycle, provisioning, and Functions changes.
2. Complete Rules compilation and callable/Rules emulator integration tests on synthetic data; resolve the current emulator tooling blocker without connecting the test suite to the live project.
3. Run Dart formatting, analysis, and a fresh Admin Web build; review generated output.
4. Confirm Firebase Console Authentication provider, authorized domains, Functions APIs/IAM/billing, and Hosting domain for the project. No Console settings were checked here.
5. Back up the currently deployed Rules and record the current deployed Functions/Hosting versions before deployment.
6. Use a reviewed deployment window and verify Admin and Tenant workflows immediately afterward. Do not use real tenant accounts for destructive tests.

### Exact deployment commands — future approved mission only

Run from `C:\Dev\DORM_EASE\DormEase-App`; these commands were **not executed**:

```powershell
npm --prefix functions run deploy:rules
npm --prefix functions run deploy
npm --prefix functions run deploy:hosting
```

Each script pins `--project dormease-1e968`. Rules and Functions should be deployed only after their emulator checks pass. Hosting should be deployed only after the built Admin app is confirmed. There is no index deployment command because no index manifest exists.

### Effects and rollback

- Rules deployment can deny existing Admin/Tenant operations if rules and shipped clients are incompatible. It does not itself rewrite Firestore documents.
- Functions deployment can change server behavior for current users and may require compatible client code. It does not itself migrate collections, but callable behavior may affect live data operations.
- Hosting deployment replaces the current Admin web release and may affect active Admin users.
- No migration or bulk data change is proposed. Still, callable operations used after deployment can mutate live records; verify with authorized synthetic or explicitly approved test accounts only.
- Before deployment, preserve the current deployed Rules, Function versions/source revision, and Hosting release. If a check fails, stop. Roll back Rules to the saved ruleset, redeploy the previously recorded Function source/revision, and restore the previous Hosting release using the Firebase Console release rollback. Confirm Admin and Tenant sign-in and read/write workflows after rollback.

## User Testing Checklist — After Deployment Only

### Admin

- Sign in and confirm the Admin app opens against the intended project.
- Dashboard: inspect occupancy and collection figures for plausibility; do not alter historical records for testing.
- Rooms: view availability/status; if creating/editing a room, use only an owner-approved synthetic room and remove it only through approved cleanup.
- Tenants: inspect a known record; verify lifecycle status and room assignment. Test activation, Temporary Away/Return, and Move-Out only with explicitly approved test records.
- Guest applications: inspect existing workflow; submit/convert only a synthetic application with approval.
- Payments/receipts: inspect existing bill and receipt display. Do not verify, reject, or record cash against a real tenant bill as a test.
- Maintenance: inspect the request workflow; use a synthetic request if creating data is approved.
- Announcements: inspect visibility; publish only an approved test announcement.
- Reports: no standalone Reports screen was found in `lib/admin/`; omit this workflow unless a separate implementation is identified.

### Tenant

- Sign in with an explicitly approved test account; confirm the Tenant app and access gate.
- Inspect Profile, Home/dashboard, room assignment, bill/outstanding balance, History, and Announcements.
- Inspect payment proof submission without submitting real payment evidence.
- Inspect maintenance request flow using synthetic content only.
- Verify Temporary Away/Return through the Admin side only with an approved test tenant; confirm the bed remains reserved.
- Do not process a real tenant Move-Out or alter real payment/account data for demonstration testing.

**Do not begin this checklist until the deployment mission is completed and the test records/accounts are authorized.**

## Known Blockers

1. **Pre-deployment verification gap:** Firestore Rules and callable transactions have not been verified against the current code using emulators; Flutter analysis/formatting is still blocked by the local Dart launcher stall.
2. **Web artifact not verified:** `build/web` must be generated and checked before Hosting deployment.
3. **Live project settings unknown:** Firebase Console Auth configuration, authorized domains, Functions IAM/billing/API status, and current deployed Rules/Functions/Hosting versions were not inspected.
4. **Working tree is broadly modified:** This mission preserved all existing changes. The pending diff requires owner review before any live deployment.

## Files Changed in Mission 5

- `.firebaserc` — named `live` project alias, without an implicit default.
- `functions/package.json` — explicit project-pinned Functions, Rules, and Hosting scripts.
- `functions/reset-password.js` — typed confirmation guard before live mutation.
- `lib/core/firebase_emulators.dart` — runtime project ID guard shared by app entrypoints.
- `docs/deployment/MISSION_5_LIVE_CONFIGURATION_REPORT.md` — this report.

No deployment, Firebase Console change, hosted query, account operation, or live data mutation occurred.
