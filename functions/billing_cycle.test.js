'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  billingCycleForDate,
  billingCycleForMonth,
  isEligibleForCalendarBill,
} = require('./billing_cycle');

const manilaDate = (value) => new Date(`${value}T04:00:00.000Z`);

test('billing cycles follow each tenant move-in anniversary', () => {
  const cycle = billingCycleForDate(manilaDate('2026-11-05'), manilaDate('2026-12-04'));
  assert.deepEqual(cycle, {
    anchorDay: 5,
    start: '2026-11-05',
    end: '2026-12-04',
    dueDate: '2026-11-05',
    id: 'cycle_2026-11-05',
    month: '2026-11',
  });
  assert.equal(
    billingCycleForDate(manilaDate('2026-11-18'), manilaDate('2026-12-01')).start,
    '2026-11-18',
  );
});

test('day 29/30/31 clamp in short months and return to original anniversary', () => {
  for (const [moveIn, februaryStart, marchStart] of [
    ['2026-01-29', '2026-02-28', '2026-03-29'],
    ['2026-01-30', '2026-02-28', '2026-03-30'],
    ['2026-01-31', '2026-02-28', '2026-03-31'],
  ]) {
    assert.equal(billingCycleForDate(manilaDate(moveIn), manilaDate('2026-02-28')).start, februaryStart);
    assert.equal(billingCycleForDate(manilaDate(moveIn), manilaDate('2026-03-30')).start, marchStart === '2026-03-31' ? '2026-02-28' : marchStart);
    assert.equal(billingCycleForDate(manilaDate(moveIn), manilaDate('2026-03-31')).start, marchStart);
  }
});

test('a tenant is not billed before official move-in and cycle ids are deterministic', () => {
  const moveIn = manilaDate('2026-11-30');
  assert.equal(billingCycleForDate(moveIn, manilaDate('2026-11-29')), null);
  assert.equal(
    billingCycleForDate(moveIn, manilaDate('2027-01-30')).id,
    billingCycleForDate(moveIn, manilaDate('2027-01-30')).id,
  );
  assert.equal(billingCycleForDate(moveIn, manilaDate('2027-01-30')).start, '2027-01-30');
});

test('leap-year February and December-to-January boundaries preserve anniversary', () => {
  const jan31 = manilaDate('2028-01-31');
  assert.equal(billingCycleForDate(jan31, manilaDate('2028-02-29')).start, '2028-02-29');
  assert.equal(billingCycleForDate(jan31, manilaDate('2028-03-30')).start, '2028-02-29');
  assert.equal(billingCycleForDate(jan31, manilaDate('2028-03-31')).start, '2028-03-31');
  const dec31 = manilaDate('2026-12-31');
  assert.equal(billingCycleForDate(dec31, manilaDate('2027-01-30')).start, '2026-12-31');
  assert.equal(billingCycleForDate(dec31, manilaDate('2027-01-31')).start, '2027-01-31');
});

test('legacy calendar billing requires an active tenant with an official move-in by period end', () => {
  const periodEnd = new Date('2026-11-30T23:59:59+08:00');
  assert.equal(isEligibleForCalendarBill({ status: 'pending', moveInDate: manilaDate('2026-11-01') }, periodEnd), false);
  assert.equal(isEligibleForCalendarBill({ status: 'active' }, periodEnd), false);
  assert.equal(isEligibleForCalendarBill({ status: 'active', moveInDate: 'invalid' }, periodEnd), false);
  assert.equal(isEligibleForCalendarBill({ status: 'active', moveInDate: manilaDate('2026-12-01') }, periodEnd), false);
  assert.equal(isEligibleForCalendarBill({ status: 'active', moveInDate: manilaDate('2026-11-30') }, periodEnd), true);
});

test('selected billing month resolves the individual anniversary period', () => {
  assert.deepEqual(
    billingCycleForMonth(manilaDate('2026-11-05'), '2026-12'),
    {
      anchorDay: 5,
      start: '2026-12-05',
      end: '2027-01-04',
      dueDate: '2026-12-05',
      id: 'cycle_2026-12-05',
      month: '2026-12',
    },
  );
  assert.equal(billingCycleForMonth(manilaDate('2026-12-20'), '2026-11'), null);
  assert.equal(
    billingCycleForMonth(manilaDate('2026-01-31'), '2026-02').start,
    '2026-02-28',
  );
  assert.throws(() => billingCycleForMonth(manilaDate('2026-11-05'), '2026-13'));
});
