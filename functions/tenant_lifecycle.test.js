const test = require('node:test');
const assert = require('node:assert/strict');
const {
  resolveTenantLifecycleTransition,
  hasOfficialMoveInDate,
  shouldReleaseTenantReservations,
  hasConflictingBedAssignment,
  reservationBelongsToTenant,
  resolveLegacyTenantStatusRepair,
  moveInDateInManila,
  isMoveInDateDue,
  manilaDateStart,
  resolveConvertedTenantActivation,
} = require('./tenant_lifecycle');

test('active tenant may become temporarily away', () => {
  assert.deepEqual(resolveTenantLifecycleTransition('active', 'temporary_away'), {
    status: 'temporary_away', idempotent: false,
  });
});

test('temporary-away tenant may return to active', () => {
  assert.deepEqual(resolveTenantLifecycleTransition('temporary_away', 'return_to_active'), {
    status: 'active', idempotent: false,
  });
});

test('pending tenant may be activated', () => {
  assert.equal(resolveTenantLifecycleTransition('pending', 'activate').status, 'active');
});

test('scheduled move-in is due by Manila calendar date, including today and past dates', () => {
  const now = new Date('2026-11-27T00:05:00+08:00');
  assert.equal(isMoveInDateDue(new Date('2026-11-28T00:00:00+08:00'), now), false);
  assert.equal(isMoveInDateDue(new Date('2026-11-27T23:59:00+08:00'), now), true);
  assert.equal(isMoveInDateDue(new Date('2026-11-25T00:00:00+08:00'), now), true);
  assert.equal(isMoveInDateDue(new Date('invalid'), now), false);
  assert.equal(moveInDateInManila(new Date('2026-11-26T16:00:00Z')), '2026-11-27');
  assert.equal(manilaDateStart('2026-11-27').toISOString(), '2026-11-26T16:00:00.000Z');
  assert.equal(manilaDateStart('2026-02-30'), null);
});

test('an official move-in date must be a valid date before billing activation', () => {
  assert.equal(hasOfficialMoveInDate(null), false);
  assert.equal(hasOfficialMoveInDate('2026-11-23'), false);
  assert.equal(hasOfficialMoveInDate(new Date('invalid')), false);
  assert.equal(hasOfficialMoveInDate(new Date('2026-11-23T00:00:00+08:00')), true);
  assert.equal(hasOfficialMoveInDate({ toDate: () => new Date('2026-11-23') }), true);
});

test('move-out is a separate transition and retries are idempotent', () => {
  assert.equal(resolveTenantLifecycleTransition('active', 'move_out').status, 'moved_out');
  assert.deepEqual(resolveTenantLifecycleTransition('moved_out', 'move_out'), {
    status: 'moved_out', idempotent: true,
  });
});

test('only the explicit Process Move-out lifecycle action may release reservations', () => {
  assert.equal(shouldReleaseTenantReservations({ operation: 'lifecycle', action: 'move_out' }), true);
  assert.equal(shouldReleaseTenantReservations({ operation: 'lifecycle', action: 'temporary_away' }), false);
  assert.equal(shouldReleaseTenantReservations({ operation: 'lifecycle', action: 'return_to_active' }), false);
  assert.equal(shouldReleaseTenantReservations({ operation: 'profile_update', action: 'update' }), false);
});

test('invalid lifecycle transitions are rejected', () => {
  assert.throws(() => resolveTenantLifecycleTransition('pending', 'temporary_away'));
  assert.throws(() => resolveTenantLifecycleTransition('moved_out', 'return_to_active'));
});

test('an existing active, pending, or away duplicate bed claim blocks lifecycle changes', () => {
  assert.equal(hasConflictingBedAssignment({
    tenants: [{ id: 'other', status: 'pending', roomId: 'r1', bedNumber: 'a' }],
    roomId: 'r1', bedNumber: 'A', tenantId: 'tenant-1',
  }), true);
  assert.equal(hasConflictingBedAssignment({
    tenants: [{ id: 'other', status: 'inactive', roomId: 'r1', bedNumber: 'A' }],
    roomId: 'r1', bedNumber: 'A', tenantId: 'tenant-1',
  }), false);
});

test('a lifecycle operation only owns its matching reservation', () => {
  assert.equal(reservationBelongsToTenant({ tenantId: 'tenant-1' }, 'tenant-1'), true);
  assert.equal(reservationBelongsToTenant({ tenantId: 'other' }, 'tenant-1'), false);
  assert.equal(reservationBelongsToTenant(null, 'tenant-1'), false);
});

test('legacy status repair requires an unknown current value and explicit safe target', () => {
  assert.equal(resolveLegacyTenantStatusRepair('legacy_checked_in', 'active'), 'active');
  assert.equal(resolveLegacyTenantStatusRepair(null, 'pending'), 'pending');
  assert.throws(() => resolveLegacyTenantStatusRepair('active', 'pending'));
  assert.throws(() => resolveLegacyTenantStatusRepair('legacy', 'moved_out'));
});

test('guest conversion with future move-in date creates pending tenant and preserves schedule', () => {
  const now = new Date('2026-11-29T10:00:00+08:00');
  const futureSchedule = manilaDateStart('2026-12-03');
  const futureMoveIn = manilaDateStart('2026-12-03');
  const result = resolveConvertedTenantActivation({
    moveInDate: futureMoveIn,
    scheduledMoveInDate: futureSchedule,
    now,
  });
  assert.equal(result.status, 'pending');
  assert.equal(result.tenantAccessDisabled, true);
  assert.equal(result.scheduledMoveInDate.getTime(), futureSchedule.getTime());
});

test('guest conversion activates immediately when scheduled or actual move-in date is due', () => {
  const now = new Date('2026-11-29T10:00:00+08:00');
  const todaySchedule = manilaDateStart('2026-11-29');
  const resultToday = resolveConvertedTenantActivation({
    moveInDate: todaySchedule,
    scheduledMoveInDate: todaySchedule,
    now,
  });
  assert.equal(resultToday.status, 'active');
  assert.equal(resultToday.tenantAccessDisabled, false);

  const futureSchedule = manilaDateStart('2026-12-03');
  const earlyActualMoveIn = manilaDateStart('2026-11-29');
  const resultEarlyActual = resolveConvertedTenantActivation({
    moveInDate: earlyActualMoveIn,
    scheduledMoveInDate: futureSchedule,
    now,
  });
  assert.equal(resultEarlyActual.status, 'active');
  assert.equal(resultEarlyActual.tenantAccessDisabled, false);
  assert.equal(resultEarlyActual.scheduledMoveInDate.getTime(), futureSchedule.getTime());
});
