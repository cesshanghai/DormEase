# Architecture

## High-level structure

```mermaid
flowchart LR
  Resident[Resident Flutter experience\nlib/tenant] --> Gate[AuthGate]
  Admin[Administrator Flutter experience\nlib/admin] --> Gate
  Gate --> Auth[Firebase Authentication]
  Gate --> Profile[(Firestore users/{uid})]
  Resident --> Data[Db service]
  Admin --> Data
  Data --> Firestore[(Cloud Firestore)]
  Data --> Functions[Callable Cloud Functions]
  Resident --> Cloudinary[Cloudinary unsigned image upload]
  Admin --> Cloudinary
  Resident --> PSGC[PSGC public REST API]
  Admin --> PDF[PDF / printing packages]
```

## Runtime and entry points

- `lib/main.dart` initializes Firebase and selects `AdminApp` for web/Windows, `TenantApp` on other platforms.
- `lib/main_admin.dart` is an explicit admin/public room-portal entry point.
- `lib/main_tenant.dart` is an explicit tenant entry point and wraps the experience in a splash gate and tenant auth gate.
- `lib/core/auth_gate.dart` listens to Firebase Auth state, loads `users/{uid}`, checks role by portal, and forces password change when `mustChangePassword` is set.

The admin is implemented using Flutter widgets under `lib/admin/`; no independent admin frontend folder exists at the project root.

## Code layers

- `lib/core/models.dart`: Firestore document models and bill/room helper logic.
- `lib/core/services/db.dart`: direct Firestore streams and mutations plus callable Functions.
- `lib/core/services/auth_service.dart`: username-to-email convention and Firebase Authentication operations.
- `lib/core/services/cloudinary_service.dart`: direct multipart image upload.
- `lib/core/services/psgc_service.dart`: geographic address API.
- `lib/core/auth_gate.dart`: client-side route gating; server-side collection authorization is in `firestore.rules`.
- `lib/tenant/`: resident screens and local FAQ/classifier behavior.
- `lib/admin/`: administrator screen shell and workflows.
- `functions/index.js`: callable reset-password endpoint; `functions/reset-password.js` is a local operational script and is not a deployed callable export.

## State and data flow

Screens subscribe to Firestore streams through `Db`, render snapshots, and call `Db` mutations. Authentication is Firebase email/password with usernames mapped to the app's email-like login convention. Firestore documents link tenant/auth records through UID and tenant records through `userId`. Images are uploaded to Cloudinary first, then the resulting URL is written into Firestore.

## Architectural concerns

`Db` is a static service with both data access and workflow orchestration. Some multi-document operations use batches; tenant creation creates an Auth account before committing Firestore profiles, so a failed batch can leave an orphaned Auth account. Tenant deletion has the inverse consistency risk documented in the executive summary. Admin notification state is held in memory in `AdminShell`, not persisted.
