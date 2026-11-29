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
