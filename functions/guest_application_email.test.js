'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  buildGuestApplicationConfirmationEmail,
  deliverGuestApplicationConfirmationEmail,
  encryptConfirmationToken,
  decryptConfirmationToken,
  sendWithResend,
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

test('builds a responsive branded approval invitation with safe applicant and assignment data', () => {
  const message = buildGuestApplicationConfirmationEmail(invitation);
  assert.equal(message.to, 'applicant@example.test');
  assert.equal(message.subject, 'Your DormEase Application Has Been Approved!');
  assert.match(message.text, /^Hi <Alex>,/);
  assert.match(message.text, /YOUR ASSIGNED BEDSPACE/);
  assert.match(message.text, /Room 5/);
  assert.match(message.text, /Bunk 2/);
  assert.match(message.text, /Position: Lower/);
  assert.match(message.text, /intended move-in date/);
  assert.match(message.text, /Philippine time/);
  assert.match(message.text, /application expires/);
  assert.match(message.text, /does not automatically activate your tenant account or begin billing/);
  assert.match(message.html, /&lt;Alex&gt;/);
  assert.doesNotMatch(message.html, /Hi <Alex>/);
  assert.match(message.html, /Room 5/);
  assert.match(message.html, /Bunk 2/);
  assert.match(message.html, /Position:<\/strong> Lower/);
  assert.match(message.html, /CONFIRM MY APPLICATION/);
  assert.match(message.html, /href="https:\/\/dormease\.example\/#\/portal\/application-confirm\?token=synthetic"/);
  assert.match(message.html, /@media only screen/);
  assert.match(message.html, /dormitory administrator/);
  assert.match(message.text, /https:\/\/dormease\.example\/#\/portal\/application-confirm\?token=synthetic/);
  assert.equal((message.html.match(/synthetic/g) || []).length, 1);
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
