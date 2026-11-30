# DormEase Live Admin RC — 2026-11-24

## Candidate state

This is a source release candidate assembled from the current DormEase-App workspace. It is **not a built Web artifact** and has **not been deployed**.

Distributable source package: `release-candidate/live-admin-rc-2026-11-24.zip`.

| Component | State | Evidence / remaining gate |
|---|---|---|
| Cloud Functions | Prepared; local unit suite passes | Node 22 package manifest and lockfile included. Deployment includes `scheduledTenantBillingCycles`; review that scheduler before any Functions deployment. |
| Firestore Rules | Prepared; runtime validation not run | Current `firestore.rules` included. Run the isolated Rules/Functions integration command below before deployment. |
| Admin Web source | Prepared; RC build blocked | Live project confirmation define is in the build script. No `admin-live-rc/index.html` exists yet. |
| Hosting | Prepared; not deployable until build exists | Dedicated config serves only `admin-web/build/admin-live-rc`; deployment script checks for `index.html` and asks for typed confirmation. |

Deployment requires separate explicit approval. None of the scripts has been executed.

## Contents

- `admin-web/`: Flutter sources, web shell, dependency manifest and lockfile needed to build the existing Admin entry point.
- `functions/`: runtime Functions modules, locked dependencies and local unit tests. Firebase deployment ignores `*.test.js` and emulator helper scripts.
- `firestore.rules`: release Rules source.
- `firebase.json`: Functions and Rules only; no emulator or Hosting deployment configuration.
- `firebase.admin-live-rc.json`: Hosting only, pointed at the Admin RC output.
- `.firebaserc`: named `live` alias; deployment scripts also pass the full project ID explicitly.
- `scripts/`: separate build and component-scoped deployment commands. Deployment commands require typed confirmation; the Functions prompt calls out scheduled billing.
- `validation/`: separate local emulator configuration with non-default ports; it is not referenced by release/deployment configs.

The distributable ZIP is assembled from an explicit allowlist and excludes emulator exports, QA runtime files, caches, production records, service-account keys, passwords, and private credentials. `admin-web/lib/firebase_options.dart` is the Firebase client application configuration required by the Flutter web app; it is not an Admin SDK credential. Emulator routing remains in shared source behind compile-time mode selection, and Release builds reject emulator mode.

## Build and local validation

From this directory:

```cmd
scripts\build-admin-live-rc.cmd
```

The build uses `lib/main_admin.dart`, Release mode, and `CONFIRM_LIVE_FIREBASE_PROJECT_ID=dormease-1e968`. It does not contact Firebase by itself. A successful build must create `admin-web\build\admin-live-rc\index.html` and the Flutter web runtime files.

Functions unit tests:

```cmd
npm.cmd --prefix functions run test:unit
```

Rules/Functions integration tests use a fresh, isolated demo project and non-default ports. Confirm those ports are free before running; never import the QA export:

```cmd
cd validation
firebase emulators:exec --config firebase.validation.json --project demo-dormease-rc-validation --only auth,firestore,functions "node --test ..\..\..\functions\emulator.integration.test.js"
```

Run that command from this candidate's `validation/` directory in the authorized DormEase-App workspace. The integration test source remains in the workspace Functions directory and is intentionally not copied into the release ZIP. It creates synthetic records only in the disposable local emulator and cleans up records it creates. It was not run while assembling this candidate.

## Component-scoped deployment — approval required

Run only in a separately approved deployment mission, after reviewing the current Live baseline, tests, rollback and scheduled billing consequences:

- `scripts\deploy-functions.cmd` — Functions only; includes `scheduledTenantBillingCycles`.
- `scripts\deploy-rules.cmd` — Firestore Rules only.
- `scripts\deploy-admin-hosting.cmd` — Hosting only; refuses to run without the RC `index.html`.

All deployment scripts pass `--project dormease-1e968`; no script deploys multiple Firebase component types. No production resource has been contacted or changed.

## Validation results at assembly

- Functions unit suite: **PASS — 45/45** on the source workspace.
- `node --check functions/index.js`: **PASS** on the source workspace.
- Release input/config contract check: **PASS** on the source workspace.
- `git diff --check`: **PASS**, with only existing CRLF normalization warnings in generated platform files.
- Candidate Functions unit suite: **PASS — 45/45** from the candidate copy.
- Candidate Node syntax checks: **PASS** for `functions/index.js` and `functions/emulator.integration.test.js`.
- Candidate Firebase config, lockfile, Live target and required source-file consistency: **PASS**.
- Candidate exclusion scan and distributable ZIP contents: recorded in `validation/VALIDATION_RESULTS.md`.
- Flutter/Dart tests, analysis, RC build: **BLOCKED / NOT RUN** because five existing Dart processes were previously confirmed active and ownership inspection was denied. No competing Dart/Flutter command was started.
- Rules/Functions emulator integration: **NOT RUN**; no emulator was started.
- Live Firebase access/deployment: **NOT RUN**.
