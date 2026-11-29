# DormEase Demo Readiness Checklist

**Scope:** Flutter project in `DormEase-App` only

**Status:** Preparation checklist; interactive runtime readiness is not verified.

For the presentation script, synthetic-data guide, feature showcase, speaking notes, defense questions, and contingency plan, see [`docs/demo/`](../demo/).

## A. Demo Preparation

### Before the presentation

- Use the local Firebase project `demo-dormease` with Auth, Firestore, and Functions emulators. Do not use the configured Firebase project directly for demo data.
- Start the emulators from the app root:

  ```powershell
  npm.cmd --prefix functions run emulators
  ```

- The configured local ports are Auth `9099`, Firestore `8080`, and Functions `5001`. The Firestore Emulator download has previously failed in this environment; if it fails again, use the recovery plan below and do not switch the app to a live Firebase project.
- In a second terminal, seed a synthetic Admin. Enter a throwaway password when prompted:

  ```powershell
  $demoAdminPassword = Read-Host "Synthetic emulator Admin password"
  npm.cmd --prefix functions run emulator:admin -- demo-admin@example.test $demoAdminPassword
  ```

- Launch Admin Web with emulator routing explicitly enabled:

  ```powershell
  flutter run -d chrome -t lib/main_admin.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=FIREBASE_EMULATOR_HOST=127.0.0.1
  ```

- Launch Tenant Android in another terminal, also explicitly routed to emulators:

  ```powershell
  flutter run -d emulator-5554 -t lib/main_tenant.dart --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=FIREBASE_EMULATOR_HOST=10.0.2.2
  ```

- Use only synthetic identities such as `demo-tenant@example.test`. Do not use real tenant credentials, payment records, or email addresses.
- Check the synthetic Admin can sign in and that the Tenant app rejects an Admin account. Do not bypass role or lifecycle gates by editing Firestore directly.
- Announcement and payment-proof images use Cloudinary. Upload only if a known test configuration is available; otherwise do not send files to an unverified external account.
- Keep the emulator terminal visible for errors and local Auth action-link output. No external email should be sent in this demo.

### Pre-demo smoke checks

- Confirm Admin and Tenant commands both include `USE_FIREBASE_EMULATORS=true` and the correct host define.
- Confirm a synthetic room, tenant, and bill appear in the Admin views.
- Confirm the Tenant login reaches the Tenant app and shows that same tenant’s data.
- Confirm the Admin dashboard, tenant list, guest application list, payments, rooms, and announcements load without errors.

## B. Admin Demonstration Sequence

1. Sign in as the synthetic Admin and show Dashboard occupancy, available rooms, and pending collection.
2. Create an available room with a small capacity, then show its status and bed availability in Rooms.
3. Open the public guest form at `/portal/apply` on the local Admin Web origin. Submit an application using synthetic contact details and an `example.test` email.
4. Return to Guest Applications, review the submitted details, select a room/bed, and confirm actual move-in. Show the converted tenant and password-setup status. Explain that move-in can complete even if email initiation needs a retry.
5. In Tenants, show room/bed assignment and lifecycle status. Demonstrate Pending activation or Active → Temporary Away → Return to Active. Process Move-Out only with synthetic data and only after the Tenant experience has been shown.
6. In Payments, generate a bill for the synthetic Active tenant. To demonstrate a fee, use a due date at least seven Manila calendar days before the emulator’s current date. Show bill amount, late fee, overdue duration, and outstanding balance.
7. Demonstrate a synthetic Cash payment and confirm the bill shows Paid and zero outstanding. Do not represent this as a real payment. Only demonstrate GCash proof review if test image hosting is configured safely.
8. Create a text announcement and show its audience. Demonstrate image upload only with verified test Cloudinary configuration; otherwise explain that upload was not runtime-verified.

## C. Tenant Demonstration Sequence

1. Create or convert a synthetic tenant through Admin using `demo-tenant@example.test`.
2. Complete password setup only through the Firebase Auth Emulator action link. Emulator email output is local; it is not a real email delivery test.
3. Sign in through the Tenant Android app using emulator routing. Confirm the Tenant app role gate is active.
4. Show Home’s outstanding balance or verified payment, due date, and late-fee explanation.
5. Show billing History and an announcement. Show an announcement image only if a verified test image configuration is available.
6. Show the tenant’s room/bed in Profile. Do not use a moved-out account for the normal login demonstration; moved-out access should remain restricted.

## D. Feature Showcase

- **Room/bed management:** create a room, show available beds, and demonstrate maintenance status blocking new assignments.
- **Tenant lifecycle:** activate, mark Temporary Away, return to Active, and process a separate Official Move-Out with synthetic data.
- **Guest Applications:** submit through `/portal/apply`, review in Admin, confirm move-in, and show conversion/onboarding status.
- **Tenant onboarding:** show the password-setup status and retry action. Do not claim an external email was delivered.
- **Billing and late fees:** show the original bill, completed-week fee, and resulting balance; refresh should not increase the same fee twice.
- **Payment verification:** demonstrate synthetic cash settlement. Proof verification/rejection requires a safe test image URL and emulator data.
- **Announcements:** show audience filtering; image upload depends on verified test Cloudinary configuration.
- **Dashboard:** show reservation-aware room counts and fee-aware pending collections.

## E. Known Limitations

- Firebase Emulator integration could not be completed because the Firestore Emulator JAR download was unavailable. Callable transactions and Firestore Rules are therefore not runtime-verified in this environment.
- Dart analysis passed and Node unit tests passed, but the Flutter Web build stalled without output and was stopped. An Android build was not attempted after the Flutter CLI stall. Neither platform build is verified.
- Flutter runtime tests have previously stalled and were not repeated for this readiness pass.
- Hosted password-reset action behavior, production authorized domains, and production email templates have not been verified. No real email was sent.
- Cloudinary image upload was not verified with a known test account. No external image upload was performed during this pass.
- No Firebase deployment or production data operation was performed.
- Emulator routing is opt-in. A run command without `USE_FIREBASE_EMULATORS=true` uses the app’s configured Firebase project; do not run against it for this demo.

## F. Demo Recovery Plan

- **Emulator fails to start:** stop there. Do not launch without emulator defines or switch to production. Use prepared screenshots or a code walkthrough and identify interactive backend flows as unverified.
- **Tenant login fails:** confirm Auth and Functions emulators are running, the Android host is `10.0.2.2`, the Tenant app has the emulator defines, and the synthetic account exists. If password action output is unavailable, show the onboarding status/retry action and do not claim successful password setup.
- **Reset email/action is unavailable:** check local Auth Emulator output and retry through the Admin UI. Never use a real tenant’s email or mark onboarding complete by direct document edit. If the action still fails, skip the login portion and state the limitation.
- **A page fails to load:** check the relevant emulator terminal and role/account first. Retry the page once. Do not loosen Rules, change production data, or edit lifecycle/account fields to force the screen to load.
- **Payment proof or announcement image cannot upload:** skip the image-dependent action. Use the synthetic cash-payment path or text-only announcement where available, and identify image upload as unverified.
- **A workflow cannot be demonstrated live:** switch to screenshots or a code walkthrough. Clearly label it as a walkthrough, not runtime verification.
