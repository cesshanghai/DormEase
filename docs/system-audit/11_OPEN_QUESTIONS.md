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
