# Guest application confirmation email

Guest application invitations use the Resend HTTP API from Cloud Functions only. The Admin client never receives the provider API key. Approval and bedspace assignment commit first; a provider/configuration failure is recorded on the application and does not roll back either operation.

## Required configuration

1. Verify a sending domain with Resend and choose a sender address on that verified domain.
2. Set the Resend key as a Firebase Functions secret:

   ```powershell
   firebase functions:secrets:set RESEND_API_KEY --project dormease-1e968
   ```

3. Set a separate 32-byte base64 key used only to encrypt the recoverable invitation token for server-side retries:

   ```powershell
   node -e "console.log(require('crypto').randomBytes(32).toString('base64'))"
   firebase functions:secrets:set GUEST_CONFIRMATION_TOKEN_ENCRYPTION_KEY --project dormease-1e968
   ```

   Keep the generated value in a password manager. Losing or rotating it makes previously encrypted invitation tokens unavailable for email retry; it does not invalidate their token hashes or applicant links. Do not put either secret in source control or Flutter configuration.

4. Configure these non-secret Functions parameters through the Firebase deployment prompts or a project-specific `functions/.env.<project-id>` file:

   ```dotenv
   GUEST_APPLICATION_EMAIL_FROM="DormEase <no-reply@your-verified-domain.example>"
   GUEST_APPLICATION_CONFIRMATION_BASE_URL="https://your-public-dormease-host.example"
   ```

   The base URL must be the public Flutter web origin serving `/#/portal/application-confirm`. Production URLs must use HTTPS. Never use a QA URL as the production value.

No real email is sent by unit tests. Emulator Functions leave delivery unconfigured unless a mock provider is injected by a test.

## Delivery and retry

The approval transaction stores the existing SHA-256 token hash plus an AES-256-GCM encrypted token, delivery state, and attempt metadata. Resend is called only after the approval transaction commits. A failed delivery is recorded as `failed` or `not_configured`, with a sanitized code rather than provider response text. Admin retry decrypts the same token, verifies it against the stored hash, and keeps the original confirmation deadline. A short transaction lease prevents concurrent duplicate sends; Resend receives an idempotency key reused for recovery from a stale in-flight attempt.

After changing the Resend or token-encryption secret, deploy only the affected Functions through the project's normal reviewed release process. This change has not been deployed.
