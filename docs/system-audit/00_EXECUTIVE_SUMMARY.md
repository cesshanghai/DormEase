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
