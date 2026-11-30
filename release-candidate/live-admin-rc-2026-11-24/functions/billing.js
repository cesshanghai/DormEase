'use strict';

const LATE_FEE_PER_WEEK = 50;
const BILLING_TIME_ZONE = 'Asia/Manila';

function dateParts(value) {
  const date = value instanceof Date ? value : value?.toDate?.() ?? new Date(value);
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) {
    throw new TypeError('A valid due date and calculation date are required.');
  }
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: BILLING_TIME_ZONE,
    year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map(({ type, value: part }) => [type, part]));
  return { year: Number(values.year), month: Number(values.month), day: Number(values.day) };
}

function calendarOrdinal(parts) {
  return Math.floor(Date.UTC(parts.year, parts.month - 1, parts.day) / 86400000);
}

function calculateLateFee(dueDate, now = new Date(), { baseRent, rentPaid = 0 } = {}) {
  const overdueDays = Math.max(0, calendarOrdinal(dateParts(now)) - calendarOrdinal(dateParts(dueDate)));
  if (Number.isFinite(baseRent) && Number(rentPaid) >= Number(baseRent)) {
    return { overdueDays, gracePeriod: overdueDays > 0 && overdueDays <= 7, completedWeeks: 0, lateFee: 0 };
  }
  // Days 1–7 after the due date are the grace period. The first ₱50 is
  // charged on day 8, then every seven additional calendar days.
  const completedWeeks = overdueDays < 8 ? 0 : Math.floor((overdueDays - 1) / 7);
  return {
    overdueDays,
    gracePeriod: overdueDays > 0 && overdueDays <= 7,
    completedWeeks,
    lateFee: completedWeeks * LATE_FEE_PER_WEEK,
  };
}

function billRentPaid(bill) {
  if (Number.isFinite(Number(bill.rentPaid))) return Math.max(0, Number(bill.rentPaid));
  return bill.status === 'paid' ? Math.max(0, Number(bill.amount || 0)) : 0;
}

function billLateFeePaid(bill) {
  if (Number.isFinite(Number(bill.lateFeePaid))) return Math.max(0, Number(bill.lateFeePaid));
  return bill.status === 'paid' ? Math.max(0, Number(bill.lateFee || 0)) : 0;
}

function outstandingBalance({ amount, lateFee = 0, status, rentPaid, lateFeePaid }) {
  if (status === 'paid') return 0;
  return Math.max(0, Number(amount || 0) - Number(rentPaid || 0))
    + Math.max(0, Number(lateFee || 0) - Number(lateFeePaid || 0));
}

function paymentAllocation(bill, amount, now = new Date()) {
  const rent = Number(bill.amount);
  const previousRentPaid = billRentPaid(bill);
  const previousFeePaid = billLateFeePaid(bill);
  if (!Number.isFinite(rent) || rent <= 0 || !Number.isFinite(amount) || amount <= 0) {
    throw new TypeError('Bill rent and payment amount must be valid positive amounts.');
  }
  const accrued = previousRentPaid >= rent
    ? Number(bill.lateFee || 0)
    : calculateLateFee(bill.dueDate, now, { baseRent: rent, rentPaid: previousRentPaid }).lateFee;
  const rentOutstanding = Math.max(0, rent - previousRentPaid);
  const feeOutstanding = Math.max(0, accrued - previousFeePaid);
  const balanceCents = Math.round((rentOutstanding + feeOutstanding) * 100);
  const amountCents = Math.round(amount * 100);
  if (amountCents > balanceCents) throw new RangeError('Payment exceeds the outstanding balance.');
  const rentAmountCents = Math.min(amountCents, Math.round(rentOutstanding * 100));
  const lateFeeAmountCents = amountCents - rentAmountCents;
  const rentAmount = rentAmountCents / 100;
  const lateFeeAmount = lateFeeAmountCents / 100;
  return {
    rentAmount,
    lateFeeAmount,
    rentPaid: previousRentPaid + rentAmount,
    lateFeePaid: previousFeePaid + lateFeeAmount,
    lateFee: accrued,
    overdueDays: calculateLateFee(bill.dueDate, now).overdueDays,
    outstanding: Math.max(0, (balanceCents - amountCents) / 100),
  };
}

module.exports = {
  BILLING_TIME_ZONE,
  LATE_FEE_PER_WEEK,
  calculateLateFee,
  billLateFeePaid,
  billRentPaid,
  outstandingBalance,
  paymentAllocation,
};
