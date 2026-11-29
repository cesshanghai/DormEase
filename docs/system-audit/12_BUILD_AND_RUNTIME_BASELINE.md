# Build, Static Analysis, and Test Baseline

**Run date:** 2026-11-18 (workspace environment date)  
**Workspace:** `C:\Dev\DORM_EASE\DormEase-App`  
**Scope:** This project only. No application source, dependency declaration, or lockfile was intentionally edited. No Firebase deployment or live data operation was performed.

## Results at a glance

| Check | Status | Evidence |
|---|---|---|
| Workspace | **Passed** | Current directory confirmed as `DormEase-App`; `pubspec.yaml`, `android/`, and `web/` exist. |
| Flutter/Dart version | **Blocked by environment** | `flutter --version` and `dart --version` produced no output after waiting; sessions were stopped. Flutter SDK path is configured and its directory label says `3.41.2-stable`, but that does not verify the executable version. |
| Device discovery | **Blocked by environment** | `flutter devices` produced no output within the wait window. No connected device list was obtained. |
| Android SDK configuration | **Configured, availability unverified** | `android/local.properties` contains an `sdk.dir`; `ANDROID_HOME`/`ANDROID_SDK_ROOT` is unset. SDK install and platform packages were not independently verified. |
| Java | **Passed** | `java -version`: Eclipse Temurin OpenJDK 21.0.10 LTS. |
| Dependency resolution | **Blocked by environment** | `flutter pub get --enforce-lockfile` was attempted; it produced no output after 30 seconds and was stopped. No successful resolution result. |
| Static analysis | **Blocked by environment** | `flutter analyze` was attempted; no output after 30 seconds; stopped. No diagnostics were returned. |
| Automated tests | **Blocked by environment** | `flutter test` was attempted; no output after 30 seconds; stopped. No test result was returned. |
| Android debug APK | **Blocked by environment** | `flutter build apk --debug` was attempted; no output after 30 seconds; stopped. Not a build failure diagnostic and not a successful build. |
| Flutter Web | **Blocked by environment** | `flutter build web` was attempted; no output after 30 seconds; stopped. Web target is present/configured, but the build is unverified. |
| Emulator readiness | **Not configured in repository / unverified locally** | `firebase.json` configures Functions, Firestore rules, and Hosting but has no `emulators` section. Flutter device discovery did not complete. |

## 1. Environment and project configuration

- Project root confirmed: `C:\Dev\DORM_EASE\DormEase-App`.
- Flutter project file: `pubspec.yaml`; project metadata identifies this as a Flutter app on the `stable` channel. `.metadata` records a Flutter revision but not a human-readable release version.
- Flutter SDK command resolves to `C:\FLUTTER\flutter_windows_3.41.2-stable\flutter\bin\flutter.bat`. The executable version could not be obtained because the version command stalled without output. **3.41.2 is the SDK directory label, not a verified command result.**
- Dart command resolves from the same SDK, but `dart --version` also stalled; exact Dart version is unavailable.
- `java -version` returned Temurin OpenJDK 21.0.10 LTS.
- Android SDK path is recorded in `android/local.properties`; SDK environment variables are not set in this shell. Actual SDK installation/platform availability remains unverified.
- Android config observed in project files: Gradle wrapper 8.11.1; AGP 8.9.1; Kotlin Gradle Plugin 2.4.21; Google Services 4.4.4; Java/Kotlin target 17; namespace/application ID `com.example.dormease`; min SDK 24; compile and target SDK values delegated to Flutter defaults.
- Android manifest requests Internet and Camera permissions.
- Web platform is present (`web/index.html`, `web/manifest.json`, favicon), and `firebase.json` Hosting uses `build/web`; `flutter build web` is an intended target.

## 2. Dependency resolution

Attempted the lock-preserving validation command:

```text
flutter pub get --enforce-lockfile
```

It remained silent for 30 seconds and was stopped. Therefore dependencies are **not confirmed resolved in this run**. The lockfile-enforcement flag was used to avoid intentionally changing lockfile resolution; no successful `pub get` output was observed. No package upgrade command was run.

## 3. Static analysis

Attempted:

```text
flutter analyze
```

The process produced no output for 30 seconds and was stopped. No analyzer diagnostics were received. This is **blocked/unverified**, not a clean analysis. There are no file-grouped errors, warnings, or informational findings to report because analysis did not return results.

## 4. Existing automated tests

The repository has one test file, `test/widget_test.dart`. Static inspection shows one test for `money(1250)` formatting as Philippine pesos. This is a narrow utility-formatting check; it does not cover authentication, Firestore rules, billing, receipt generation, maintenance, images, navigation, or platform integration.

Attempted:

```text
flutter test
```

It produced no output for 30 seconds and was stopped. **No tests are reported as passed or failed** because the test runner did not return. No test files were created or modified.

## 5. Android build

Attempted:

```text
flutter build apk --debug
```

It produced no output for 30 seconds and was stopped. Result: **blocked by the Flutter command stall; Android build capability is unverified**. The project has Android Gradle configuration and a local SDK path, but actual SDK/platform availability and compilation were not confirmed. No APK success is claimed.

## 6. Flutter Web build

The project includes the Flutter web platform and Firebase Hosting configuration, so a web build is supported by the checked-in project structure.

Attempted:

```text
flutter build web
```

It produced no output for 30 seconds and was stopped. Result: **blocked by the Flutter command stall; web compilation is unverified**. No deployment was attempted.

## 7. Existing blockers and limitations

1. Flutter and Dart CLI commands stall silently, preventing version, device, dependency, analysis, test, and build results.
2. Android SDK location is configured only through `android/local.properties`; shell SDK environment variables are absent. This is not by itself proof the SDK is missing, but SDK availability could not be verified.
3. No emulator/device list was obtained, so `emulator-5554` availability is unknown.
4. There is no checked-in Firebase Emulator Suite configuration in `firebase.json`; a safe local Firebase environment is not established by this repository configuration.
5. Firebase project registration metadata and client configuration exist, but the baseline did not connect to Firebase or verify that any configured project is non-production. Live-data tests must not be run until a dedicated emulator/staging project is identified.

## 8. Runtime testing readiness

### Firebase

`firebase.json` points to checked-in Firestore rules and Functions source and configures Hosting, but contains no emulator ports or emulator services block. No emulator-based test setup was observed. Before runtime testing, configure/use Firebase Emulator Suite for Auth, Firestore, and Functions, load the checked-in rules, and use test-only data. Confirm that no test command can target production.

### Android resident app

Required before manual testing: a responsive Flutter CLI, installed Android SDK/platform/build tools matching the Flutter project, a booted emulator or attached device visible to `flutter devices`, and successful debug APK build. Then exercise login, password-change gate, home/bills, proof upload with test Cloudinary configuration, QR/report flow, notifications, and sign-out using test accounts.

### Admin experience

The in-scope admin experience is Flutter code under `lib/admin/`, with web/Windows selected by `lib/main.dart` and explicit `lib/main_admin.dart`. For browser testing, first obtain a successful web build (or run a local Flutter web server) and use only emulator/staging Firebase credentials. Test role denial, CRUD workflows, payment verification, receipts, maintenance assignment, announcements, and public room routes as both signed-in and signed-out users.

## 9. Recommended next action

First restore a responsive Flutter CLI/toolchain session and confirm `flutter --version`, `dart --version`, and `flutter doctor -v`. Then check the configured Android SDK and connected emulator/device, and re-run the lock-preserving dependency check, analyzer, tests, Android debug build, and web build. If commands still hang, capture process/SDK diagnostics before interpreting the project as failing. After CLI validation, establish an emulator-only Firebase setup and run the security-sensitive workflows there.

## Status terminology

- **Passed:** a command returned a successful result or the stated project fact was directly verified.
- **Failed:** a command returned an explicit failure diagnostic.
- **Not executed:** intentionally not run.
- **Blocked by environment:** attempted, but no result could be obtained due to the stalled tool invocation or missing verified runtime prerequisite.

In this baseline, the main validation commands are **blocked by environment**, not failed. A successful Android or web build, clean analyzer run, dependency resolution, and passing test suite have **not** been established.
