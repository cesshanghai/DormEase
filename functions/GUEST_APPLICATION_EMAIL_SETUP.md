# Guest application email: local hybrid development

This setup keeps Firestore and Authentication on the existing `dormease-1e968` project and runs only Cloud Functions locally. The approval callable uses the application's submitted `guestApplication.email`. Delivery through Resend from the emulator is disabled unless explicitly enabled and the recipient exactly matches the local allowlist.

## Local configuration files

Firebase Functions loads `functions/.env.local` as the emulator-specific override after project parameter files. This is the correct location for the current local Functions Emulator workflow. Keep delivery disabled until you replace the existing confirmation URL with the real public HTTPS web origin and complete Resend setup:

```dotenv
ENABLE_GUEST_EMAIL_DELIVERY=false
GUEST_EMAIL_TEST_RECIPIENT_ALLOWLIST=
GUEST_APPLICATION_EMAIL_FROM="DormEase <applications@YOUR_VERIFIED_DOMAIN>"
GUEST_APPLICATION_CONFIRMATION_BASE_URL="https://dormease-1e968.web.app"
```

The sender entry was preserved and the confirmation base was set to the existing Hosting site's HTTPS origin. Hosting currently has a live release from 2026-11-16, while the current source's confirmation route is newer than the source snapshot tracked immediately after that release. The public route could not be fetched from this environment, so do not enable email delivery until the updated web app is deployed and the confirmation page is verified externally. Other environment files may still provide shared values, but `.env.local` takes precedence while emulating.

The intended Hosting target is the existing Admin Web app (`lib/main_admin.dart`), which also registers `/portal/application-confirm`; `firebase.json` serves `build/web` and rewrites paths to `index.html`. After explicit deployment approval, prepare it with:

```powershell
flutter build web --release -t lib/main_admin.dart --no-web-resources-cdn --output=build/web
```

Then the Hosting-only deployment command would be:

```powershell
firebase deploy --only hosting --project dormease-1e968
```

Neither command was run.

Secret parameters belong in `functions/.secret.local` for emulator use. This file is ignored by Git:

```dotenv
RESEND_API_KEY=your_resend_api_key
GUEST_CONFIRMATION_TOKEN_ENCRYPTION_KEY=your_existing_32_byte_base64_key
```

Never share or commit these values. Preserve the existing token encryption key: replacing it can prevent retrying invitations whose token ciphertext was encrypted with the old key. If there is no safe backup of that key, stop and resolve that before email retries.

## Resend setup

1. Sign in to Resend and add a domain you control under **Domains**.
2. Publish the DNS records Resend displays for that domain, then wait for its dashboard to show the domain as verified.
3. Under **API Keys**, create a sending key restricted to that verified domain where available. Enter it only in `functions/.secret.local`; never put it in source, `.env.dormease-1e968`, or chat.
4. Set `GUEST_APPLICATION_EMAIL_FROM` to an address at the verified domain, for example `DormEase <applications@mail.yourdomain.com>`.

Resend's test sender does not verify delivery to an external Gmail inbox. A verified sender domain is required for the intended Gmail delivery check. No sender domain or Resend credential was verified by this repository inspection.

## Enable one controlled Gmail test

Keep `ENABLE_GUEST_EMAIL_DELIVERY=false` and the allowlist blank until all configuration is ready. Then add only the test Gmail address you designate to `GUEST_EMAIL_TEST_RECIPIENT_ALLOWLIST` (comma-separated for multiple explicitly approved addresses), and change the opt-in to `true`:

```dotenv
ENABLE_GUEST_EMAIL_DELIVERY=true
GUEST_EMAIL_TEST_RECIPIENT_ALLOWLIST=YOUR_DESIGNATED_TEST_GMAIL@gmail.com
```

The server compares the submitted application email to this allowlist case-insensitively. A non-matching recipient is recorded as blocked and is never sent. This task does not identify or guess the Gmail address for you. Use an unmistakably synthetic application that you control; do not approve a real applicant to test. The public confirmation URL must load the actual application, and live Firestore approval still writes approval/bedspace state.

## Start the existing local Functions Emulator

From the repository root, use the live project ID only as the emulator's project context and start only Functions:

```powershell
firebase emulators:start --only functions --project dormease-1e968
```

Do not use the `functions` package's `emulators` or `emulators:qa` scripts for this hybrid workflow; those start Auth/Firestore emulators. Restart the Functions Emulator after changing parameters or secrets. This command does not deploy, but a Functions callable can still write to live Firestore through Admin SDK. Do not invoke approval until you have identified a controlled test application and checked that the assigned bedspace is safe to use.

## Current readiness

- Firebase project alias: `live` → `dormease-1e968`.
- Hosting: `https://dormease-1e968.web.app` has a live release, but its release predates the current confirmation route source; the route has not been verified externally.
- Local confirmation base: set to `https://dormease-1e968.web.app`; email delivery remains disabled pending route deployment/verification.
- Sender: existing local value preserved; verified domain status is not known.
- Emulator delivery: defaults to disabled.
- Recipient allowlist: empty until you designate a test inbox.
- Resend API key and token encryption key: not verified in a local secret file. Configure `functions/.secret.local` securely; never print their values.
- Real Gmail delivery: not tested. No email was sent.
- Deployment/live data: no deployment and no application approval were performed by this setup.
