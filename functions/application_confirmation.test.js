'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  CONFIRMATION_WINDOW_MS,
  confirmationDeadlineMillis,
  createConfirmationToken,
  hashConfirmationToken,
  confirmationTokenMatches,
  isConfirmationDeadlineExpired,
  manilaCalendarDate,
  addCalendarDays,
  isWithinSevenDayMoveInWindow,
} = require('./application_confirmation');

test('confirmation deadline is exactly seven days after the server approval instant', () => {
  const approvedAt = 1_800_000_000_000;
  assert.equal(confirmationDeadlineMillis(approvedAt), approvedAt + 7 * 24 * 60 * 60 * 1000);
  assert.equal(CONFIRMATION_WINDOW_MS, 7 * 24 * 60 * 60 * 1000);
  assert.throws(() => confirmationDeadlineMillis(NaN), /Approval time/);
});

test('confirmation links use unguessable tokens stored as one-way hashes', () => {
  const token = createConfirmationToken();
  assert.match(token, /^[A-Za-z0-9_-]{43}$/);
  const hash = hashConfirmationToken(token);
  assert.match(hash, /^[a-f0-9]{64}$/);
  assert.equal(confirmationTokenMatches(token, hash), true);
  assert.equal(confirmationTokenMatches(createConfirmationToken(), hash), false);
  assert.equal(confirmationTokenMatches('invalid', hash), false);
  assert.equal(hashConfirmationToken('invalid'), null);
});

test('confirmation deadline expires at the deadline, not before it', () => {
  assert.equal(isConfirmationDeadlineExpired(2000, 1999), false);
  assert.equal(isConfirmationDeadlineExpired(2000, 2000), true);
  assert.equal(isConfirmationDeadlineExpired(null, 2000), false);
});

test('seven-calendar-day move-in window is anchored to approval date in Manila', () => {
  const justBeforeManilaMidnight = Date.parse('2026-11-26T15:59:59.999Z');
  const atManilaMidnight = Date.parse('2026-11-26T16:00:00.000Z');
  assert.equal(manilaCalendarDate(justBeforeManilaMidnight), '2026-11-26');
  assert.equal(manilaCalendarDate(atManilaMidnight), '2026-11-27');
  assert.equal(addCalendarDays('2026-11-27', 7), '2026-12-04');
  assert.equal(isWithinSevenDayMoveInWindow('2026-12-04', atManilaMidnight), true);
  assert.equal(isWithinSevenDayMoveInWindow('2026-12-05', atManilaMidnight), false);
  assert.equal(isWithinSevenDayMoveInWindow('2026-11-26', atManilaMidnight), false);
  assert.equal(isWithinSevenDayMoveInWindow('2026-02-30', atManilaMidnight), false);
});
