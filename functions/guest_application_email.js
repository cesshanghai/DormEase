'use strict';

const crypto = require('crypto');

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
}) {
  const required = [email, applicantName, roomNumber, confirmationUrl];
  if (required.some((value) => typeof value !== 'string' || !value.trim()) ||
      !Number.isSafeInteger(confirmationDeadlineMillis)) {
    throw new Error('Guest application invitation information is incomplete.');
  }
  const url = new URL(confirmationUrl);
  if (url.protocol !== 'https:' &&
      !(url.protocol === 'http:' && ['localhost', '127.0.0.1'].includes(url.hostname))) {
    throw new Error('Guest application confirmation link must use HTTPS.');
  }
  const deadline = new Intl.DateTimeFormat('en-PH', {
    timeZone: 'Asia/Manila', dateStyle: 'medium', timeStyle: 'short',
  }).format(new Date(confirmationDeadlineMillis));
  const cleanName = applicantFirstName?.trim() || applicantName.trim().split(/\s+/)[0];
  const cleanRoom = roomNumber.trim();
  const cleanBunk = String(bunkNumber ?? '').trim();
  const cleanPosition = String(position ?? '').trim();
  if (!cleanBunk) throw new Error('Guest application bedspace information is incomplete.');
  const displayPosition = cleanPosition
    ? `${cleanPosition[0].toUpperCase()}${cleanPosition.slice(1).toLowerCase()}`
    : 'Not provided';
  const escapeHtml = (value) => value.replace(/[&<>"']/g, (character) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character]);
  const text = [
    `Hi ${cleanName},`,
    '',
    'Good news! Your application to DormEase has been approved.',
    '',
    'YOUR ASSIGNED BEDSPACE',
    `Room: ${cleanRoom}`,
    `Bedspace: Bunk ${cleanBunk}`,
    `Position: ${displayPosition}`,
    '',
    'Please confirm your application and select your intended move-in date before the confirmation deadline.',
    `Confirmation deadline: ${deadline} (Philippine time).`,
    '',
    'The secure confirmation link opens your DormEase application page, where you can select your intended move-in date and confirm your application.',
    'If you do not confirm before the deadline, your application expires and the claimed bedspace may be released.',
    'Confirming your application does not automatically activate your tenant account or begin billing. Final move-in and tenant activation remain subject to Admin confirmation.',
    'If you have questions, please contact the dormitory administrator.',
    '',
    'Regards,',
    'DormEase Administration',
    'DormEase Dormitory Management System',
    '',
    'Confirm your application:',
    confirmationUrl,
  ].join('\n');
  const html = [
    '<!doctype html><html lang="en"><head><meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width,initial-scale=1">',
    '<style>@media only screen and (max-width:620px){.email-shell{width:100%!important}.email-pad{padding:22px 18px!important}}</style>',
    '</head><body style="margin:0;padding:0;background:#f5f5f4;font-family:Arial,Helvetica,sans-serif;color:#292524">',
    '<table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="background:#f5f5f4;width:100%"><tr><td align="center" style="padding:28px 12px">',
    '<table role="presentation" class="email-shell" width="600" cellspacing="0" cellpadding="0" border="0" style="width:100%;max-width:600px;background:#ffffff;border:1px solid #e7e5e4">',
    '<tr><td class="email-pad" style="padding:30px 34px 32px">',
    '<p style="margin:0 0 22px;color:#a71930;font-size:20px;font-weight:700;letter-spacing:.2px">DormEase</p>',
    `<p style="margin:0 0 14px;font-size:16px;line-height:1.6">Hi ${escapeHtml(cleanName)},</p>`,
    '<h1 style="margin:0 0 12px;font-size:23px;line-height:1.3;color:#292524">Your application has been approved</h1>',
    '<p style="margin:0 0 22px;font-size:15px;line-height:1.65;color:#57534e">Good news! We are pleased to inform you that your dormitory application to DormEase has been approved and your assigned bedspace is ready.</p>',
    '<table role="presentation" width="100%" cellspacing="0" cellpadding="0" border="0" style="width:100%;margin:0 0 22px;background:#fafaf9;border:1px solid #e7e5e4"><tr><td style="padding:16px 18px">',
    '<p style="margin:0 0 12px;font-size:12px;font-weight:700;letter-spacing:.7px;color:#57534e">YOUR ASSIGNED BEDSPACE</p>',
    `<p style="margin:0 0 7px;font-size:14px;line-height:1.5"><strong>Room:</strong> ${escapeHtml(cleanRoom)}</p>`,
    `<p style="margin:0 0 7px;font-size:14px;line-height:1.5"><strong>Bedspace:</strong> Bunk ${escapeHtml(cleanBunk)}</p>`,
    `<p style="margin:0;font-size:14px;line-height:1.5"><strong>Position:</strong> ${escapeHtml(displayPosition)}</p>`,
    '</td></tr></table>',
    '<p style="margin:0 0 16px;font-size:15px;line-height:1.65;color:#44403c">Please confirm your application and select your intended move-in date before the deadline below.</p>',
    `<p style="margin:0 0 22px;padding:13px 15px;background:#fff7ed;border-left:3px solid #b45309;font-size:14px;line-height:1.5"><strong>Confirmation deadline:</strong> ${escapeHtml(deadline)} (Philippine time)</p>`,
    '<table role="presentation" cellspacing="0" cellpadding="0" border="0" style="margin:0 auto 22px"><tr><td align="center" bgcolor="#b4233a" style="border-radius:4px">',
    `<a href="${escapeHtml(confirmationUrl)}" style="display:inline-block;padding:13px 22px;color:#ffffff;text-decoration:none;font-size:15px;font-weight:700">CONFIRM MY APPLICATION</a>`,
    '</td></tr></table>',
    '<p style="margin:0 0 14px;font-size:13px;line-height:1.65;color:#57534e">The button opens your DormEase application confirmation page, where you can select your intended move-in date and confirm your application.</p>',
    '<p style="margin:0 0 14px;font-size:13px;line-height:1.65;color:#57534e">If you do not confirm before the deadline, your application expires and the claimed bedspace may be released.</p>',
    '<p style="margin:0 0 22px;font-size:13px;line-height:1.65;color:#57534e">Confirming your application does not automatically activate your tenant account or begin billing. Final move-in and tenant activation remain subject to Admin confirmation.</p>',
    '<p style="margin:0 0 18px;font-size:13px;line-height:1.65;color:#57534e">If you have questions, please contact the dormitory administrator.</p>',
    '<p style="margin:0;font-size:13px;line-height:1.6;color:#57534e">Regards,<br><strong style="color:#292524">DormEase Administration</strong><br>DormEase Dormitory Management System</p>',
    '</td></tr></table></td></tr></table></body></html>',
  ].join('');
  return {
    to: email.trim().toLowerCase(),
    subject: 'Your DormEase Application Has Been Approved!',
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
  if (!key) throw new Error('Confirmation token encryption is not configured.');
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
    const error = new Error('Guest application invitation delivery failed.');
    error.code = response.status >= 500
      ? 'email-delivery-unknown'
      : 'email-delivery-failed';
    throw error;
  }
  return { accepted: true };
}

module.exports = {
  buildGuestApplicationConfirmationEmail,
  deliverGuestApplicationConfirmationEmail,
  encryptConfirmationToken,
  decryptConfirmationToken,
  sendWithResend,
};
