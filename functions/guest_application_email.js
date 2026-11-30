'use strict';

const crypto = require('crypto');
const net = require('net');

/** Emulator email is opt-in and restricted to explicitly approved test inboxes unless local direct-applicant mode is explicitly enabled for Gmail SMTP. */
function resolveGuestEmailEmulatorDelivery({
  runningInEmulator,
  enabled,
  recipient,
  allowlist,
  overrideRecipient = '',
  transport = 'resend',
  allowDirectApplicant = false,
}) {
  const originalRecipient = typeof recipient === 'string' ? recipient.trim() : '';
  if (!runningInEmulator) {
    return { allowed: true, status: 'ready', recipient: originalRecipient, overrideUsed: false };
  }
  if (enabled !== true) return { allowed: false, status: 'disabled' };
  const override = typeof overrideRecipient === 'string' ? overrideRecipient.trim() : '';
  const deliveryRecipient = override || originalRecipient;
  const normalizedRecipient = deliveryRecipient.toLowerCase();
  const allowedRecipients = typeof allowlist === 'string'
    ? allowlist.split(',').map((address) => address.trim().toLowerCase()).filter(Boolean)
    : [];
  const overrideUsed = Boolean(override);
  const directApplicantMode = !overrideUsed &&
    transport === 'gmail_smtp' &&
    allowDirectApplicant === true;
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(deliveryRecipient) ||
      (!directApplicantMode && !allowedRecipients.includes(normalizedRecipient))) {
    return { allowed: false, status: 'blocked' };
  }
  return {
    allowed: true,
    status: 'ready',
    recipient: deliveryRecipient,
    overrideUsed,
    originalRecipientRedirected: overrideUsed &&
      originalRecipient.toLowerCase() !== normalizedRecipient,
    ...(directApplicantMode ? { directApplicantMode: true } : {}),
  };
}

/** A missing token may be replaced only when no invitation could have reached the applicant. */
function canSafelyRecoverUnencryptedGuestConfirmationToken(application) {
  if (!application || typeof application !== 'object') return false;
  if (application.confirmationEmailStatus === 'sent' ||
      application.confirmationEmailStatus === 'sending' ||
      application.confirmationEmailSentAt ||
      application.confirmationEmailFailureCode === 'delivery_unknown') {
    return false;
  }
  return ['pending', 'not_configured', 'blocked', 'disabled', 'failed']
    .includes(application.confirmationEmailStatus);
}

/** Returns only a fixed, non-sensitive category suitable for logs and Admin UI. */
function guestInvitationFailureReason(error) {
  if (error?.guestEmailFailureReason) return error.guestEmailFailureReason;
  switch (error?.code) {
    case 'email-provider-not-configured': return 'provider_not_configured';
    case 'email-delivery-unknown': return 'provider_result_unconfirmed';
    case 'email-delivery-failed':
      if (error.providerStatus === 401) return 'resend_api_key_rejected';
      if (error.providerStatus === 403) return 'resend_sender_not_authorized';
      if (error.providerStatus === 422) return 'resend_rejected_message';
      if (error.providerStatus === 429) return 'resend_rate_limited';
      return 'provider_rejected_request';
    case 'guest-token-encryption-invalid': return 'token_encryption_key_invalid';
    case 'guest-token-not-recoverable': return 'confirmation_token_unavailable';
    case 'guest-email-payload-invalid': return error.guestEmailFailureReason || 'application_email_details_incomplete';
    case 'failed-precondition': return 'application_not_eligible';
    default: return 'unexpected_email_error';
  }
}

function guestEmailError(message, code, failureReason) {
  const error = new Error(message);
  error.code = code;
  if (failureReason) error.guestEmailFailureReason = failureReason;
  return error;
}

/** Real applicant emails must not contain a localhost/emulator confirmation URL. */
function isApplicantReachableConfirmationBaseUrl(value) {
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase();
    if (url.protocol !== 'https:' || net.isIP(host) !== 0) return false;
    if (!host.includes('.') || ['localhost'].includes(host) ||
        /\.(localhost|local|test|example|invalid)$/.test(host)) return false;
    return true;
  } catch (_) {
    return false;
  }
}

function isPrivateLanIpv4(host) {
  if (net.isIPv4(host) !== true) return false;
  const parts = host.split('.').map(Number);
  return parts[0] === 10 ||
    (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) ||
    (parts[0] === 192 && parts[1] === 168);
}

/**
 * Emulator-only LAN demo URL check. Allows http://<private-lan-ipv4>:<port>
 * while rejecting localhost, loopback, and Android-emulator-only 10.0.2.2 so a
 * real phone on Wi-Fi never receives an unreachable loopback link.
 */
function isLanDemoConfirmationBaseUrl(value) {
  if (isApplicantReachableConfirmationBaseUrl(value)) return true;
  try {
    const url = new URL(value);
    const host = url.hostname.toLowerCase();
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return false;
    if (host === 'localhost' || host === '127.0.0.1' || host === '::1' ||
        host === '0.0.0.0' || host === '10.0.2.2') {
      return false;
    }
    return isPrivateLanIpv4(host);
  } catch (_) {
    return false;
  }
}

/** Build the DormEase confirmation invitation accepted by the provider adapter. */
function buildGuestApplicationConfirmationEmail({
  email,
  applicantName,
  applicantFirstName,
  roomNumber,
  bunkNumber,
  position,
  confirmationDeadlineMillis,
  confirmationUrl,
  testMode = false,
  testApplicationId,
  allowLanDemoBaseUrl = false,
}) {
  const required = [email, applicantName, roomNumber, confirmationUrl];
  if (required.some((value) => typeof value !== 'string' || !value.trim()) ||
      !Number.isSafeInteger(confirmationDeadlineMillis) ||
      (testMode && (typeof testApplicationId !== 'string' ||
        !/^[A-Za-z0-9_-]{1,150}$/.test(testApplicationId)))) {
    throw guestEmailError(
      'Guest application invitation information is incomplete.',
      'guest-email-payload-invalid',
      'application_email_details_incomplete',
    );
  }
  let url;
  try {
    url = new URL(confirmationUrl);
  } catch (_) {
    throw guestEmailError(
      'Guest application confirmation URL is invalid.',
      'guest-email-payload-invalid',
      'confirmation_url_invalid',
    );
  }
  const isAllowedHttp = url.protocol === 'http:' &&
    (['localhost', '127.0.0.1'].includes(url.hostname) ||
      (allowLanDemoBaseUrl && isLanDemoConfirmationBaseUrl(confirmationUrl)));
  if (url.protocol !== 'https:' && !isAllowedHttp) {
    throw guestEmailError(
      'Guest application confirmation link must use HTTPS.',
      'guest-email-payload-invalid',
      'confirmation_url_invalid',
    );
  }
  const deadline = new Intl.DateTimeFormat('en-PH', {
    timeZone: 'Asia/Manila', dateStyle: 'medium', timeStyle: 'short',
  }).format(new Date(confirmationDeadlineMillis));
  const cleanName = testMode
    ? 'Local test recipient'
    : applicantFirstName?.trim() || applicantName.trim().split(/\s+/)[0];
  const cleanRoom = roomNumber.trim();
  const cleanBunk = String(bunkNumber ?? '').trim();
  const cleanPosition = String(position ?? '').trim();
  if (!cleanBunk) {
    throw guestEmailError(
      'Guest application bedspace information is incomplete.',
      'guest-email-payload-invalid',
      'assignment_details_incomplete',
    );
  }
  const displayPosition = cleanPosition
    ? `${cleanPosition[0].toUpperCase()}${cleanPosition.slice(1).toLowerCase()}`
    : 'Not provided';
  const escapeHtml = (value) => value.replace(/[&<>"']/g, (character) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character]);
  const text = [
    ...(testMode ? [
      'TEST EMAIL — This invitation was redirected by the local Functions Emulator.',
      `Test application reference: ${testApplicationId}`,
      'The applicant was not emailed. Do not use this message to confirm the application.',
      '',
    ] : []),
    `Hi ${cleanName},`,
    '',
    'Congratulations! Your dormitory application to DormEase has been approved.',
    'Your bedspace has been reserved and is waiting for your confirmation.',
    '',
    '--- YOUR ASSIGNED BEDSPACE ---',
    `Room:      ${cleanRoom}`,
    `Bedspace:  Bunk ${cleanBunk}`,
    `Position:  ${displayPosition}`,
    '',
    '--- NEXT STEP: CONFIRM YOUR APPLICATION ---',
    'Use the secure link below to open your DormEase confirmation page.',
    'On that page you will select your intended move-in date and confirm your application.',
    '',
    `Confirmation deadline: ${deadline} (Philippine time)`,
    '',
    'CONFIRM YOUR APPLICATION:',
    confirmationUrl,
    '',
    'If the link above does not open, copy and paste it into your browser.',
    '',
    'IMPORTANT NOTES:',
    '- If you do not confirm before the deadline, your application will expire and your reserved bedspace may be released to another applicant.',
    '- Confirming your application does not automatically activate your tenant account or begin billing.',
    '- Final move-in and tenant account activation remain subject to Admin confirmation.',
    '',
    'If you have questions or need assistance, please contact the dormitory administrator.',
    '',
    'Regards,',
    'DormEase Administration',
    'DormEase Dormitory Management System',
    'This is an automated message. Please do not reply to this email.',
  ].join('\n');
  const html = [
    '<!doctype html><html lang="en"><head><meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width,initial-scale=1">',
    '<style>@media only screen and (max-width:620px){.email-shell{width:100%!important}.email-pad{padding:22px 18px!important}}</style>',
    '</head><body style="margin:0;padding:0;background:#f5f5f4;font-family:Arial,Helvetica,sans-serif;color:#292524">',
    '<table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#f5f5f4;width:100%"><tr><td align="center" style="padding:28px 12px">',
    '<table role="presentation" class="email-shell" width="600" cellspacing="0" cellpadding="0" border="0" style="width:100%;max-width:600px;background:#ffffff;border:1px solid #e7e5e4">',
    // Header bar
    '<tr><td style="background:#a71930;padding:18px 34px">',
    '<p style="margin:0;color:#ffffff;font-size:22px;font-weight:700;letter-spacing:.3px">DormEase</p>',
    '<p style="margin:4px 0 0;color:#f9b4c0;font-size:12px;letter-spacing:.5px">DORMITORY MANAGEMENT SYSTEM</p>',
    '</td></tr>',
    // Body
    '<tr><td class="email-pad" style="padding:30px 34px 32px">',
    ...(testMode ? [
      `<table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="width:100%;margin:0 0 18px;background:#fff7ed;border:1px solid #fed7aa"><tr><td style="padding:12px 14px;color:#92400e;font-size:13px;line-height:1.5"><strong>TEST EMAIL</strong><br>Redirected by the local Functions Emulator. Application reference: ${testApplicationId}. The applicant was not emailed; do not use this message to confirm the application.</td></tr></table>`,
    ] : []),
    `<p style="margin:0 0 14px;font-size:16px;line-height:1.6">Hi ${escapeHtml(cleanName)},</p>`,
    '<h1 style="margin:0 0 10px;font-size:22px;line-height:1.3;color:#a71930">🎉 Your Application Has Been Approved!</h1>',
    '<p style="margin:0 0 22px;font-size:15px;line-height:1.65;color:#57534e">Congratulations! We are pleased to inform you that your dormitory application to <strong>DormEase</strong> has been approved. Your bedspace has been reserved and is awaiting your confirmation.</p>',
    // Bedspace card
    '<table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="width:100%;margin:0 0 22px;background:#fafaf9;border:1px solid #e7e5e4;border-left:4px solid #a71930"><tr><td style="padding:16px 18px">',
    '<p style="margin:0 0 12px;font-size:11px;font-weight:700;letter-spacing:.8px;color:#a71930;text-transform:uppercase">Your Assigned Bedspace</p>',
    `<p style="margin:0 0 7px;font-size:14px;line-height:1.5"><strong>Room:</strong>&nbsp; ${escapeHtml(cleanRoom)}</p>`,
    `<p style="margin:0 0 7px;font-size:14px;line-height:1.5"><strong>Bedspace:</strong>&nbsp; Bunk ${escapeHtml(cleanBunk)}</p>`,
    `<p style="margin:0;font-size:14px;line-height:1.5"><strong>Position:</strong>&nbsp; ${escapeHtml(displayPosition)}</p>`,
    '</td></tr></table>',
    // Instructions
    '<p style="margin:0 0 16px;font-size:15px;line-height:1.65;color:#44403c">To complete your application, please confirm it and select your preferred move-in date before the deadline below.</p>',
    // Deadline banner
    `<table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="width:100%;margin:0 0 22px;background:#fff7ed;border:1px solid #fed7aa"><tr><td style="padding:13px 15px"><p style="margin:0;font-size:14px;line-height:1.5;color:#92400e"><strong>⏰ Confirmation Deadline:</strong>&nbsp; ${escapeHtml(deadline)} (Philippine time)</p><p style="margin:6px 0 0;font-size:12px;color:#b45309;line-height:1.4">If you do not confirm before this deadline, your application will expire and your bedspace may be released to another applicant.</p></td></tr></table>`,
    // CTA button
    '<table role="presentation" cellspacing="0" cellpadding="0" border="0" style="margin:0 auto 22px"><tr><td align="center" bgcolor="#a71930" style="border-radius:5px">',
    `<a href="${escapeHtml(confirmationUrl)}" style="display:inline-block;padding:14px 28px;color:#ffffff;text-decoration:none;font-size:15px;font-weight:700;letter-spacing:.3px">CONFIRM MY APPLICATION &rarr;</a>`,
    '</td></tr></table>',
    // Fallback link
    `<p style="margin:0 0 20px;font-size:12px;line-height:1.6;color:#78716c;text-align:center">If the button above doesn't work, copy and paste this link into your browser:<br><a href="${escapeHtml(confirmationUrl)}" style="color:#a71930;word-break:break-all">${escapeHtml(confirmationUrl)}</a></p>`,
    // Notes
    '<hr style="border:none;border-top:1px solid #e7e5e4;margin:0 0 18px">',
    '<p style="margin:0 0 10px;font-size:13px;line-height:1.65;color:#57534e"><strong>Important notes:</strong></p>',
    '<p style="margin:0 0 8px;font-size:13px;line-height:1.65;color:#57534e">• The confirmation page will let you select your intended move-in date within the allowed window.</p>',
    '<p style="margin:0 0 8px;font-size:13px;line-height:1.65;color:#57534e">• Confirming your application does <em>not</em> automatically activate your tenant account or begin billing. Final move-in and account activation are subject to Admin confirmation.</p>',
    '<p style="margin:0 0 18px;font-size:13px;line-height:1.65;color:#57534e">• If you have questions or need assistance, please contact the dormitory administrator.</p>',
    // Signature
    '<p style="margin:0 0 4px;font-size:13px;line-height:1.6;color:#57534e">Regards,</p>',
    '<p style="margin:0;font-size:13px;line-height:1.6;color:#292524"><strong>DormEase Administration</strong></p>',
    '</td></tr>',
    // Footer
    '<tr><td style="background:#f5f5f4;padding:14px 34px;border-top:1px solid #e7e5e4">',
    '<p style="margin:0;font-size:11px;line-height:1.6;color:#a8a29e;text-align:center">This is an automated message from DormEase Dormitory Management System. Please do not reply to this email.</p>',
    '</td></tr>',
    '</table></td></tr></table></body></html>',
  ].join('');
  return {
    to: email.trim().toLowerCase(),
    subject: `${testMode ? '[TEST] ' : ''}Your DormEase Application Has Been Approved!`,
    text,
    html,
  };
}

/** Provider-neutral boundary; no delivery is claimed without an adapter result. */
async function deliverGuestApplicationConfirmationEmail({ sendEmail, ...invitation }) {
  if (typeof sendEmail !== 'function') {
    const error = new Error('Guest application email provider is not configured.');
    error.code = 'email-provider-not-configured';
    throw error;
  }
  const message = buildGuestApplicationConfirmationEmail(invitation);
  const result = await sendEmail(message);
  if (!result || result.accepted !== true) {
    const error = new Error('Guest application invitation email was not accepted for delivery.');
    error.code = 'email-delivery-failed';
    throw error;
  }
  return { sent: true };
}

function encryptionKeyFromSecret(value) {
  if (typeof value !== 'string' || !value.trim()) return null;
  let key;
  try {
    key = Buffer.from(value.trim(), 'base64');
  } catch (_) {
    return null;
  }
  return key.length === 32 ? key : null;
}

function encryptConfirmationToken(token, secret) {
  const key = encryptionKeyFromSecret(secret);
  if (!key) {
    throw guestEmailError(
      'Confirmation token encryption key is invalid.',
      'guest-token-encryption-invalid',
      'token_encryption_key_invalid',
    );
  }
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const ciphertext = Buffer.concat([cipher.update(token, 'utf8'), cipher.final()]);
  return [iv, cipher.getAuthTag(), ciphertext].map((part) => part.toString('base64url')).join('.');
}

function decryptConfirmationToken(value, secret) {
  const key = encryptionKeyFromSecret(secret);
  if (!key || typeof value !== 'string') return null;
  const [encodedIv, encodedTag, encodedCiphertext, extra] = value.split('.');
  if (!encodedIv || !encodedTag || !encodedCiphertext || extra != null) return null;
  try {
    const decipher = crypto.createDecipheriv('aes-256-gcm', key, Buffer.from(encodedIv, 'base64url'));
    decipher.setAuthTag(Buffer.from(encodedTag, 'base64url'));
    const token = Buffer.concat([
      decipher.update(Buffer.from(encodedCiphertext, 'base64url')),
      decipher.final(),
    ]).toString('utf8');
    return /^[A-Za-z0-9_-]{43}$/.test(token) ? token : null;
  } catch (_) {
    return null;
  }
}

async function sendWithResend({ apiKey, from, message, fetchImpl = fetch, idempotencyKey }) {
  if (typeof apiKey !== 'string' || !apiKey.trim() ||
      typeof from !== 'string' || !from.trim()) {
    const error = new Error('Guest application email provider is not configured.');
    error.code = 'email-provider-not-configured';
    throw error;
  }
  let response;
  try {
    response = await fetchImpl('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': idempotencyKey,
      },
      body: JSON.stringify({ from, ...message }),
      signal: AbortSignal.timeout(15000),
    });
  } catch (_) {
    const error = new Error('Guest application invitation delivery could not be confirmed.');
    error.code = 'email-delivery-unknown';
    throw error;
  }
  if (!response.ok) {
    const error = guestEmailError(
      'Guest application invitation delivery failed.',
      response.status >= 500
      ? 'email-delivery-unknown'
      : 'email-delivery-failed',
    );
    error.providerStatus = response.status;
    throw error;
  }
  return { accepted: true };
}

/** Gmail SMTP is strictly limited to explicit local Functions Emulator runs. */
function resolveGuestEmailTransport({ runningInEmulator, localTransport }) {
  if (runningInEmulator === true &&
      typeof localTransport === 'string' &&
      localTransport.trim().toLowerCase() === 'gmail_smtp') {
    return 'gmail_smtp';
  }
  return 'resend';
}

function isGuestEmailProviderConfigured({
  transport,
  baseUrl,
  resendApiKey,
  resendFrom,
  gmailUser,
  gmailAppPassword,
  allowLanDemoBaseUrl = false,
}) {
  const baseUrlOk = allowLanDemoBaseUrl
    ? isLanDemoConfirmationBaseUrl(baseUrl)
    : isApplicantReachableConfirmationBaseUrl(baseUrl);
  if (!baseUrlOk) return false;
  if (transport === 'gmail_smtp') {
    return typeof gmailUser === 'string' && Boolean(gmailUser.trim()) &&
      typeof gmailAppPassword === 'string' && Boolean(gmailAppPassword.trim());
  }
  return typeof resendApiKey === 'string' && Boolean(resendApiKey.trim()) &&
    typeof resendFrom === 'string' && Boolean(resendFrom.trim());
}

/** Maps Nodemailer/Gmail SMTP errors to safe non-secret categories. */
function classifyGmailSmtpError(error) {
  const code = typeof error?.code === 'string' ? error.code.toUpperCase() : '';
  const responseCode = Number(error?.responseCode);
  if (code === 'EAUTH' || responseCode === 534 || responseCode === 535) {
    return guestEmailError(
      'Gmail SMTP authentication failed. Check GMAIL_SMTP_USER and GMAIL_SMTP_APP_PASSWORD.',
      'email-delivery-failed',
      'gmail_auth_failed',
    );
  }
  if (code === 'EENVELOPE' ||
      (Number.isInteger(responseCode) && responseCode >= 550 && responseCode < 560)) {
    return guestEmailError(
      'Gmail SMTP rejected the recipient address.',
      'email-delivery-failed',
      'gmail_recipient_rejected',
    );
  }
  if (['ECONNECTION', 'ETIMEDOUT', 'ESOCKET', 'ENOTFOUND', 'ECONNREFUSED', 'ECONNRESET', 'EAI_AGAIN']
      .includes(code)) {
    return guestEmailError(
      'Gmail SMTP connection failed. Delivery could not be confirmed.',
      'email-delivery-unknown',
      'gmail_connection_failed',
    );
  }
  return guestEmailError(
    'Gmail SMTP delivery failed.',
    'email-delivery-failed',
    'gmail_smtp_failed',
  );
}

async function sendWithGmailSmtp({ user, appPassword, message, createTransport }) {
  const trimmedUser = typeof user === 'string' ? user.trim() : '';
  const trimmedPass = typeof appPassword === 'string' ? appPassword.trim() : '';
  if (!trimmedUser || !trimmedPass) {
    throw guestEmailError(
      'Gmail SMTP credentials are not configured.',
      'email-provider-not-configured',
      'provider_not_configured',
    );
  }
  const transportFactory = typeof createTransport === 'function'
    ? createTransport
    : require('nodemailer').createTransport;
  const transporter = transportFactory({
    host: 'smtp.gmail.com',
    port: 465,
    secure: true,
    auth: {
      user: trimmedUser,
      pass: trimmedPass,
    },
    connectionTimeout: 15000,
    greetingTimeout: 15000,
    socketTimeout: 15000,
  });
  try {
    await transporter.sendMail({
      from: `DormEase <${trimmedUser}>`,
      to: message.to,
      subject: message.subject,
      text: message.text,
      html: message.html,
    });
  } catch (error) {
    throw classifyGmailSmtpError(error);
  }
  return { accepted: true };
}

module.exports = {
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
};
