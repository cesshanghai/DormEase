'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  billStatusForProcessing,
  calculateLateFee,
  expectedProofMatches,
  outstandingBalance,
  paymentAllocation,
  proofSubmittedAtMillis,
  rejectedProofRetryMatches,
  verifiedProofMatches,
} = require('./billing');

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

test('legacy missing bill status is pending while malformed statuses fail closed', () => {
  assert.equal(billStatusForProcessing({ amount: 1000 }), 'pending');
  assert.equal(billStatusForProcessing({ status: 'pending' }), 'pending');
  assert.equal(billStatusForProcessing({ status: 'partially_paid' }), 'partially_paid');
  assert.equal(billStatusForProcessing({ status: 'paid' }), 'paid');
  assert.equal(billStatusForProcessing({ status: null }), null);
  assert.equal(billStatusForProcessing({ status: 'overdue' }), null);
});

test('Admin proof action is bound to the exact submitted proof version', () => {
  const submittedAt = new Date('2026-11-24T01:02:03.456Z');
  const bill = {
    proofUrl: 'https://res.cloudinary.com/demo/proof.jpg',
    proofAmount: 125.5,
    proofSubmittedAt: { toDate: () => submittedAt },
  };
  const expected = {
    url: bill.proofUrl,
    amount: 125.5,
    submittedAtMillis: submittedAt.getTime(),
  };
  assert.equal(proofSubmittedAtMillis(bill.proofSubmittedAt), expected.submittedAtMillis);
  assert.equal(proofSubmittedAtMillis(submittedAt.toISOString()), expected.submittedAtMillis);
  assert.equal(expectedProofMatches(bill, expected), true);
  assert.equal(expectedProofMatches(bill, { ...expected, url: 'different-proof' }), false);
  assert.equal(expectedProofMatches(bill, { ...expected, amount: 125.51 }), false);
  assert.equal(expectedProofMatches(bill, { ...expected, submittedAtMillis: expected.submittedAtMillis + 1 }), false);
});

test('verification retry only matches the payment persisted for that proof', () => {
  const payment = {
    method: 'GCash',
    amount: 125.5,
    receiptUrl: 'https://res.cloudinary.com/demo/proof.jpg',
  };
  assert.equal(verifiedProofMatches(payment, { amount: 125.5, url: payment.receiptUrl }), true);
  assert.equal(verifiedProofMatches(payment, { amount: 125.51, url: payment.receiptUrl }), false);
  assert.equal(verifiedProofMatches({ ...payment, method: 'Cash' }, { amount: 125.5 }), false);
});

test('rejection retry is idempotent only for the same rejected proof and reason', () => {
  const submittedAt = new Date('2026-11-24T01:02:03.456Z');
  const bill = {
    hasProof: false,
    proofSubmittedAt: { toDate: () => submittedAt },
    rejectionReason: 'Receipt is unreadable.',
  };
  const expected = { submittedAtMillis: submittedAt.getTime() };
  assert.equal(rejectedProofRetryMatches(bill, 'Receipt is unreadable.', expected), true);
  assert.equal(rejectedProofRetryMatches(bill, 'Different reason.', expected), false);
  assert.equal(rejectedProofRetryMatches({ ...bill, hasProof: true }, 'Receipt is unreadable.', expected), false);
  assert.equal(rejectedProofRetryMatches(bill, 'Receipt is unreadable.', {}), false);
});
