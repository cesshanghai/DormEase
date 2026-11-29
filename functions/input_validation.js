'use strict';

const crypto = require('crypto');

function normalizeEmail(value) {
  if (typeof value !== 'string') return null;
  const email = value.trim().toLowerCase();
  const [local, domain, ...extra] = email.split('@');
  const valid = extra.length === 0 && local && domain &&
    !local.startsWith('.') && !local.endsWith('.') &&
    !local.includes('..') && !domain.includes('..') && email.length <= 254 &&
    /^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/i.test(email);
  return valid ? email : null;
}

function normalizePhilippineMobile(value) {
  if (typeof value !== 'string') return null;
  const input = value.trim();
  if (!/^\+?[0-9\s()-]+$/.test(input)) return null;
  const compact = input.replace(/[\s()-]/g, '');
  if (/^09\d{9}$/.test(compact)) return `+63${compact.slice(1)}`;
  if (/^9\d{9}$/.test(compact)) return `+63${compact}`;
  if (/^639\d{9}$/.test(compact)) return `+${compact}`;
  if (/^\+639\d{9}$/.test(compact)) return compact;
  return null;
}

function isAllowedGuestMoveInDate(value) {
  const date = new Date(value);
  return Number.isFinite(date.getTime()) &&
    date >= new Date('2020-01-01T00:00:00.000Z') &&
    date <= new Date('2040-01-01T23:59:59.999Z');
}

function isValidNotFutureDateOnly(value, now = new Date()) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const parsed = new Date(`${value}T00:00:00.000Z`);
  if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) {
    return false;
  }
  const parts = new Intl.DateTimeFormat('en', {
    timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(now instanceof Date ? now : new Date(now));
  const currentDate = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  const todayInManila = `${currentDate.year}-${currentDate.month}-${currentDate.day}`;
  return value <= todayInManila;
}

function guestApplicationDocumentId(submissionId) {
  if (typeof submissionId !== 'string' ||
      !/^[A-Za-z0-9_-]{32,128}$/.test(submissionId)) return null;
  return crypto.createHash('sha256').update(submissionId).digest('hex');
}

function isKnownOrUnchangedLegacyValue(value, currentValue, allowedValues) {
  if (allowedValues.has(value)) return true;
  return typeof value === 'string' && typeof currentValue === 'string' &&
    value.trim().length > 0 && value.trim() === currentValue.trim();
}

module.exports = {
  normalizeEmail,
  normalizePhilippineMobile,
  isAllowedGuestMoveInDate,
  isValidNotFutureDateOnly,
  guestApplicationDocumentId,
  isKnownOrUnchangedLegacyValue,
};
