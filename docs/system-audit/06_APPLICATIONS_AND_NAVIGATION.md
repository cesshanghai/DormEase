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
