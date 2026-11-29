'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  normalizeEmail,
  normalizePhilippineMobile,
  isValidNotFutureDateOnly,
  isAllowedGuestMoveInDate,
  guestApplicationDocumentId,
  isKnownOrUnchangedLegacyValue,
} = require('./input_validation');

test('email validation accepts ordinary addresses and normalizes case/space', () => {
  assert.equal(normalizeEmail(' Person.Name+qa@Example.test '), 'person.name+qa@example.test');
});

test('email validation rejects malformed or incomplete addresses', () => {
  for (const value of ['bad', 'x@localhost', '.x@example.test', 'x..y@example.test', 'x@example..test', 'x@-bad.test']) {
    assert.equal(normalizeEmail(value), null, value);
  }
});

test('PH mobile formats normalize to the same canonical number', () => {
  for (const value of ['09171234567', '9171234567', '+639171234567', '639171234567', '0917 123 4567']) {
    assert.equal(normalizePhilippineMobile(value), '+639171234567', value);
  }
});

test('PH mobile rejects arbitrary lengths, landlines, and alphabetic input', () => {
  for (const value of ['0912345678', '091234567890', '02420948092', '09ABC456789', '1234567890']) {
    assert.equal(normalizePhilippineMobile(value), null, value);
  }
});

test('Guest move-in policy accepts dates before and after today within tenant range', () => {
  assert.equal(isAllowedGuestMoveInDate('2024-06-01T00:00:00.000Z'), true);
  assert.equal(isAllowedGuestMoveInDate('2040-01-01T00:00:00.000Z'), true);
  assert.equal(isAllowedGuestMoveInDate('2019-12-31T23:59:59.999Z'), false);
  assert.equal(isAllowedGuestMoveInDate('2040-01-02T00:00:00.000Z'), false);
  assert.equal(isAllowedGuestMoveInDate('not-a-date'), false);
});

test('date-only birth validation uses the Manila calendar day and rejects invalid dates', () => {
  const beforeManilaMidnight = new Date('2026-11-25T15:59:59.000Z');
  const atManilaMidnight = new Date('2026-11-25T16:00:00.000Z');
  assert.equal(isValidNotFutureDateOnly('2026-11-26', beforeManilaMidnight), false);
  assert.equal(isValidNotFutureDateOnly('2026-11-26', atManilaMidnight), true);
  assert.equal(isValidNotFutureDateOnly('2000-02-29', atManilaMidnight), true);
  assert.equal(isValidNotFutureDateOnly('2025-02-29', atManilaMidnight), false);
  assert.equal(isValidNotFutureDateOnly('2026-2-6', atManilaMidnight), false);
});

test('Guest Application idempotency IDs are deterministic, opaque, and validated', () => {
  const requestId = 'a'.repeat(64);
  const first = guestApplicationDocumentId(requestId);
  assert.match(first, /^[a-f0-9]{64}$/);
  assert.equal(guestApplicationDocumentId(requestId), first);
  assert.notEqual(guestApplicationDocumentId('b'.repeat(64)), first);
  for (const invalid of ['', 'short', '../' + 'a'.repeat(64), 'a'.repeat(129), null]) {
    assert.equal(guestApplicationDocumentId(invalid), null);
  }
});

test('tenant edits may preserve, but cannot introduce, legacy relationship values', () => {
  const known = new Set(['Mother', 'Father', 'Guardian', 'Other', '']);
  assert.equal(isKnownOrUnchangedLegacyValue('Guardian', 'Guardian', known), true);
  assert.equal(isKnownOrUnchangedLegacyValue('Aunt', 'Aunt', known), true);
  assert.equal(isKnownOrUnchangedLegacyValue(' Aunt ', 'Aunt', known), true);
  assert.equal(isKnownOrUnchangedLegacyValue('Aunt', 'Uncle', known), false);
  assert.equal(isKnownOrUnchangedLegacyValue('Uncle', '', known), false);
});
