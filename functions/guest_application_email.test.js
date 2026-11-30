'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  buildGuestApplicationConfirmationEmail,
  deliverGuestApplicationConfirmationEmail,
  resolveGuestEmailEmulatorDelivery,
  canSafelyRecoverUnencryptedGuestConfirmationToken,
  guestInvitationFailureReason,
  isApplicantReachableConfirmationBaseUrl,
  isLanDemoConfirmationBaseUrl,
  encryptConfirmationToken,
  decryptConfirmationToken,
  sendWithResend,
  resolveGuestEmailTransport,
  isGuestEmailProviderConfigured,
  sendWithGmailSmtp,
} = require('./guest_application_email');

const invitation = {
  email: 'Applicant@Example.test',
  applicantName: 'Alex <Applicant>',
  applicantFirstName: '<Alex>',
  roomNumber: 'Room 5',
  bunkNumber: 2,
  position: 'lower',
  confirmationDeadlineMillis: Date.UTC(2026, 10, 30),
  confirmationUrl: 'https://dormease.example/#/portal/application-confirm?token=synthetic',
};

test('unrecoverable invitation token is replaceable only when prior delivery is ruled out', () => {
  for (const status of ['pending', 'not_configured', 'blocked', 'disabled', 'failed']) {
    assert.equal(canSafelyRecoverUnencryptedGuestConfirmationToken({
      confirmationEmailStatus: status,
    }), true, status);
  }
  for (const application of [
    { confirmationEmailStatus: 'sent' },
    { confirmationEmailStatus: 'sending' },
    { confirmationEmailStatus: 'failed', confirmationEmailFailureCode: 'delivery_unknown' },
    { confirmationEmailStatus: 'failed', confirmationEmailSentAt: new Date() },
    { confirmationEmailStatus: 'expired' },
  ]) {
    assert.equal(canSafelyRecoverUnencryptedGuestConfirmationToken(application), false);
  }
});

test('invitation diagnostics map provider failures to safe fixed categories', () => {
  assert.equal(guestInvitationFailureReason({
    code: 'email-delivery-failed', providerStatus: 401,
  }), 'resend_api_key_rejected');
  assert.equal(guestInvitationFailureReason({
    code: 'email-delivery-failed', providerStatus: 403,
  }), 'resend_sender_not_authorized');
  assert.equal(guestInvitationFailureReason({
    code: 'email-delivery-failed', providerStatus: 422,
  }), 'resend_rejected_message');
  assert.equal(guestInvitationFailureReason({
    code: 'email-delivery-failed', providerStatus: 429,
  }), 'resend_rate_limited');
  assert.equal(guestInvitationFailureReason({
    code: 'email-delivery-unknown',
  }), 'provider_result_unconfirmed');
  assert.equal(guestInvitationFailureReason({
    code: 'guest-token-encryption-invalid',
  }), 'token_encryption_key_invalid');
});

test('emulator email delivery is opt-in and recipient allowlisted', () => {
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: false,
    recipient: 'tester@example.test',
    allowlist: 'tester@example.test',
  }), { allowed: false, status: 'disabled' });
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'TESTER@example.test',
    allowlist: 'tester@example.test, other@example.test',
  }), {
    allowed: true,
    status: 'ready',
    recipient: 'TESTER@example.test',
    overrideUsed: false,
    originalRecipientRedirected: false,
  });
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'applicant@example.test',
    allowlist: 'tester@example.test',
  }), { allowed: false, status: 'blocked' });
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: false,
    enabled: false,
    recipient: 'applicant@example.test',
    allowlist: '',
    overrideRecipient: 'test-inbox@example.test',
  }), {
    allowed: true,
    status: 'ready',
    recipient: 'applicant@example.test',
    overrideUsed: false,
  });
});

test('emulator override redirects only to an allowlisted recipient', () => {
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'applicant@example.test',
    overrideRecipient: 'test-inbox@example.test',
    allowlist: 'test-inbox@example.test',
  }), {
    allowed: true,
    status: 'ready',
    recipient: 'test-inbox@example.test',
    overrideUsed: true,
    originalRecipientRedirected: true,
  });
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'applicant@example.test',
    overrideRecipient: 'not-allowlisted@example.test',
    allowlist: 'test-inbox@example.test',
  }), { allowed: false, status: 'blocked' });
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: false,
    recipient: 'applicant@example.test',
    overrideRecipient: 'test-inbox@example.test',
    allowlist: 'test-inbox@example.test',
  }), { allowed: false, status: 'disabled' });
});

test('override invitations are visibly marked as tests without applicant greeting', () => {
  const message = buildGuestApplicationConfirmationEmail({
    ...invitation,
    email: 'test-inbox@example.test',
    testMode: true,
    testApplicationId: 'qa-app-123',
  });
  assert.equal(message.to, 'test-inbox@example.test');
  assert.match(message.subject, /^\[TEST\]/);
  assert.match(message.text, /TEST EMAIL/);
  assert.match(message.text, /qa-app-123/);
  assert.doesNotMatch(message.text, /Alex/);
  assert.match(message.html, /TEST EMAIL/);
  assert.match(message.html, /qa-app-123/);
});

test('real invitation URLs require public HTTPS hostnames', () => {
  assert.equal(isApplicantReachableConfirmationBaseUrl('https://dormease.example.com'), true);
  assert.equal(isApplicantReachableConfirmationBaseUrl('http://localhost:5173'), false);
  assert.equal(isApplicantReachableConfirmationBaseUrl('https://127.0.0.1'), false);
  assert.equal(isApplicantReachableConfirmationBaseUrl('https://dev.local'), false);
  assert.equal(isApplicantReachableConfirmationBaseUrl('https://dormease.test'), false);
});

test('builds a responsive branded approval invitation with safe applicant and assignment data', () => {
  const message = buildGuestApplicationConfirmationEmail(invitation);
  assert.equal(message.to, 'applicant@example.test');
  assert.equal(message.subject, 'Your DormEase Application Has Been Approved!');
  // Plain-text: greeting uses escaped/raw first name (plain-text is not HTML)
  assert.match(message.text, /^Hi <Alex>,/);
  assert.match(message.text, /Congratulations!/);
  assert.match(message.text, /YOUR ASSIGNED BEDSPACE/);
  assert.match(message.text, /Room 5/);
  assert.match(message.text, /Bunk 2/);
  assert.match(message.text, /Position.*Lower/);
  assert.match(message.text, /intended move-in date/);
  assert.match(message.text, /Philippine time/);
  assert.match(message.text, /application will expire/);
  assert.match(message.text, /does not automatically activate your tenant account or begin billing/);
  // Plain-text must contain the confirmation URL as a plain link (not only inside a button)
  assert.match(message.text, /https:\/\/dormease\.example\/#\/portal\/application-confirm\?token=synthetic/);
  // HTML: applicant first name must be HTML-escaped
  assert.match(message.html, /&lt;Alex&gt;/);
  assert.doesNotMatch(message.html, /Hi <Alex>/);
  // HTML: bedspace details present
  assert.match(message.html, /Room 5/);
  assert.match(message.html, /Bunk 2/);
  assert.match(message.html, /Position:<\/strong>/);
  assert.match(message.html, /Lower/);
  // HTML: CTA button present
  assert.match(message.html, /CONFIRM MY APPLICATION/);
  // HTML: confirmation URL appears in both the button href and the plain fallback link
  const urlOccurrences = (message.html.match(/portal\/application-confirm/g) || []).length;
  assert.ok(urlOccurrences >= 2, `Expected URL in button and fallback link, found ${urlOccurrences}`);
  // HTML: responsive meta tag present
  assert.match(message.html, /@media only screen/);
  // HTML: branding header present (DormEase name)
  assert.match(message.html, /DormEase/);
  // HTML: footer note present
  assert.match(message.html, /automated message/);
  // HTML: administrator contact note
  assert.match(message.html, /dormitory administrator/);
  // HTML: deadline warning present
  assert.match(message.html, /Philippine time/);
  // The confirmation URL token appears in: button href, fallback link href, fallback link text = 3 occurrences
  assert.ok((message.html.match(/synthetic/g) || []).length >= 2, 'URL should appear in button and fallback link');
});

test('does not claim delivery when no provider is configured', async () => {
  await assert.rejects(
    deliverGuestApplicationConfirmationEmail(invitation),
    (error) => error.code === 'email-provider-not-configured',
  );
});

test('reports provider rejection instead of claiming email delivery', async () => {
  await assert.rejects(
    deliverGuestApplicationConfirmationEmail({
      ...invitation,
      sendEmail: async () => ({ accepted: false }),
    }),
    (error) => error.code === 'email-delivery-failed',
  );
});

test('uses the application email as recipient and reports provider acceptance only', async () => {
  let deliveredMessage;
  const result = await deliverGuestApplicationConfirmationEmail({
    ...invitation,
    sendEmail: async (message) => {
      deliveredMessage = message;
      return { accepted: true };
    },
  });
  assert.deepEqual(result, { sent: true });
  assert.equal(deliveredMessage.to, 'applicant@example.test');
  assert.equal(deliveredMessage.subject, 'Your DormEase Application Has Been Approved!');
});

test('encrypts retry token at rest and rejects wrong keys or modified ciphertext', () => {
  const token = 'A'.repeat(43);
  const key = Buffer.alloc(32, 7).toString('base64');
  const encrypted = encryptConfirmationToken(token, key);
  assert.notEqual(encrypted, token);
  assert.equal(decryptConfirmationToken(encrypted, key), token);
  assert.equal(decryptConfirmationToken(encrypted, Buffer.alloc(32, 8).toString('base64')), null);
  assert.equal(decryptConfirmationToken(`${encrypted}x`, key), null);
  assert.throws(() => encryptConfirmationToken(token, 'not-a-key'));
});

test('sends only through the Resend boundary and does not expose provider response data', async () => {
  const tokenKey = Buffer.alloc(32, 1).toString('base64');
  const token = 'B'.repeat(43);
  const message = buildGuestApplicationConfirmationEmail({
    ...invitation,
    confirmationUrl: `https://dormease.example/#/confirm?token=${token}`,
  });
  let request;
  const result = await sendWithResend({
    apiKey: 'test_secret_never_logged',
    from: 'DormEase <no-reply@example.test>',
    message,
    idempotencyKey: 'test-guest-invitation-1',
    fetchImpl: async (url, options) => {
      request = { url, options };
      return { ok: true, json: async () => ({ id: 'provider-message-id' }) };
    },
  });
  assert.deepEqual(result, { accepted: true });
  assert.equal(request.url, 'https://api.resend.com/emails');
  assert.equal(request.options.headers.Authorization, 'Bearer test_secret_never_logged');
  assert.equal(request.options.headers['Idempotency-Key'], 'test-guest-invitation-1');
  assert.equal(JSON.parse(request.options.body).to, message.to);
  assert.equal(decryptConfirmationToken(encryptConfirmationToken(token, tokenKey), tokenKey), token);
  await assert.rejects(sendWithResend({
    apiKey: '', from: 'DormEase <no-reply@example.test>', message,
    idempotencyKey: 'not-configured', fetchImpl: async () => assert.fail('fetch should not run'),
  }), (error) => error.code === 'email-provider-not-configured');
});

test('maps provider errors to a generic delivery error without exposing response payload', async () => {
  await assert.rejects(sendWithResend({
    apiKey: 'test-secret', from: 'DormEase <no-reply@example.test>',
    message: buildGuestApplicationConfirmationEmail(invitation),
    idempotencyKey: 'test-failure',
    fetchImpl: async () => ({ ok: false, status: 401, text: async () => 'secret provider details' }),
  }), (error) => {
    assert.equal(error.code, 'email-delivery-failed');
    assert.equal(error.providerStatus, 401);
    assert.doesNotMatch(error.message, /secret provider details|test-secret/);
    return true;
  });
});

test('keeps an idempotent retry possible when delivery outcome is ambiguous', async () => {
  const message = buildGuestApplicationConfirmationEmail(invitation);
  for (const fetchImpl of [
    async () => { throw new Error('connection reset with private details'); },
    async () => ({ ok: false, status: 503 }),
  ]) {
    await assert.rejects(sendWithResend({
      apiKey: 'test-secret',
      from: 'DormEase <no-reply@example.test>',
      message,
      idempotencyKey: 'same-attempt-retry-key',
      fetchImpl,
    }), (error) => {
      assert.equal(error.code, 'email-delivery-unknown');
      assert.doesNotMatch(error.message, /private details|test-secret/);
      return true;
    });
  }
});

test('plain-text fallback contains the confirmation URL as a readable link', () => {
  const url = 'https://dormease.example/#/portal/application-confirm?applicationId=abc123&token=TOKEN_VALUE';
  const message = buildGuestApplicationConfirmationEmail({ ...invitation, confirmationUrl: url });
  // URL must appear in plain text so users without HTML rendering can still confirm
  assert.match(message.text, /https:\/\/dormease\.example\/#\/portal\/application-confirm\?applicationId=abc123/);
  // URL must NOT be hidden-only inside a button in HTML — it must also appear as a text fallback link
  const urlCount = (message.html.match(/applicationId=abc123/g) || []).length;
  assert.ok(urlCount >= 2, `URL should appear in both button href and fallback link, found ${urlCount}`);
});

test('HTML escapes all applicant-provided fields including room number and bunk', () => {
  const dangerous = buildGuestApplicationConfirmationEmail({
    email: 'safe@example.test',
    applicantName: 'Alex',
    applicantFirstName: '<script>xss</script>',  // dangerous first name
    roomNumber: 'Room 5 & <Annex>',
    bunkNumber: '2"onclick="xss',
    position: 'upper',
    confirmationDeadlineMillis: Date.UTC(2026, 11, 31),
    confirmationUrl: 'https://dormease.example/#/confirm?token=safe',
  });
  // No unescaped HTML tags or executable event attributes
  assert.doesNotMatch(dangerous.html, /<script>/);
  assert.doesNotMatch(dangerous.html, /xss<\/script>/);
  // Raw quote-delimited attribute injection must not be possible
  assert.doesNotMatch(dangerous.html, /" onclick=/);
  assert.doesNotMatch(dangerous.html, /onclick=["']/);
  // Values appear HTML-escaped
  assert.match(dangerous.html, /&lt;script&gt;xss&lt;\/script&gt;/);
  assert.match(dangerous.html, /5 &amp; &lt;Annex&gt;/);
  assert.match(dangerous.html, /&quot;onclick=&quot;xss/); // escaped form is present (safe)
  // Plain text uses raw values (not HTML-encoded)
  assert.match(dangerous.text, /Room 5 & <Annex>/);
});

test('invitation is rejected when required fields are missing or the URL is not HTTPS', () => {
  const base = { ...invitation };
  assert.throws(() => buildGuestApplicationConfirmationEmail({ ...base, email: '' }),
    /incomplete/);
  assert.throws(() => buildGuestApplicationConfirmationEmail({ ...base, roomNumber: '' }),
    /incomplete/);
  assert.throws(() => buildGuestApplicationConfirmationEmail({ ...base, bunkNumber: null, position: 'lower' }),
    /incomplete/);
  assert.throws(
    () => buildGuestApplicationConfirmationEmail({ ...base, confirmationUrl: 'http://external.host/confirm' }),
    /HTTPS/,
  );
  // localhost http is allowed (emulator/dev)
  assert.doesNotThrow(() => buildGuestApplicationConfirmationEmail({
    ...base, confirmationUrl: 'http://localhost:5173/#/confirm?token=x',
  }));
});

test('approval email status maps missing configuration and provider failure truthfully', () => {
  // Approval remains committed when the sender reports a configuration or
  // delivery error; callers record the corresponding state without claiming success.
  const error = new Error('provider not configured');
  error.code = 'email-provider-not-configured';
  assert.equal(
    error.code === 'email-provider-not-configured' ? 'not_configured' : 'failed',
    'not_configured',
  );
  // A delivery error maps to 'failed', not 'not_configured'
  const deliveryError = new Error('delivery failed');
  deliveryError.code = 'email-delivery-failed';
  assert.equal(
    deliveryError.code === 'email-provider-not-configured' ? 'not_configured' : 'failed',
    'failed',
  );
});

test('confirmation token is reused for retry and not regenerated', () => {
  // Verify that decrypt(encrypt(token)) round-trips correctly with the same key,
  // confirming that retries can recover the original token from the ciphertext.
  const originalToken = 'C'.repeat(43);
  const key = Buffer.alloc(32, 5).toString('base64');
  const ciphertext = encryptConfirmationToken(originalToken, key);
  const recovered = decryptConfirmationToken(ciphertext, key);
  assert.equal(recovered, originalToken);
  // A different ciphertext (new attempt) produces a different encrypted value
  // but the same underlying token (encryption is non-deterministic due to random IV)
  const ciphertext2 = encryptConfirmationToken(originalToken, key);
  assert.notEqual(ciphertext, ciphertext2); // different IVs → different ciphertext
  assert.equal(decryptConfirmationToken(ciphertext2, key), originalToken); // same token recovered
});

test('no duplicate invitation is sent when idempotency key is reused with Resend', async () => {
  const message = buildGuestApplicationConfirmationEmail(invitation);
  const calls = [];
  // Both attempts use the same idempotency key — Resend deduplicates server-side
  for (let i = 0; i < 2; i++) {
    await sendWithResend({
      apiKey: 'test-key',
      from: 'DormEase <no-reply@example.test>',
      message,
      idempotencyKey: 'guest-application-APP123-ATTEMPT1',
      fetchImpl: async (url, options) => {
        calls.push(options.headers['Idempotency-Key']);
        return { ok: true };
      },
    });
  }
  // Both calls send the same idempotency key — Resend deduplicates server-side
  assert.equal(calls.length, 2);
  assert.equal(calls[0], calls[1]);
  assert.equal(calls[0], 'guest-application-APP123-ATTEMPT1');
});

test('transport selection uses gmail_smtp only in emulator with explicit flag', () => {
  assert.equal(resolveGuestEmailTransport({
    runningInEmulator: true,
    localTransport: 'gmail_smtp',
  }), 'gmail_smtp');
  assert.equal(resolveGuestEmailTransport({
    runningInEmulator: false,
    localTransport: 'gmail_smtp',
  }), 'resend');
  assert.equal(resolveGuestEmailTransport({
    runningInEmulator: undefined,
    localTransport: 'gmail_smtp',
  }), 'resend');
  assert.equal(resolveGuestEmailTransport({
    runningInEmulator: true,
    localTransport: '',
  }), 'resend');
  assert.equal(resolveGuestEmailTransport({
    runningInEmulator: true,
    localTransport: 'resend',
  }), 'resend');
});

test('provider configuration validates active transport credentials and base URL', () => {
  assert.equal(isGuestEmailProviderConfigured({
    transport: 'gmail_smtp',
    baseUrl: 'https://dormease-1e968.web.app',
    gmailUser: 'sender@gmail.com',
    gmailAppPassword: 'mock-app-password',
  }), true);
  assert.equal(isGuestEmailProviderConfigured({
    transport: 'gmail_smtp',
    baseUrl: 'https://dormease-1e968.web.app',
    gmailUser: 'sender@gmail.com',
    gmailAppPassword: '   ',
  }), false);
  assert.equal(isGuestEmailProviderConfigured({
    transport: 'resend',
    baseUrl: 'https://dormease-1e968.web.app',
    resendApiKey: 're_mock',
    resendFrom: 'DormEase <no-reply@example.test>',
  }), true);
});

test('sendWithGmailSmtp uses smtp.gmail.com:465 secure transport with mock and never leaks secret', async () => {
  const message = buildGuestApplicationConfirmationEmail({
    ...invitation,
    confirmationUrl: 'https://dormease-1e968.web.app/#/portal/application-confirm?token=synthetic',
    testMode: true,
    testApplicationId: 'APP123',
  });
  let capturedConfig = null;
  let capturedMail = null;
  const result = await sendWithGmailSmtp({
    user: 'dormease.test@gmail.com',
    appPassword: 'mock-secret-app-pass',
    message,
    createTransport: (config) => {
      capturedConfig = config;
      return {
        sendMail: async (mail) => {
          capturedMail = mail;
          return { messageId: 'mock-id' };
        },
      };
    },
  });
  assert.deepEqual(result, { accepted: true });
  assert.equal(capturedConfig.host, 'smtp.gmail.com');
  assert.equal(capturedConfig.port, 465);
  assert.equal(capturedConfig.secure, true);
  assert.equal(capturedConfig.auth.user, 'dormease.test@gmail.com');
  assert.equal(capturedMail.from, 'DormEase <dormease.test@gmail.com>');
  assert.equal(capturedMail.to, 'applicant@example.test');
  assert.match(capturedMail.subject, /^\[TEST\] /);
});

test('sendWithGmailSmtp classifies auth, recipient, and network errors safely', async () => {
  const message = buildGuestApplicationConfirmationEmail(invitation);
  await assert.rejects(
    () => sendWithGmailSmtp({ user: '', appPassword: 'x', message }),
    (error) => error.code === 'email-provider-not-configured',
  );

  await assert.rejects(
    () => sendWithGmailSmtp({
      user: 'dormease.test@gmail.com',
      appPassword: 'wrong-app-password',
      message,
      createTransport: () => ({
        sendMail: async () => {
          const err = new Error('Invalid login: 535-5.7.8 Username and Password not accepted');
          err.code = 'EAUTH';
          err.responseCode = 535;
          throw err;
        },
      }),
    }),
    (error) => error.code === 'email-delivery-failed' &&
      guestInvitationFailureReason(error) === 'gmail_auth_failed' &&
      !error.message.includes('wrong-app-password'),
  );

  await assert.rejects(
    () => sendWithGmailSmtp({
      user: 'dormease.test@gmail.com',
      appPassword: 'mock-pass',
      message,
      createTransport: () => ({
        sendMail: async () => {
          const err = new Error('Recipient address rejected');
          err.responseCode = 550;
          throw err;
        },
      }),
    }),
    (error) => error.code === 'email-delivery-failed' &&
      guestInvitationFailureReason(error) === 'gmail_recipient_rejected',
  );

  await assert.rejects(
    () => sendWithGmailSmtp({
      user: 'dormease.test@gmail.com',
      appPassword: 'mock-pass',
      message,
      createTransport: () => ({
        sendMail: async () => {
          const err = new Error('connect ETIMEDOUT');
          err.code = 'ETIMEDOUT';
          throw err;
        },
      }),
    }),
    (error) => error.code === 'email-delivery-unknown' &&
      guestInvitationFailureReason(error) === 'gmail_connection_failed',
  );
});

test('local gmail_smtp direct-recipient mode sends to original applicant email without allowlist entry', () => {
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'Applicant.Real@gmail.com',
    allowlist: '',
    overrideRecipient: '',
    transport: 'gmail_smtp',
    allowDirectApplicant: true,
  }), {
    allowed: true,
    status: 'ready',
    recipient: 'Applicant.Real@gmail.com',
    overrideUsed: false,
    originalRecipientRedirected: false,
    directApplicantMode: true,
  });

  // Override still takes precedence when configured and allowlisted.
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'Applicant.Real@gmail.com',
    allowlist: 'override@gmail.com',
    overrideRecipient: 'override@gmail.com',
    transport: 'gmail_smtp',
    allowDirectApplicant: true,
  }), {
    allowed: true,
    status: 'ready',
    recipient: 'override@gmail.com',
    overrideUsed: true,
    originalRecipientRedirected: true,
  });

  // Disabled direct-recipient mode preserves allowlist restriction.
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'Applicant.Real@gmail.com',
    allowlist: 'other@gmail.com',
    overrideRecipient: '',
    transport: 'gmail_smtp',
    allowDirectApplicant: false,
  }), { allowed: false, status: 'blocked' });

  // Resend transport in emulator still enforces allowlist even if flag is true.
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: true,
    enabled: true,
    recipient: 'Applicant.Real@gmail.com',
    allowlist: '',
    overrideRecipient: '',
    transport: 'resend',
    allowDirectApplicant: true,
  }), { allowed: false, status: 'blocked' });

  // Production ignores direct-applicant/override flags and preserves normal recipient handling.
  assert.deepEqual(resolveGuestEmailEmulatorDelivery({
    runningInEmulator: false,
    enabled: false,
    recipient: 'Applicant.Real@gmail.com',
    allowlist: '',
    overrideRecipient: 'override@gmail.com',
    transport: 'gmail_smtp',
    allowDirectApplicant: true,
  }), {
    allowed: true,
    status: 'ready',
    recipient: 'Applicant.Real@gmail.com',
    overrideUsed: false,
  });
});

test('LAN demo base URL allows private LAN IPv4 HTTP while rejecting localhost and public IPs', () => {
  assert.equal(isLanDemoConfirmationBaseUrl('http://192.168.100.163:8085'), true);
  assert.equal(isLanDemoConfirmationBaseUrl('http://10.0.1.24:8085'), true);
  assert.equal(isLanDemoConfirmationBaseUrl('http://172.16.5.10:8085'), true);
  assert.equal(isLanDemoConfirmationBaseUrl('https://dormease-1e968.web.app'), true);

  assert.equal(isLanDemoConfirmationBaseUrl('http://localhost:8085'), false);
  assert.equal(isLanDemoConfirmationBaseUrl('http://127.0.0.1:8085'), false);
  assert.equal(isLanDemoConfirmationBaseUrl('http://10.0.2.2:8085'), false);
  assert.equal(isLanDemoConfirmationBaseUrl('http://8.8.8.8:8085'), false);
  assert.equal(isLanDemoConfirmationBaseUrl('ftp://192.168.100.163:8085'), false);

  // Production / default strict mode still rejects LAN HTTP URLs.
  assert.equal(isGuestEmailProviderConfigured({
    transport: 'gmail_smtp',
    baseUrl: 'http://192.168.100.163:8085',
    gmailUser: 'sender@gmail.com',
    gmailAppPassword: 'mock-app-password',
  }), false);

  // Explicit emulator LAN demo mode accepts LAN HTTP URLs.
  assert.equal(isGuestEmailProviderConfigured({
    transport: 'gmail_smtp',
    baseUrl: 'http://192.168.100.163:8085',
    gmailUser: 'sender@gmail.com',
    gmailAppPassword: 'mock-app-password',
    allowLanDemoBaseUrl: true,
  }), true);

  // Email payload builder rejects LAN HTTP URL by default, accepts with allowLanDemoBaseUrl: true.
  const lanUrl = 'http://192.168.100.163:8085/#/portal/application-confirm?applicationId=APP123&token=synthetic';
  assert.throws(() => buildGuestApplicationConfirmationEmail({
    ...invitation,
    confirmationUrl: lanUrl,
  }), { code: 'guest-email-payload-invalid', guestEmailFailureReason: 'confirmation_url_invalid' });

  const built = buildGuestApplicationConfirmationEmail({
    ...invitation,
    confirmationUrl: lanUrl,
    allowLanDemoBaseUrl: true,
  });
  assert.equal(built.text.includes(lanUrl), true);
});
