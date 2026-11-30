'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { calculateLateFee, outstandingBalance, paymentAllocation } = require('./billing');

// ISO local calendar day as interpreted in Manila (UTC+8).
const manilaDay = (iso) => new Date(`${iso}T04:00:00.000Z`);

test('late fee charges only completed overdue weeks in Manila calendar time', () => {
  const due = manilaDay('2026-01-01');
  for (const [days, fee] of [[-1, 0], [0, 0], [1, 0], [6, 0], [7, 0], [8, 50], [14, 50], [15, 100], [21, 100], [22, 150], [28, 150], [29, 200], [36, 250]]) {
    const now = new Date(due.getTime() + days * 86400000);
    assert.equal(calculateLateFee(due, now).lateFee, fee, `${days} days overdue`);
    assert.equal(calculateLateFee(due, now).overdueDays, Math.max(0, days));
  }
});

test('Manila midnight boundaries do not move a bill across overdue weeks', () => {
  const due = new Date('2026-01-01T00:00:00+08:00');
  const endOfGrace = new Date('2026-01-08T23:59:59+08:00');
  const firstPenaltyDay = new Date('2026-01-09T00:00:00+08:00');
  assert.equal(calculateLateFee(due, endOfGrace).lateFee, 0);
  assert.equal(calculateLateFee(due, firstPenaltyDay).lateFee, 50);
  assert.equal(calculateLateFee(due, new Date('2026-01-16T00:00:00+08:00')).lateFee, 100);
});

test('grace and penalty boundaries cross month and year changes', () => {
  const due = new Date('2025-12-28T00:00:00+08:00');
  assert.equal(calculateLateFee(due, new Date('2026-01-04T23:59:59+08:00')).lateFee, 0);
  assert.equal(calculateLateFee(due, new Date('2026-01-05T00:00:00+08:00')).lateFee, 50);
  assert.equal(calculateLateFee(due, new Date('2026-01-12T00:00:00+08:00')).lateFee, 100);
});

test('different bills accrue independently from their own due dates', () => {
  const now = manilaDay('2026-11-22');
  assert.equal(calculateLateFee(manilaDay('2026-11-15'), now).lateFee, 0);
  assert.equal(calculateLateFee(manilaDay('2026-11-14'), now).lateFee, 50);
  assert.equal(calculateLateFee(manilaDay('2026-11-06'), now).lateFee, 100);
});

test('calculation is deterministic and balances do not accrue twice', () => {
  const due = manilaDay('2026-01-01');
  const now = manilaDay('2026-01-15');
  const first = calculateLateFee(due, now);
  const second = calculateLateFee(due, now);
  assert.deepEqual(second, first);
  assert.equal(first.lateFee, 50);
  assert.equal(outstandingBalance({ amount: 1000, lateFee: first.lateFee, status: 'pending' }), 1050);
  assert.equal(outstandingBalance({ amount: 1000, lateFee: first.lateFee, status: 'paid' }), 0);
});

test('payments allocate to base rent first, then late fees, and reject overpayment', () => {
  const bill = {
    amount: 1500, rentPaid: 1000, lateFee: 100, lateFeePaid: 0,
    status: 'partially_paid', dueDate: manilaDay('2026-01-01'),
  };
  const allocation = paymentAllocation(bill, 550, manilaDay('2026-01-20'));
  assert.equal(allocation.rentAmount, 500);
  assert.equal(allocation.lateFeeAmount, 50);
  assert.equal(allocation.rentPaid, 1500);
  assert.equal(allocation.lateFeePaid, 50);
  assert.equal(allocation.lateFee, 100);
  assert.equal(allocation.outstanding, 50);
  assert.throws(() => paymentAllocation(bill, 601, manilaDay('2026-01-20')), RangeError);
});

test('fully paid base rent stops future fee accrual and retains accrued fees', () => {
  const due = manilaDay('2026-01-01');
  assert.equal(calculateLateFee(due, manilaDay('2026-02-01'), {
    baseRent: 1500, rentPaid: 1500,
  }).lateFee, 0);
  const allocation = paymentAllocation({
    amount: 1500, rentPaid: 1500, lateFee: 100, lateFeePaid: 25,
    status: 'partially_paid', dueDate: due,
  }, 75, manilaDay('2026-02-01'));
  assert.equal(allocation.lateFee, 100);
  assert.equal(allocation.lateFeePaid, 100);
  assert.equal(allocation.outstanding, 0);
});
