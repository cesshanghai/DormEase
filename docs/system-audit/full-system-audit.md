# DormEase App — System Audit Executive Summary

**Scope:** `DormEase-App` only. Inspection is static and evidence-based; no files outside this project were examined. This report does not assess the separately located web project.

## Project identity

The workspace is a Flutter/Dart application with Firebase services and two in-repository experience modules: resident/tenant mobile UI (`lib/tenant/`) and an administrator UI (`lib/admin/`). The project root has no `admin/` directory, and the admin interface is Flutter code, not a separately verifiable admin web application. `lib/main.dart` selects the admin app for web and Windows and tenant app otherwise; `lib/main_admin.dart` and `lib/main_tenant.dart` also provide separate entry points.

## Five highest-value findings

1. **Tenant account deletion is incomplete:** the client calls `deleteTenantAccount`, but the only exported callable in `functions/index.js` is `resetTenantPassword`. The client catches callable failure and continues deleting Firestore records, so an Auth account can remain orphaned. Evidence: `lib/core/services/db.dart` around 530–564; `functions/index.js`.
2. **Receipt number allocation appears denied by current rules:** receipt display invokes a transaction against `counters/receipt`, but `firestore.rules` has no `/counters/{...}` match. Firestore's default deny means the transaction cannot allocate a number unless deployed rules differ from this file. Evidence: `lib/core/services/db.dart` around 226–243; `firestore.rules`.
3. **Public room and guest announcement routes conflict with authorization:** room/announcement reads require authentication, while the Flutter room portal is described as public/QR-addressable. Anonymous visitors will not satisfy those rules. Evidence: `lib/main_admin.dart`; `lib/portal/room_portal.dart`; `firestore.rules` around 28–70.
4. **Late fees are not automatically calculated:** monthly billing creates bills with `lateFee: 0`; admin manual payment exposes an editable fee field. There is no evidence of a periodic PHP 50/week calculation or partial-balance ledger. Evidence: `lib/core/services/db.dart` around 84–137 and `lib/admin/payments_page.dart` around 872 onward.
5. **Several expected workflows are absent in the inspected app:** no guest application/approval flow or announcement image upload was found. Tenant provisioning directly creates an active tenant account. Evidence: `lib/core/services/db.dart` around 435–487; `lib/admin/announcements_page.dart`; app file inventory.

## What the app does

The tenant app provides authentication, home and rent status, bill history, GCash proof upload, maintenance reporting with optional photo/category suggestion and room QR validation, announcements, local rule Q&A, password/profile actions, and notifications. The admin UI provides dashboard, rooms, tenants, staff records, payments, maintenance, announcements, and settings/signature workflows. Firebase Authentication, Cloud Firestore, callable Cloud Functions, and Cloudinary image uploads form the principal integrations. PSGC is called for geographic address data.

## Confidence and limitations

Architecture and behavior are inferred from checked-in Dart, Kotlin/Gradle, Firebase rules/configuration, and Functions source. No Firebase project, remote rules deployment, Cloudinary account, live database, or external service was queried. No build, emulator run, analyzer, or automated tests were executed for this audit. The checked-in `README.md` describes a Laravel/MySQL architecture that is not evidenced by the current Flutter/Firebase implementation and should be treated as stale until reconciled.

## Recommended first task

Resolve tenant deletion and receipt allocation as a single backend consistency task: define/deploy an authorized account-deletion callable and add a least-privilege counter rule or server-side receipt allocator, then test the end-to-end workflows against a non-production Firebase project. Separately decide whether the QR room portal is intended to be anonymous; if yes, design narrowly scoped public data access rather than opening entire collections.

See [open questions](11_OPEN_QUESTIONS.md) and [risk register](09_RISK_REGISTER.md).



# Scope and Method

## Authorized boundary

The inspection began with the working directory confirmed as `C:\Dev\DORM_EASE\DormEase-App`; `pubspec.yaml` exists there. Inspection and documentation are confined to that project. `DormEase-Web`, sibling projects, and parent-directory contents were not accessed. The attachment path was not read because it is outside the authorized project boundary; the user-provided in-message requirements governed the work.

The project root does not contain an `admin/` directory. Administrator functionality found under `lib/admin/` is Flutter application source. A separate Admin Web application is therefore **not verified** by evidence in this workspace. No comparison to another project is made.

## Method

- Mapped tracked-looking project files with `rg --files`, excluding generated/dependency directories.
- Read relevant Flutter entry points, core auth/data/model/service code, tenant/admin modules, Firestore rules, Functions source, Firebase configuration metadata, Android manifests/build declarations, and dependency manifests.
- Followed calls from screens to services and services to Firebase rules/Functions where source was available.
- Treated comments, README architecture, and configured URLs as claims rather than proof of deployed behavior.
- Avoided printing credentials or configuration secrets. Firebase and Cloudinary configuration values are not reproduced here.

## Verification limits

This is static source review. It does not establish deployed Firestore rules or Functions, remote database contents, actual service account permissions, successful uploads, current Gradle/build behavior, or emulator behavior. No Flutter commands or automated tests were run. External API implementation details are documented only where visible in source and marked unverified operationally.

## Evidence labels

- **Observed:** directly present in checked-in source/configuration.
- **Inferred:** follows from source interaction, such as a client request denied by checked-in rules.
- **Unverified:** depends on deployed configuration, credentials, or external services unavailable in the authorized workspace.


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



# Data Model and Backend

## Firestore collections observed

| Collection | Purpose and key relationships | Access in checked-in rules |
|---|---|---|
| `users/{uid}` | Auth-linked profile, role, username/name, password-change flag | Owner/admin read; admin create/delete; owner may only update `mustChangePassword`; admin can update |
| `rooms/{id}` | Room number, capacity/rate/status; tenants reference room ID | Signed-in read; admin write |
| `tenants/{id}` | Resident profile and `userId`/room association | Owner/admin read; admin write |
| `staff/{id}` | Staff directory/assignment records; no separate staff login flow found | Admin read/write |
| `bills/{id}` | Monthly rent, status, proof, late fee, payment/receipt metadata | Tenant/admin reads; admin management; narrow tenant proof update |
| `maintenance/{id}` | Resident reports and admin work orders/status/assignment | Owner/admin read; tenant may create own pending report; admin updates/deletes |
| `announcements/{id}` | Title/message/audience/timestamp | Signed-in read; admin write |
| `counters/{id}` | Receipt sequence is expected by client | No matching rule is present in checked-in rules; default deny |

No relational database connection is used by the inspected Flutter services. `database/migration-examples/` contains PHP examples; production linkage is not established.

## Key relationships and invariants

- Tenant `userId` links a Firestore tenant record to Firebase Auth UID and `users/{uid}`.
- Tenant room assignment references a room document; changing a room number propagates the display number to tenants in a batch.
- A generated monthly bill uses deterministic ID `${tenantUid}_$monthKey`, avoids a second bill for the same tenant/month, and uses the room rate.
- Maintenance reports use tenant UID in `tenantId`; admin work orders can be logged separately.
- Proof image is uploaded to Cloudinary before the proof URL is written to the bill document.

## Data consistency concerns

- Auth creation precedes tenant/profile Firestore batch; failures between these actions may leave Auth-only accounts.
- Tenant deletion attempts a missing callable but continues deleting Firestore records after callable failure, potentially leaving an Auth account.
- Receipt counter transaction targets a collection with no checked-in rule.
- Profile and related tenant documents are separate records; no global transaction spans all related operations.
- Cloudinary image lifecycle/deletion is not implemented in inspected services, so replacing/deleting Firestore references may orphan uploaded assets.

## Privacy and retention questions

The project does not document retention/deletion periods for uploaded proofs, maintenance photos, or identity/contact fields. Define policies and implement corresponding backend deletion before relying on Firestore document deletion as complete erasure.


# Authentication and Authorization

## Authentication

Firebase Authentication email/password is the observed identity provider. `AuthService` maps a username to the configured `@dormease.app`-style login address. Sign-in and password reset use Firebase Auth; password change reauthenticates with the current password. Tenant creation uses a secondary Firebase app for account creation so the current admin session is not displaced.

`AuthGate` observes `authStateChanges`, fetches `users/{uid}`, routes signed-out users to login, checks `role` for the selected portal, and requires tenant password change when `mustChangePassword` is true. This is UX routing; Firestore rules remain the data enforcement layer.

## Roles and privileges

- `admin`: broad management access, enforced by role lookup in Firestore rules.
- `tenant`: own profile/bills and own maintenance request access, with constrained proof updates.
- `staff`: staff directory records exist, but no staff authentication portal or permission role flow was found.
- `guest/public`: no account/application flow found. Public routes exist in Flutter, but Firestore rules require sign-in for room and announcement reads.

## Callable function

`functions/index.js` exports `resetTenantPassword`. It requires an authenticated caller, checks the caller's Firestore role is admin, checks target tenant role, updates the Firebase Auth password, and sets `mustChangePassword`. Deployment and rate limiting are unverified.

The client also calls `deleteTenantAccount`, but that callable is not exported in the inspected Functions entry point. This is a concrete client/server contract mismatch.

## Security observations

- Checked-in rules constrain tenant updates to a small proof-related field set on their own pending bill.
- Tenants cannot create their own user/tenant records through the rules.
- Admin role is derived from mutable profile data but tenant self-updates are limited to `mustChangePassword`; admin bootstrap/recovery policy is not documented.
- Anonymous room/announcement access is absent, so public/guest pages cannot load their data under these rules.
- Receipt counter has no explicit access rule; it should be allocated server-side or through a narrowly constrained rule.
- Cloudinary unsigned preset and client configuration are part of a public client; verify preset restrictions, upload limits, abuse monitoring, and sensitive-content policy.

## Recommendations

1. Fix the delete-account contract with an admin-authorized callable and a recoverable, idempotent deletion sequence.
2. Keep role assignment server-controlled and document secure admin bootstrap.
3. Choose and implement explicit anonymous portal access, limiting exposed fields and collection queries.
4. Protect receipt numbering server-side and restrict writes to sequential allocation.
5. Test security rules with emulator tests for tenant self-access, cross-tenant access, role changes, public reads, and callable authorization.


# Applications, Screens, and Navigation

## Application components in this workspace

The project includes resident and administrator Flutter experiences. `lib/main.dart` chooses admin UI for web/Windows and tenant UI on other platforms. Dedicated entry points are also provided. The expected root `admin/` directory does not exist, so a distinct Admin Web stack and its own frontend entry points cannot be verified.

## Tenant experience

`TenantHome` uses a four-section bottom navigation: Home, History, Ask AI, and Profile, with a central QR scan action. Additional routes/screens include login/forgot-password, notifications, announcements, maintenance report, proof upload, and room QR scanning. Home shows room/rent state, announcements, latest/open bill, proof action, maintenance/report entry, and notifications. History presents payments and reports. Profile includes account details, change password, and sign out.

QR flow compares scanned room ID with the tenant's assigned room; on match it opens the issue report, and on mismatch offers a route to report without scanning. Tenant without a room cannot use room QR flow.

## Administrator experience

`AdminShell` navigation includes Dashboard, Rooms, Tenants, Staff, Payments, Maintenance, Announcements, and Settings. Its notification bell derives transient notifications from live bill and maintenance streams; read state is in memory.

| Section | Observed purpose |
|---|---|
| Dashboard | Operational summaries/recent activity from Firestore |
| Rooms | Room CRUD, tenant occupancy context, QR display |
| Tenants | Tenant provisioning/edit/status/reset/delete workflows |
| Staff | Staff directory and assignment records, no staff sign-in workflow found |
| Payments | Bill generation/review, cash/manual payment, reminder, receipt, deletion |
| Maintenance | Request review, assignment, status, work order, deletion |
| Announcements | Text title/message and audience selection; delete |
| Settings | Admin profile/password and signature settings |

## Guest/public portal

`main_admin.dart` routes `/portal/room/{id}`, room info, and announcements; comments describe public QR pages. Checked-in Firestore rules require authentication to read rooms and announcements. The behavior is therefore inconsistent for anonymous visitors and should be tested/fixed before treating this as a public guest feature.

No guest application form, approval queue, move-in authorization, or application PDF/print workflow was found. No announcement image workflow was found.

## Navigation evidence

Primary entry points: `lib/main.dart`, `lib/main_admin.dart`, `lib/main_tenant.dart`; auth gate: `lib/core/auth_gate.dart`; shells: `lib/admin/admin_shell.dart`, `lib/tenant/tenant_home.dart`; portal routes: `lib/portal/room_portal.dart`.


# Workflows and Business Rules

## Tenant lifecycle

Admin creates an Auth login then writes user and tenant profiles. New tenant profile is marked active and requires a password change. Admin can edit status/details and reset password. Deletion is unreliable: client calls a callable absent from checked-in Functions source, then continues Firestore cleanup on failure.

No guest application-to-tenant approval lifecycle was found. There is no recorded review state for an application.

## Billing and payments

Admin selects a month/due date and generates one rent bill per eligible active tenant using room rate. Existing same-month bill is skipped; tenants moving in after month-end and tenants without valid rate/room are skipped. New bills start pending, no proof, and late fee zero. Tenant uploads a GCash proof image URL; admin verifies or rejects it. Admin can record cash/manual payment, amount, late fee, metadata, and optional receipt image. There is no partial-payment balance ledger in the observed model; manual payment marks the bill paid.

Bill status derives from paid status, proof-submitted state, and due date. Late fee is stored and displayed but not automatically accrued by the monthly generator. Any stated PHP 50/week policy is not encoded as a scheduled calculation in the inspected code.

Receipt UI refers to an “Official Receipt” and a transaction assigns a sequence at first open via `counters/receipt`. Checked-in rules do not permit access to that counter. Review receipt legal wording and numbering controls with the organization before operational use.

## Maintenance

Tenant reports a category/description and optional photo; classifier suggests a category locally. QR scan validates assigned room. The service stores pending status, tenant and room data, optional AI suggestion/photo URL, and timestamp. Admin can create internal work orders, assign a staff directory record, update progress/resolve, or delete. Staff themselves have no observed login/action workflow.

## Announcements

Admin writes title/message and audience (`public`, `tenants`, `guests`) with timestamp. Tenant stream excludes `guests`; public room portal filters public/guests. Rules require sign-in for reads, which prevents anonymous users from reading public/guest notices. Image attachment is not implemented in the observed service/UI.

## Tenant support / Ask AI

`AskAiService` is local deterministic keyword matching, not a remote generative model. It uses tenant and bill data passed by the screen, local English/Filipino FAQ rules, and issue category matching. Unknown questions route users to the front desk. Review hard-coded policy language against approved current dorm policy before presenting it as authoritative.

## Room and staff operations

Admins manage room records and can display QR links. Room-number changes propagate to tenant display data. Staff records are used as directory/assignment data; no separate staff account creation is visible.


# Integrations and Data Flows

## Firebase

Flutter initializes Firebase through `DefaultFirebaseOptions.currentPlatform`. Firebase Auth handles identity. Firestore stores app records and exposes streams; checked-in `firestore.rules` define authorization. Callable Functions provide tenant password reset. Project IDs/configuration values are intentionally omitted from this report.

## Image uploads

Tenant proof and maintenance photos, plus admin manual-payment receipt images, use `CloudinaryService.uploadImage`. Source sends multipart image bytes to Cloudinary's unsigned image-upload endpoint and stores the returned secure URL in Firestore. The account, preset restrictions, retention, size/MIME enforcement, and deletion are unverified. Do not treat client-side configuration as a secret boundary.

## Address lookup

`PsgcService` calls the PSGC public API for province/city/barangay choices and caches results in memory. This is an external dependency; runtime availability, data freshness, and privacy characteristics were not tested.

## PDF / printing

`pdf` and `printing` are present for receipt generation/printing. Receipt numbering involves Firestore counter writes, which are likely denied by the checked-in rules. Browser-specific PNG download helper exists under `lib/admin/`.

## Web hosting and platform config

`firebase.json` configures Functions source, Firestore rules, and Hosting output under `build/web`, and points Android registration metadata to the app Firebase configuration file. This indicates intended Firebase Hosting usage but does not prove any deployment. Android manifest includes internet and camera permissions. No external SQL endpoint is configured in the inspected Flutter services.

## Cross-component integration

Tenant and admin UI use the same `Db` service and Firebase collections; role-specific access is enforced by Firestore rules. The admin UI and tenant UI are co-located Flutter components, not separate backend clients with independently verified contracts. Cross-application synchronization is through Firestore snapshots and writes.


# Risk Register

| Priority | Finding | Evidence / impact | Suggested response |
|---|---|---|---|
| Critical | Tenant Auth deletion callable missing | Client calls `deleteTenantAccount`; Functions source exports only reset callable. Client proceeds with Firestore deletion when callable fails, leaving a sign-in account without app profile. | Implement and deploy idempotent admin callable; do not delete profile if Auth deletion fails; add integration tests. |
| High | Receipt sequence write denied by rules | Client writes `counters/receipt`; no counter match in rules, so default deny blocks official receipt sequence. | Allocate server-side or add strictly constrained callable/rule; test least privilege. |
| High | Public room/announcement routes require auth under rules | QR/public pages need room/announcement reads but rules require signed-in user. Guest view may show unavailable content. | Decide intended audience and expose only safe fields through callable/public projection or narrowly scoped rules. |
| High | Hard-coded rule answers make consequential claims | Local bilingual FAQ includes eviction, deposit forfeiture, and property-retention statements. | Obtain policy/legal owner review, version responses, and provide clear escalation path. |
| Medium | Uploaded images are externally hosted unsigned | Abuse, retention, ownership, URL integrity and deletion controls are not established by source alone. | Restrict preset, enforce limits/types, monitor, define retention, and remove assets on record deletion. |
| Medium | Tenant creation can orphan Auth accounts | Auth user is created before Firestore batch. A batch failure can leave a login with no tenant profile. | Add compensating deletion or backend transaction/saga and reconciliation tool. |
| Medium | Billing lacks automated penalty/partial payment logic | Generated late fee is zero; manual fee is entered; model does not represent remaining balance. | Confirm approved policy and add tested ledger/scheduled calculation only if required. |
| Medium | Staff is a directory, not an authorized role | Staff assignment records exist but no sign-in portal/permission scope found. | Clarify whether staff need app access; otherwise label records as contacts, not users. |
| Medium | Project docs disagree with active implementation | README describes Laravel/MySQL; active app uses Firebase. | Update README to accurately describe this project, deployment and supported entry points. |
| Low | Admin notification read state is ephemeral | Read flags live only in shell state; reset on app restart. | Persist only if durable notifications are a requirement. |

This register is based on checked-in source, not a penetration test or live deployment review.


# Testing and Validation

## Performed

- Confirmed working directory is `C:\Dev\DORM_EASE\DormEase-App` and root `pubspec.yaml` exists.
- Confirmed no project-root `admin/` folder exists; found Flutter admin module under `lib/admin/`.
- Static source review of app entry points, auth gate, data service/models, tenant/admin workflows, Firestore rules, Functions source, package manifests, and Android configuration.
- No source code was changed. Only this audit documentation set is added.

## Not performed

No `flutter analyze`, `flutter test`, Gradle task, `flutter run`, deployment, or live Firebase/Cloudinary/PSGC request was run. Therefore the project is **not build-verified or runtime-verified** by this audit. Static observations such as Firestore rule denial must still be confirmed against deployed rules and an emulator/project test.

## Recommended validation plan

1. Run `flutter analyze` and existing tests in the project root.
2. Use Firebase Emulator Suite with the checked-in rules and Functions to test role gates, per-tenant isolation, payment proof updates, receipt counter, reset password, and deletion failure behavior.
3. Run web and Android smoke tests separately because entry point selection differs by platform.
4. Exercise Cloudinary upload with restricted test preset and inspect stored URLs/retention.
5. Verify public QR room and announcement behavior as signed-out user.

## Existing test surface

The file map includes `test/widget_test.dart`. Test contents and test coverage should be reviewed before treating this as a meaningful suite; no coverage metrics are claimed.


# Open Questions

1. Is a separate Admin Web application intended to exist under a directory that is absent from this workspace? The inspected `lib/admin/` implementation is Flutter; its existence does not establish a separate web stack.
2. Should room QR pages and public/guest announcements be available without authentication? Current checked-in rules deny anonymous reads.
3. Who owns and deploys Firestore rules and Cloud Functions, and do deployed versions match the checked-in files?
4. Is tenant Auth-account deletion required? If so, who may request it, and what should happen when Auth deletion fails?
5. How should receipt numbering work? Is the “Official Receipt” wording approved, and what sequence must be continued? Current client counter path has no checked-in rule.
6. Are partial rent payments supported? Current bill model and manual-payment flow appear to represent a bill as paid in one operation.
7. What is the approved late-fee policy and exact schedule? The inspected generator sets zero; the admin enters a manual late fee.
8. Are tenant applications, move-in approvals, application PDF/printing, and admin approval after move-in still required? No such workflow was found.
9. Should announcements include images? Current observed admin form/service stores title, message, audience, timestamp.
10. Is `staff` only an admin-maintained directory or should staff authenticate and update assigned work orders?
11. Which source is authoritative for dorm rules? The local Ask AI strings include serious legal/financial consequences and require policy approval.
12. What are the image upload security, retention, size/type, and deletion requirements for Cloudinary assets?
13. Is the Laravel/MySQL description in `README.md` historical or intended for this standalone Flutter project? The in-scope code evidence points to Firebase.
14. Which platforms are supported for release? Entry-point selection treats web/Windows as admin and other platforms as tenant, while explicit entrypoints permit alternatives.
15. What Firebase emulator/staging project and acceptance criteria should be used for the recommended integration tests?


