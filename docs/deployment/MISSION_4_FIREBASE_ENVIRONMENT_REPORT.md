# Mission 4 — Firebase Environment Identification & Isolation

## 1. Executive Verdict

**Verdict: Further investigation is required before any deployment preparation.** The Flutter apps are configured for `dormease-1e968`, but local evidence does not identify it as Development, Staging, or Production. There is no repository `.firebaserc` alias or separate environment-specific Flutter configuration. Do not use the configured hosted project for testing or deployment until its owner-confirmed designation is known.

## 2. Firebase Project Inventory

Two IDs appear in local configuration:

- `dormease-1e968` — configured hosted project ID in Flutter options, Flutter-generated sections of `firebase.json`, Android Google Services configuration, and a password-reset utility. Its environment classification is unknown.
- `demo-dormease` — local emulator/test project ID in Functions emulator scripts and the integration test. This is a demo ID used for local emulation, not evidence of a hosted Firebase project.

No other Firebase project IDs were found in the inspected app configuration and source.

## 3. Environment Mapping

| Environment | Project ID | Status | Evidence |
|---|---|---|---|
| Development | UNKNOWN | Not configured or verified | No separate Development options or alias; `dormease-1e968` classification is unknown |
| Staging | UNKNOWN | Not configured or verified | No Staging options or alias |
| Production | UNKNOWN | Not configured or verified | No local source identifies a Production project |
| App's configured hosted target | `dormease-1e968` | Present; safety unknown | `lib/firebase_options.dart`, `firebase.json`, `android/app/google-services.json` |
| Emulator/test identity | `demo-dormease` | Local test target | `functions/package.json`, `functions/emulator.integration.test.js`, `functions/create-emulator-admin.js` |

## 4. Current Configuration

- **Flutter app target:** `lib/firebase_options.dart` supplies `dormease-1e968` for Web, Android, and Windows. `main_admin.dart`, `main_tenant.dart`, and `main.dart` all initialize Firebase with `DefaultFirebaseOptions.currentPlatform`. Admin and Tenant therefore use the same project on shared platforms.
- **Android configuration:** `android/app/google-services.json` exists and identifies `dormease-1e968`. It is ignored by Git, so its presence/content is local and is not established by the tracked source alone. Only its project ID was inspected; credential-like values were not reported.
- **Firebase CLI target:** `.firebaserc` is absent. There is no repository-defined alias or default Firebase CLI project. The app's Flutter project ID should not be treated as a verified CLI deployment target.
- **Firebase deployment resources:** `firebase.json` configures Functions (`functions/`), Firestore Rules (`firestore.rules`), and Hosting (`build/web`). It has no Storage Rules or Firestore indexes entry. Hosting has no explicit site target. Authentication provider settings are not configured in this file.
- **Functions:** `functions/package.json` declares Node 22. The `deploy` script runs `firebase deploy --only functions` without `--project`; it is not safely pinned to a reviewed environment.
- **Other remote-operation script:** `functions/reset-password.js` hardcodes `dormease-1e968` and uses Application Default Credentials to update a tenant Auth password and profile. It was inspected but not executed. It can mutate the unknown hosted environment when run with credentials.
- **Emulator selection:** `lib/core/firebase_emulators.dart` connects Auth, Firestore, and Functions to local hosts only when `USE_FIREBASE_EMULATORS=true` is provided as a Dart define. Without that define, the app uses its configured hosted Firebase services. Admin and Tenant use the same opt-in helper.
- **Emulator identity mismatch risk:** Functions emulator commands and tests specify `demo-dormease`, while Flutter's Firebase options retain `dormease-1e968`. Emulator routing changes service endpoints but does not change `FirebaseOptions.projectId`; align those IDs before relying on Flutter-to-emulator integration.
- **Portal URL:** `lib/core/config.dart` hardcodes `https://dormease-1e968.web.app`, so the QR/public portal URL is not environment-switched.

## 5. Environment Isolation Risks

1. **App default can reach an unknown hosted environment.** Emulator use is opt-in. A missing or misspelled `USE_FIREBASE_EMULATORS` define leaves the app using `dormease-1e968`.
2. **No Development/Production separation is represented locally.** Admin and Tenant both share one set of generated Firebase options.
3. **CLI deploy target is unpinned.** `functions/package.json` invokes Firebase deploy without an explicit project, and there is no `.firebaserc`. The repository cannot prove which project a future CLI invocation would select; external CLI state could affect selection.
4. **Password-reset utility targets the unknown project directly.** It is a remote mutation script and is not environment-guarded.
5. **Emulator project mismatch is possible.** Emulator commands use `demo-dormease`; Flutter retains `dormease-1e968` as project ID even when endpoints are redirected locally.
6. **Hosting and QR links are not environment-isolated.** Hosting has no explicit site target and the QR portal URL points to the configured hosted domain.
7. **Android config is local-only/ignored.** The Android Firebase configuration file is not tracked, so another checkout/build environment may lack it or have a different project configuration.

## 6. Recommended Development/Staging Strategy

**Recommendation: C — Further investigation is required.** Ask the project owner to identify `dormease-1e968` and confirm whether it is Production, Development, or another environment. If it is not a separately isolated Development/Staging project, use a distinct owner-approved Development/Staging project before testing. Do not infer the designation from the project name or configuration.

Keep Production separate from development data and credentials. Use an explicit environment selection for both Flutter entrypoints and explicit project targeting for any future deployment. Keep the emulator project ID consistent across emulator startup and Flutter initialization.

## 7. Proposed Local Changes (Not Implemented)

| Proposed file(s) | Current behavior | Proposed behavior | Safety benefit | Migration risk |
|---|---|---|---|---|
| `.firebaserc` | No alias/default in repository | Add a named Development alias only after owner confirms its project ID; do not add Production as the default | Makes CLI target visible and reviewable | Wrong owner-provided ID could target an unintended project |
| `functions/package.json` | Deploy script lacks `--project` | Require explicit approved project selection in deployment command/script | Prevents implicit CLI project selection | Existing operator commands need updating |
| `lib/firebase_options.dart` plus environment-specific generated options/config | One hosted project used by Admin and Tenant | Select explicit Development/Staging options per launch/build configuration; avoid implicit hosted fallback for demo/testing | Makes app environment intentional | Android/Web app registrations and local config files must be generated for the confirmed project |
| `lib/core/firebase_emulators.dart` and emulator launch scripts | Emulator endpoints opt-in; project identity is not changed | Require an explicit emulator mode and use matching `demo-dormease` project ID for SDK and emulators | Prevents emulator/test identity mismatch and makes local routing clear | Existing run commands need to add defines |
| `lib/core/config.dart` | QR portal URL fixed to `dormease-1e968.web.app` | Select portal URL for the active environment | Prevents Development QR links from opening another environment | Existing printed/shared QR codes may remain tied to the old domain |
| `functions/reset-password.js` | Hardcoded hosted project ID and remote Auth/Firestore mutations | Require an explicit environment/project argument and strong confirmation, or replace with a safer Admin-only operational workflow | Reduces accidental account mutation against an unknown project | Operational procedure changes; do not alter until owner confirms intended use |

No proposed changes were implemented in this mission.

## 8. Required User Decisions

1. What is the exact owner-confirmed environment designation for `dormease-1e968`?
2. What is the exact Firebase project ID approved for Development/Staging, and is it distinct from Production?
3. If no isolated Development/Staging project exists, does the owner authorize creating one in a separate mission?
4. Which Hosting domain should Development QR codes use?
5. Should the password-reset utility remain available, and under what explicitly selected environment and operational safeguards?

Until these are answered, do not finalize environment files or run Firebase CLI operations.

## 9. Verification Evidence

- Confirmed working directory: `C:\Dev\DORM_EASE\DormEase-App`; `pubspec.yaml` exists.
- Inspected only relevant in-workspace Firebase configuration, initialization, Functions scripts, and deployment documentation.
- `firebase.json` parsed locally. Its configured resources are Functions, Firestore Rules, Hosting, and Auth/Firestore/Functions emulator endpoints.
- Project IDs were extracted from configuration without printing API keys, app secrets, credentials, or service-account contents.
- Node unit tests: **23/23 passed** (`authorization`, `billing`, `room_bed_integrity`, `tenant_lifecycle`, `tenant_onboarding`).
- `node --check functions/index.js`: **passed**.
- `node --check functions/reset-password.js`: **passed**.
- No Firebase CLI command, deployment, remote query, emulator startup/download, Flutter build, or live operation was run.

## 10. Explicit Remote-Operation Confirmation

No Firebase deployment, Firebase Console access, project creation, hosted Auth/Firestore/Storage operation, live data access, account mutation, or remote environment change occurred. Only this report was created; existing source/configuration changes were preserved.
