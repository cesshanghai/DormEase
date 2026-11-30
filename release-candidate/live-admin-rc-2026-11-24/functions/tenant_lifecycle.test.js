const test = require('node:test');
const assert = require('node:assert/strict');
const {
  resolveTenantLifecycleTransition,
  hasOfficialMoveInDate,
  hasConflictingBedAssignment,
  reservationBelongsToTenant,
  resolveLegacyTenantStatusRepair,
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
