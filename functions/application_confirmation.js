'use strict';

const crypto = require('crypto');

const CONFIRMATION_WINDOW_MS = 7 * 24 * 60 * 60 * 1000;

function confirmationDeadlineMillis(approvedAtMillis) {
  if (!Number.isSafeInteger(approvedAtMillis) || approvedAtMillis < 0) {
    throw new Error('Approval time is invalid.');
  }
  return approvedAtMillis + CONFIRMATION_WINDOW_MS;
}

function createConfirmationToken() {
  return crypto.randomBytes(32).toString('base64url');
}

function hashConfirmationToken(token) {
  if (typeof token !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(token)) {
    return null;
  }
  return crypto.createHash('sha256').update(token).digest('hex');
}

function confirmationTokenMatches(token, storedHash) {
  const candidate = hashConfirmationToken(token);
  if (!candidate || typeof storedHash !== 'string' || !/^[a-f0-9]{64}$/.test(storedHash)) {
    return false;
  }
  return crypto.timingSafeEqual(Buffer.from(candidate, 'hex'), Buffer.from(storedHash, 'hex'));
}

function isConfirmationDeadlineExpired(deadlineMillis, nowMillis = Date.now()) {
  return Number.isSafeInteger(deadlineMillis) && deadlineMillis <= nowMillis;
}

function manilaCalendarDate(nowMillis = Date.now()) {
  if (!Number.isSafeInteger(nowMillis)) throw new Error('Server time is invalid.');
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(new Date(nowMillis));
  const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  return `${values.year}-${values.month}-${values.day}`;
}

function addCalendarDays(dateOnly, days) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dateOnly) || !Number.isInteger(days)) return null;
  const [year, month, day] = dateOnly.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day + days));
  if (dateOnlyParts(year, month, day) !== dateOnly) return null;
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, '0')}-${String(date.getUTCDate()).padStart(2, '0')}`;
}

function dateOnlyParts(year, month, day) {
  const date = new Date(Date.UTC(year, month - 1, day));
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, '0')}-${String(date.getUTCDate()).padStart(2, '0')}`;
}

/** Seven calendar days from the Admin approval date in Asia/Manila. */
function isWithinSevenDayMoveInWindow(dateOnly, approvalMillis) {
  if (typeof dateOnly !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(dateOnly)) return false;
  const [year, month, day] = dateOnly.split('-').map(Number);
  if (dateOnlyParts(year, month, day) !== dateOnly) return false;
  const firstDate = manilaCalendarDate(approvalMillis);
  const lastDate = addCalendarDays(firstDate, 7);
  return lastDate != null && dateOnly >= firstDate && dateOnly <= lastDate;
}

module.exports = {
  CONFIRMATION_WINDOW_MS,
  confirmationDeadlineMillis,
  createConfirmationToken,
  hashConfirmationToken,
  confirmationTokenMatches,
  isConfirmationDeadlineExpired,
  manilaCalendarDate,
  addCalendarDays,
  isWithinSevenDayMoveInWindow,
};
