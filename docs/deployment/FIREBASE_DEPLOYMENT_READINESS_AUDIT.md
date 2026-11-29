# DormEase Firebase Deployment Readiness Audit

**Audit date:** 2026-11-20

**Workspace:** `C:\Dev\DORM_EASE\DormEase-App` only
**Scope:** Read-only configuration/source inspection and local Node verification. No deployment, live Firebase access, account changes, or remote data operations were performed.

**Mission 2 local update (2026-11-20):** The Admin profile role rule, QR room read path, and receipt allocator have since been locally remediated in the current working tree; see [`MISSION_2_REMEDIATION_REPORT.md`](MISSION_2_REMEDIATION_REPORT.md). Those changes have not been deployed or emulator-verified. The original findings below describe the state at the time of this audit.

## 1. Executive Summary

**Verdict: NOT READY FOR DEPLOYMENT.**

The repository identifies one real Firebase project, `dormease-1e968`, but does not identify whether it is Development/Staging or Production. No `.firebaserc` exists, so there is no checked-in deployment alias or pinned CLI default. Both Admin and Tenant initialize the same project unless the emulator-only flag is explicitly enabled. This is not a safe, separately selectable staging configuration.

There are also blocking Rules/workflow concerns: an Admin client can change a `users/{uid}` profile's `role` because `role` is absent from the protected field list; the public room QR pages read `rooms` and public announcements while current Rules require sign-in; and the receipt allocator writes `counters/receipt` although no Rules match permits that write. None of these was changed in this audit. Firestore Rules were not compiled or run against an emulator.

The Functions source/package is structurally plausible for deployment: it exports callable Gen 2 HTTPS Functions, declares Node 22, and uses Firebase Admin SDK. Official Firebase documentation currently lists Node 22 as supported; Functions deployment requires the Blaze plan. Project billing status, APIs, auth settings, IAM, deployed resources, and current remote Rules cannot be verified from this workspace. [Supported Functions runtimes](https://firebase.google.com/docs/functions/manage-functions), [Functions deployment prerequisites](https://firebase.google.com/docs/functions/get-started)

**Nothing was deployed.**

## 2. Environment Identification

| Item | Verified finding |
|---|---|
| Development Firebase project | **Not configured/identified.** `demo-dormease` is used as the local Emulator Suite project ID, not identified as a hosted staging project. |
| Production Firebase project | **Not designated in repository configuration.** No project is labeled Production. |
| Only hosted project ID in Flutter config | `dormease-1e968` in `lib/firebase_options.dart`, `firebase.json` Flutter metadata, and Android `google-services.json`. Its Dev/Prod designation is **unknown**. |
| Default Flutter target | `dormease-1e968` for Android, Web, and Windows. |
| Default Firebase CLI target | **Not pinned in the workspace.** `.firebaserc` is absent. The CLI's active target could not be established safely. |
| Deployment alias | None checked in. |
| Admin environment selection | `lib/main_admin.dart` initializes `DefaultFirebaseOptions.currentPlatform`, then applies emulator routing only if the define is set. |
| Tenant environment selection | `lib/main_tenant.dart` uses the same initialization and opt-in emulator routing. |
| Other app entrypoint | `lib/main.dart` also initializes the same options and emulator helper. |
| Emulator routing | `USE_FIREBASE_EMULATORS=true`; Web host `127.0.0.1`, Android emulator host `10.0.2.2`; Auth `9099`, Firestore `8080`, Functions `5001`. Defined in `lib/core/firebase_emulators.dart` and `firebase.json`. |
| Other configured platforms | Flutter options exist for Windows; iOS and Linux throw `UnsupportedError`. |

The emulator flag is **opt-in**. If omitted or misspelled, the apps continue to use the configured hosted Firebase project. There is no app-level Dev-versus-Production selector or separate staging Firebase options. `lib/core/config.dart` also hardcodes the portal base URL to the `dormease-1e968` Hosting domain, so a future staging build could produce QR links back to the other environment.

Safe local emulator launch commands, after emulators are already available:

```powershell
flutter run -d chrome -t lib/main_admin.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=FIREBASE_EMULATOR_HOST=127.0.0.1
flutter run -d emulator-5554 -t lib/main_tenant.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
```

No safe staging launch command can be given yet: the staging project ID and app configurations do not exist in the checked-in environment selection.

## 3. Firebase Component Readiness

| Component | Configuration | Status | Blockers | Deployment risk |
|---|---|---|---|---|
| Authentication | Flutter uses Firebase email/password Auth; built-in password-reset action flow is present. `firebase.json` has no Auth config. | Implemented in client/backend; Console state not verified | Enable email/password; verify password-reset template, authorized domains, and Admin bootstrap procedure in the intended Dev project. No explicit email-verification gate was found. | Users cannot sign in/onboard if provider or domains are misconfigured. Firebase documents enabling the provider in project settings. [Email/password provider setup](https://firebase.google.com/docs/auth/web/password-auth) |
| Firestore | `firebase.json` points to `firestore.rules`. Protected room, tenant, reservation, guest-application, and financial writes use callables/rules. | Source configured; Rules not runtime-verified in this audit | Correct the role-field rule gap; resolve anonymous portal reads; resolve receipt counter write path; compile/test Rules against intended staging project. | Deploying this file as-is carries a privilege escalation and breaks unauthenticated portal reads and receipt allocation. |
| Firestore Rules | One referenced file: `firestore.rules`. | Present; not compiled/tested in this mission | No currently run Rules test or compile result. Ensure reviewed and backed up against current remote state before replacement. | Firebase deployment would replace the deployed database Rules with this file. |
| Firestore indexes | No `firestore.indexes.json`; `firebase.json` does not reference an indexes file. Inspected query patterns are mostly single-field equality/order queries; no required composite index was confirmed statically. | No custom index deployment configured | Validate query requirements in staging; add an index file only if actual query errors require composite indexes. | A data/query combination may fail at runtime if it needs an undeclared composite index. Firestore uses a CLI index file for custom index deployment. [Index definition reference](https://firebase.google.com/docs/reference/firestore/indexes) |
| Cloud Functions | `functions/index.js`, `functions/package.json`, and `functions/package-lock.json`. Node engine `22`; lock resolves `firebase-functions` 6.6.0 and `firebase-admin` 12.7.0. | Structurally deployable; remote prerequisites unknown | Confirm intended project, Blaze billing, APIs/IAM, Node runtime, and per-project configuration. Local Node was v24.15.0, not the declared Node 22 runtime. | Cloud Functions deployment requires Blaze. Configure budget alerts before enabling billable deployment. [Functions deployment prerequisites](https://firebase.google.com/docs/functions/get-started) |
| Firebase Storage | No Storage package usage, Rules file, or `storage` section in `firebase.json`. A Storage bucket value in Firebase app options is not evidence that app uploads use Firebase Storage. | Not used/configured for this app workflow | None for Firebase Storage deployment. | Do not deploy or open Storage Rules without an actual Storage requirement. |
| Hosting | `firebase.json` targets `build/web`, catch-all rewrite to `index.html`; no Hosting target alias. | Configured; build unverified | Flutter Web build previously stalled; staging site/target is not identified; portal base URL is hardcoded to configured project's domain. | Hosting deployment can publish stale/missing `build/web` output or publish to the wrong project's default site. |
| External image service | `lib/core/services/cloudinary_service.dart` uploads to Cloudinary with an unsigned preset; `lib/core/config.dart` holds client-side cloud/preset values. | Integrated in source; provider account/settings not verified | Confirm the intended test/staging Cloudinary account and lock down unsigned preset restrictions (upload limits/folder/content). | Client values are public; an unsigned upload preset can be abused if not constrained. No private Cloudinary API secret was found in the inspected service/config path. |

### Authentication and role model

No Firebase custom-claims implementation was found in the inspected authorization path. Admin authorization is based on `users/{uid}.role == 'admin'` in `firestore.rules` and corresponding callable checks. Tenant onboarding uses Firebase Auth accounts and a password-reset email action; there is no separate email provider integration. An initial Admin profile must be provisioned through a trusted process because clients cannot create `users` documents. The repository contains a local emulator Admin seeder, but no documented production/staging bootstrap operation.

Firebase password-reset emails use Firebase Auth's configured email action handler/templates; authorized domains and template settings are project-level configuration, not represented in the current deployment file. [Firebase Auth action links](https://firebase.google.com/docs/auth/admin/email-action-links), [Authorized domains and action settings](https://firebase.google.com/docs/auth/web/passing-state-in-email-actions)

## 4. Deployment File Inventory

| File | Purpose / finding |
|---|---|
| `firebase.json` | Deploys Functions from `functions`, Firestore Rules from `firestore.rules`, and Hosting content from `build/web`; configures Auth/Firestore/Functions emulators. Does not configure indexes, Storage, or Auth provider settings. |
| `.firebaserc` | **Absent.** No project aliases/default target are checked in. |
| `firestore.rules` | Single Rules file selected by `firebase.json`; current concerns are listed in Section 6. |
| `firestore.indexes.json` | **Absent.** No custom index deployment manifest. |
| `storage.rules` | **Absent.** Firebase Storage is not configured for deployment. |
| `functions/package.json` | Functions entrypoint, Node 22 engine, dependencies, and scripts. Its deploy script runs `firebase deploy --only functions` without an explicit project. |
| `functions/package-lock.json` | Locked Functions dependency graph. |
| `functions/index.js` | Exports 16 callable HTTPS functions: `resetTenantPassword`, `requestTenantOnboardingEmail`, `recordTenantOnboardingEmail`, `completeTenantOnboarding`, `transitionTenantLifecycle`, `refreshLateFees`, `generateBilling`, `verifyBillPayment`, `recordCashPayment`, `deleteBill`, `rejectBillPayment`, `recordManualPayment`, `manageRoom`, `manageTenant`, `submitGuestApplication`, and `convertGuestApplication`. No event-trigger or scheduled exports were found. |
| `functions/authorization.js`, `billing.js`, `room_bed_integrity.js`, `tenant_lifecycle.js`, `tenant_onboarding.js` | Shared authorization and business-rule helpers imported by Functions. |
| `lib/firebase_options.dart` | Generated Flutter options; all included Android/Web/Windows entries identify `dormease-1e968`. |
| `android/app/google-services.json` | Present; non-secret project metadata identifies the same project ID. File contents and credentials were not included in this report. |
| `lib/core/firebase_emulators.dart` | Opt-in emulator routing; a missing define selects the normal hosted Firebase configuration. |
| `lib/core/config.dart` | Hardcoded Hosting portal base URL and public Cloudinary client settings. |
| `functions/reset-password.js` | Separate local utility, not exported as a Cloud Function. It expects Application Default Credentials and hardcodes `dormease-1e968`; it can change a tenant password on that hosted project if deliberately run. Do not use it as a staging/bootstrap mechanism. |

Firebase CLI documentation describes aliases in `.firebaserc` and supports explicit `--project` overrides. Since this workspace has no `.firebaserc`, future deployment commands must use an explicitly approved project ID. [Firebase CLI project aliases](https://firebase.google.com/docs/cli)

## 5. Secrets and Configuration Requirements

| Configuration | Required by | Current status | Risk | Action needed |
|---|---|---|---|---|
| Firebase app options / Android config | Flutter Android, Web, Windows | Present; points to `dormease-1e968` | All regular app runs use the same hosted project unless emulator routing is enabled. | Create/identify a distinct staging project and register platform apps/options for that environment. Do not treat client Firebase API keys as private server credentials. |
| Firebase CLI target alias | Deployment commands | `.firebaserc` absent; `functions` deploy script has no explicit project | A target cannot be established from repository configuration; operator CLI state may differ. | Add reviewed staging/production aliases and make all deployment invocations pass an explicit approved staging project. |
| Firebase Auth provider, domains, templates | Sign-in and password setup | Not verifiable from local files/remote Console | Auth/onboarding may fail after deploy. | In the chosen staging Console, enable email/password, review authorized domains, and configure/reset-test the built-in password email template using a permitted test mailbox. |
| Functions billing/API/IAM | Cloud Functions | Not verifiable from workspace; Node 22 declared | Deployment can fail without billing/APIs/permissions; usage may incur charges. | Confirm Blaze plan, required APIs and least-privilege deploy/runtime service identities; establish budget alerts. |
| Runtime service identity | Functions Admin SDK | `initializeApp()` uses default Admin credentials; no custom secret reference in callables found | A broad or misconfigured service identity can overprivilege backend code. | Verify deployed runtime identity and IAM in staging before enabling workflows. |
| Cloudinary cloud name/upload preset | Announcement and payment-proof image upload | Client-side configuration exists; unsigned preset flow | Public unsigned uploads can consume/abuse the provider account. | Verify staging account/preset and apply provider-side limits. No private API secret should be placed in Flutter. |
| ADC credential for local reset utility | `functions/reset-password.js` | Required by script; no credential file content inspected or retrieved | Script hardcodes `dormease-1e968`; an operator could reset a hosted tenant password. | Do not use this script for staging. Remove it from operational runbooks or guard/project-scope it in a separate approved change. |
| Email provider secret | None found | No SMTP/SendGrid/Mailgun secret reference found | None for current built-in Firebase Auth email workflow; delivery still depends on Auth project configuration. | Do not add a third-party provider unless separately approved. |

## 6. Deployment Risks

### Confirmed source/configuration risks

1. **Admin role can be changed through direct Firestore update.** In `firestore.rules:46-50`, Admin updates to `users/{uid}` are permitted unless affected keys include a listed protected set. `role` is not in that set, so an Admin SDK-compatible client can promote an existing user profile to Admin (or change roles). Since callable authorization also checks this profile role, this is a critical privilege boundary flaw. Add `role` to the protected Admin client update fields and provide role changes only through a trusted, narrowly scoped process; add Rules tests before deploying.
2. **Public QR room/announcement pages conflict with current read rules.** `lib/portal/room_portal.dart` streams room documents and queries `announcements` for public/guest audience, while `firestore.rules:55-57` and `103-105` require sign-in for those reads. Anonymous visitors therefore cannot use those data-backed portal pages with these Rules. Prefer narrowly scoped public data through a callable or carefully limited public projection; do not broadly expose tenant data.
3. **Receipt number allocation is denied by the Rules file.** `lib/core/services/db.dart:221-233` runs a transaction that writes `counters/receipt` and the bill. `firestore.rules` has no `counters` match, so the counter write is denied by default and the atomic receipt allocation cannot complete under these Rules. The minimal safe correction is a server-authoritative receipt allocator callable; this audit does not change the frozen receipt flow.
4. **Environment cross-routing is possible.** Emulator use is opt-in (`lib/core/firebase_emulators.dart:8-18`); non-emulator Admin and Tenant both use `dormease-1e968`. The QR base URL in `lib/core/config.dart` is fixed to that project's Hosting host. A future staging build without coordinated app and portal configuration could hit or link into the other environment.
5. **No explicit deployment target.** `.firebaserc` is absent, and `functions/package.json:5` omits `--project`. A deploy command is not safely project-pinned by this repository.

### Other deployment/runtime risks

- `firebase.json` Rules deployment replaces the remote Rules file; current deployed Rules were not queried. Back up/review current staging Rules before deployment.
- Hosting is configured to publish `build/web`, but Web compilation previously stalled and is not verified.
- Emulator integration tests exist, but this mission did not run them. Earlier project context reports a previous emulator pass; readiness documentation also reports emulator startup/download blockage. Treat that historical evidence as conflicting and do not use it as current staging verification.
- `docs/system-audit/12_BUILD_AND_RUNTIME_BASELINE.md` says emulator config was absent, but current `firebase.json` contains Auth/Firestore/Functions emulator settings. That baseline is stale on this point.
- Node Functions declare Node 22, but this local shell has Node 24.15.0. Unit tests passed on Node 24; a Node 22-compatible runtime/CI check remains desirable before release.
- Firebase CLI version could not be queried: the local command failed while attempting to access its user configuration. No deployment or remote operation was run.
- Cloudinary unsigned uploads require provider-side restrictions; no image upload was performed.

## 7. Pre-Deployment Blockers

### P0 — Critical

1. Identify and document a dedicated Development/Staging Firebase project separate from Production. The repository currently cannot distinguish them.
2. Correct the `users.role` Firestore Rules authorization gap and add emulator Rules coverage for role escalation attempts.
3. Do not deploy the current Rules file before resolving the confirmed receipt allocator denial and intended anonymous portal access (or explicitly accepting those workflows as unavailable in staging). Protect public room/announcement data narrowly.
4. Establish a reviewed project alias and require explicit `--project <approved-staging-id>` on deployment commands. Leave Production undeployed and out of scope.

### P1 — High

1. Verify staging Auth email/password provider, authorized domains, password reset template, and trusted initial Admin profile provisioning.
2. Verify Functions billing plan (Blaze), APIs, deploy/runtime IAM, and budget alerts.
3. Generate staging-specific Flutter Android/Web options and Android Google Services config; make the environment selection explicit and align QR portal URLs to staging.
4. Compile/test Rules and run the emulator suite against the current source before staging deployment. Current project evidence does not establish current callable/Rules runtime behavior.

### P2 — Medium

1. Establish index deployment policy. No composite index requirement was confirmed by static query inspection, but there is no checked-in index manifest or runtime proof.
2. Verify Cloudinary staging configuration and preset restrictions before image features are used.
3. Verify Admin Web build before deploying Hosting; consider deploying Rules/Functions separately from Hosting.

### P3 — Low

1. Make Functions region/runtime settings explicit if the project needs a fixed region; source currently does not set a region, so the Firebase default is used.
2. Update stale baseline documentation after emulator/deployment configuration is validated.

## 8. Recommended Deployment Plan (Not Executed)

**Target:** a distinct, owner-approved Development/Staging project ID. That ID is currently unknown, so the placeholder below must not be run until replaced and independently confirmed.

1. Confirm/create the Dev/Staging project and record its exact ID; verify it is separate from Production. Confirm billing, APIs, Auth provider, domains, email templates, region, runtime identity, and budget alerts.
2. Preserve/backup the currently deployed staging Rules and any existing indexes/data schema. Review differences before replacing Rules; do not assume the checked-in file matches remote state.
3. Correct the P0 Rules/function issues and add Rules/callable regression tests in an implementation task. Run unit, Rules emulator, callable emulator, and end-to-end tests on synthetic data.
4. Add a `.firebaserc` with explicit `staging` and `production` aliases only after project owners verify the IDs. Keep every deployment command explicitly scoped to staging.
5. Add environment-specific Flutter options and Android config. Ensure staging QR links use staging Hosting. Build Admin Web successfully before Hosting deployment; no web build success is currently established.
6. Deploy Rules and Functions first to staging only; smoke-test authentication, role boundaries, portal, room/tenant flows, lifecycle, billing, and onboarding. Deploy Hosting separately only after a successful build and domain check.
7. Back up schema/data before any migration. No data migration is currently specified; if one becomes necessary, create a separate reviewed plan with a dry run and recovery procedure.
8. Roll back by restoring the saved staging Rules and prior known-good Functions/Hosting release. Do not roll back to a Rules version with weaker authorization without isolating the staging environment.

**Future deployment commands — these modify remote Firebase resources and were not executed. Replace the placeholder with the confirmed Staging ID; never substitute an unverified ID. Run from the project root after all blockers are fixed:**

```powershell
firebase deploy --only firestore:rules,functions --project <APPROVED_STAGING_PROJECT_ID>
```

**Hosting deployment command — only after `flutter build web` succeeds and `build/web` is confirmed to be the staging build:**

```powershell
firebase deploy --only hosting --project <APPROVED_STAGING_PROJECT_ID>
```

These commands would deploy the configured Firestore Rules, Functions, and (separately) Hosting. There is no `firestore.indexes.json`, Storage Rules file, or Firebase Auth deployment configuration in the current project, so indexes, Storage, and Auth Console settings are not included in the commands. Official CLI docs describe explicit project selection and project aliases. [Firebase CLI](https://firebase.google.com/docs/cli)

## 9. Live Verification Plan for a Future Staging Mission

Use test accounts, synthetic records, and an approved staging project only.

1. Confirm Admin sign-in and reject a Tenant account on the Admin route. Verify a Tenant cannot change the role field or invoke Admin callables.
2. Confirm Tenant sign-in, correct profile UID/role, onboarding completion, and that a Moved-Out tenant remains blocked.
3. Test room creation/edit/status, capacity rejection, assignment conflicts, reservation ownership, and deletion protections.
4. Submit a Guest Application anonymously; verify it does not reserve a bed until an authorized move-in confirmation; verify provisioning and duplicate retry behavior.
5. Test Pending activation, Temporary Away, Return, Official Move-Out, and preserved history.
6. Generate a bill, verify completed-week fee boundaries and repeat refresh; verify paid settlement/outstanding balance and the existing receipt workflow after its Rules fix.
7. Submit and process maintenance requests; verify tenant reads remain scoped to the tenant.
8. Post audience-scoped announcements; verify Admin and intended Tenant reads. Test QR/public reads against narrowly designed rules/callables.
9. Retry onboarding using an approved test mailbox; verify action link, authorized domain, password setup, correct Tenant app routing, and retry safety.
10. Verify Cloudinary upload only with a dedicated test account/preset; do not send any files to an unknown production account.
11. Capture logs and test evidence, verify no cross-environment document/account access, then perform a separate reviewed Production readiness gate. Do not promote Staging automatically to Production.

## 10. Final Verdict

- **Deployment readiness:** Not ready for Development/Staging deployment as currently configured.
- **Exact remaining blockers:** No identified staging ID or alias; default apps point to an environment-classification-unknown `dormease-1e968`; Admin can modify role; public portal reads conflict with Rules; receipt counter writes are denied; Auth/Functions prerequisites and Rules runtime remain unverified.
- **Safest next mission:** A scoped Firebase Staging Isolation and Rules Blocker Fix: owner identifies the staging project, then implement/test role immutability, narrowly authorized public portal access, server-authoritative receipt allocation, staging-specific app options, and explicit project pinning. Do not deploy until that review passes.
- **Code/config changes required before deployment:** Yes. The role Rules correction, receipt allocation path, portal access design, staging configuration selection, and explicit deploy targeting need reviewed changes. No changes were made during this audit except creating this report.

## Verification Evidence and Limits

- `node --check functions/index.js`: passed.
- Node helper/unit suite: **23/23 passed** (`node --test` over `authorization.test.js`, `billing.test.js`, `room_bed_integrity.test.js`, `tenant_lifecycle.test.js`, and `tenant_onboarding.test.js`). These tests are not live Firebase or emulator tests.
- Firebase Emulator integration test: not executed in this mission; no claim of a current emulator pass.
- Firestore Rules compilation/test: not executed; Firebase CLI version query was blocked by a local CLI configuration permission error.
- Flutter analysis/build: not executed in this mission. Prior project evidence reports analysis passed, Web build stalled, Android build not recently verified.
- Firebase deployment, remote project inspection, live Auth/Firestore, and production operations: **not performed**.

## Sources Inspected

- `firebase.json`, `.firebaserc` presence, `firestore.rules`, and index/Storage configuration presence.
- `lib/firebase_options.dart`, `lib/core/firebase_emulators.dart`, `lib/main_admin.dart`, `lib/main_tenant.dart`, `lib/main.dart`, `lib/core/config.dart`.
- `functions/index.js`, `functions/package.json`, `functions/package-lock.json`, `functions/authorization.js`, `functions/billing.js`, `functions/room_bed_integrity.js`, `functions/tenant_lifecycle.js`, `functions/tenant_onboarding.js`, `functions/reset-password.js`.
- `lib/core/services/db.dart`, `lib/core/auth_gate.dart`, `lib/portal/room_portal.dart`, `lib/core/services/cloudinary_service.dart`.
- `docs/system-audit/FIREBASE_EMULATOR_TESTING.md`, `docs/system-audit/12_BUILD_AND_RUNTIME_BASELINE.md`, and `docs/system-audit/DEMODEMO_READINESS_CHECKLIST.md`.
