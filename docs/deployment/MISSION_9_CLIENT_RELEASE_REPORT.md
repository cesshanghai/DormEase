# Mission 9 — Compatible Client Release Report

## Verdict

**NOT READY — SPECIFIC BLOCKER.** The current source clients are compatible with the pending work-order and announcement Rules paths reviewed below. However, neither release artifact was produced, Dart checks stalled, and there is no evidence that existing Admin or Tenant installations have updated. Do not deploy the stricter Rules until compatible clients are built, distributed, and their rollout is confirmed. Receipt allocation also remains operationally held pending owner reconciliation of the live sequence.

## Admin Compatibility

**Current source: compatible for the reviewed paths.** `lib/admin/maintenance_page.dart` calls `Db.logWorkOrder`; its payload in `lib/core/services/db.dart` matches the Admin Rules schema for internal and tenant-reported work orders. Optional assignment maps to `pending` with null assignee fields; an assigned order maps to `in_progress` and the selected staff ID/name. Rules validate Admin role, schema, category/priority/status, reporter identity/room, photo URL, and active assigned staff. The Admin maintenance list uses `Db.allMaintenance()` and is authorized for Admin reads. Admin assignment, resolution, and deletion remain Admin-only.

The announcement editor exposes exactly `public`, `tenants`, and `guests`; creation/update uses direct Admin Firestore writes accepted by the Rules' Admin authorization and field validation. `Db.allAnnouncements()` is an Admin-only query and remains permitted. Invalid values or payloads are denied by Rules.

Room/tenant/bed lifecycle changes in the current service use role-checked callables rather than the protected direct writes denied by Rules. Other reviewed Admin paths—staff writes, allowed non-financial bill metadata, payment callables, and announcement/work-order writes—retain their intended authorization paths.

## Tenant Compatibility

**Current source: compatible for the reviewed paths.** `Db.announcements()` constrains the Firestore query to `public` and `tenants`, matching the Tenant read rule; it sorts results locally. Guest-only announcements are excluded server-side. `Db.submitMaintenance()` writes the exact Tenant-owned pending-request schema required by Rules, and `Db.tenantMaintenance(uid)` filters by the signed-in tenant ID.

Tenant bill reads are constrained to the tenant UID. GCash proof submission updates only the permitted proof fields on the tenant's own pending bill. Tenant profile reads are self-scoped; tenant-room reads require sign-in; lifecycle and account-sensitive changes use protected callables. The reviewed Tenant payment, profile, and room paths do not require broader Rules access.

## Platforms and Build Results

The workspace is a Flutter project with Android and Web Firebase configurations. Separate entrypoints are present: `lib/main_admin.dart` for Admin Web and `lib/main_tenant.dart` for Tenant Android. Both initialize through `DefaultFirebaseOptions` and the shared emulator opt-in guard. Firebase configuration identifies `dormease-1e968`.

| Artifact | Result | Location |
|---|---|---|
| Admin Web | Build attempted with `flutter build web --no-pub -t lib/main_admin.dart`; no output for 30 seconds, then interrupted. No artifact produced. | `build/web/index.html` absent |
| Tenant Android APK | Not attempted: the Flutter invocation stalled, and Gradle wrapper/dependency cache availability could not be established without risking downloads. | None |

No Firebase CLI, remote operation, deployment, emulator, dependency download, or UI/source modification was performed.

## Older Client Risk

No installed-client inventory or version enforcement is available in this local review. Older Tenant clients with an unfiltered announcement query may receive `permission-denied` under audience-aware Rules. Older Admin/Tenant clients that directly write protected room, tenant, guest-application, billing, or lifecycle fields will be denied after the stricter Rules are deployed. Current source uses callables for those protected changes, but that does not update already-installed binaries. Do not assume users have upgraded.

## Recommended Rollout Order

1. Resolve the receipt-counter prerequisite below; build and locally review both release artifacts without publishing them.
2. Deploy the compatible Functions first, after separate deployment approval. This makes callable operations available to the new clients while old clients can continue under the existing Rules.
3. Distribute/install the Admin Web release and Tenant Android release. Confirm the intended Admin and all users needed for the controlled rollout are on compatible clients; there is no evidence of this yet.
4. Deploy the pending Firestore Rules last, only after Rules emulator tests pass and compatible-client adoption is confirmed. Keep a saved copy of the currently deployed Rules for rollback.
5. Smoke-test with owner-approved QA accounts and synthetic/dedicated records. Do not use real tenant bills for receipt testing.

This is a staged rollout, not an atomic release. If Rules deploy while old clients remain, their denied operations may fail until they update or Rules are rolled back.

## Receipt Restriction

Do not generate a receipt or open an unnumbered bill in a flow that calls `allocateReceiptNumber` until the owner/operator has reconciled the highest existing digital receipt, the latest physical/manual receipt number if applicable, and the existing counter using authorized read-only access. The trusted counter must then be initialized to the highest verified value through an approved server-side/Admin operation. No live receipt data was accessed and no counter was initialized here. The code rejects a missing or stale digital counter, but cannot infer an unrecorded physical receipt number; operationally, receipt generation must remain held until reconciliation is complete.

## Checks

| Check | Result |
|---|---|
| Mission 7 Admin/Tenant client-to-Rules source review | Passed for the paths described above; no emulator Rules test in this mission |
| Node syntax checks | Passed (`functions/index.js`, receipt helper and regression test sources) |
| Node unit tests | Passed: 26/26 |
| Dart analysis | Blocked: `dart analyze` on affected client files produced no output for 30 seconds; interrupted |
| Dart format verification | Blocked: `dart format --output=none --set-exit-if-changed` on affected files produced no output for 30 seconds; interrupted |
| Admin Web build | Blocked: attempted command produced no output for 30 seconds; interrupted; artifact absent |
| Tenant Android build | Not run; local-only dependency availability was not established |
| Firebase / emulator operations | Not run |

## Concrete Blockers

1. Admin Web and Tenant Android artifacts are not available.
2. Dart analysis/format and Admin Web build did not complete in the local tool environment.
3. Existing installations and upgrade adoption are unknown; older clients can fail once stricter Rules are active.
4. Emulator Rules verification remains outstanding.
5. Owner receipt-sequence reconciliation and trusted counter initialization are required before receipt allocation is used or enabled for live unnumbered bills.

No application source or UI files were changed for Mission 9. The report is the only file created in this mission; all pre-existing working-tree changes were preserved.
