# Technology Stack and Dependencies

## Observed stack

- Flutter/Dart client; Material UI and responsive Flutter widgets.
- Firebase Core, Authentication, Cloud Firestore, and Cloud Functions.
- Cloudinary REST upload for images; PSGC public REST API for address lookups.
- `image_picker`, `mobile_scanner`, `qr_flutter`, `http`, `intl`, `pdf`, `printing`, and `web` support user-facing features.
- Android Gradle configuration observed in the project: Gradle wrapper 8.11.1, AGP 8.9.1, Kotlin Gradle Plugin 2.4.21, Google Services 4.4.4, Java/Kotlin target 17. These are source configuration observations, not a build validation.
- Firebase Functions use Node.js 22 in package configuration, Firebase Admin SDK, and Firebase Functions SDK.

## Dependency caveats

`pubspec.yaml` contains an `image` dependency override at 4.10.2. The lockfile resolves `archive` 4.0.9 and `pdf` 3.12.0; no dependency edits were made. `mobile_scanner` resolves 7.5.0, and the report screen callback uses its two-argument error builder API.

Package manifests state allowed version ranges; they do not prove deployed service compatibility. No broad package upgrade was performed.

## External services

| Service | Use visible in source | Operational verification |
|---|---|---|
| Firebase Auth | Sign-in, password reset/update, account creation | Not verified against live project |
| Cloud Firestore | User, room, tenant, staff, bill, announcement, maintenance data | Not verified against remote database |
| Cloud Functions | Tenant password reset callable | Deployment/version not verified |
| Cloudinary | Unsigned image upload, persisted secure URL | Credentials/preset/account not verified |
| PSGC API | Province/city/barangay lookup | Availability not verified |

`README.md` references Laravel/MySQL, but active Flutter service code and Firebase configuration point to Firebase. No checked-in SQL schema or Laravel application implementation was found in the in-scope project file map; the PHP migration examples are examples only.
