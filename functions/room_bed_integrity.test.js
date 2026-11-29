const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  roomAssignmentStatusError,
  bedLabels,
  canonicalBedLabel,
  reservationConflicts,
  reservationMatchesAssignment,
  tenantReservationIntegrityError,
  hasConflictingBedAssignment,
  reservedBedLabels,
  tenantAssignmentConflicts,
  hasProtectedRoomAssignments,
  validateCapacityCoversBeds,
} = require('./room_bed_integrity');

test('available rooms may receive assignments', () => {
  assert.equal(roomAssignmentStatusError('available'), null);
});

test('maintenance rooms are recognized but cannot receive assignments', () => {
  assert.equal(roomAssignmentStatusError('maintenance'), 'maintenance');
  assert.equal(roomAssignmentStatusError('maintenance', true), null);
});

test('missing and unknown room statuses are rejected', () => {
  assert.equal(roomAssignmentStatusError(undefined), 'invalid');
  assert.equal(roomAssignmentStatusError(null), 'invalid');
  assert.equal(roomAssignmentStatusError('closed'), 'invalid');
});

test('bed labels and requested labels follow the room capacity convention', () => {
  assert.deepEqual(bedLabels(3), ['A', 'B', 'C']);
  assert.equal(canonicalBedLabel(2, 'b'), 'B');
  assert.equal(canonicalBedLabel(2, 'C'), null);
  assert.equal(canonicalBedLabel(0, 'A'), null);
});

test('capacity reduction cannot invalidate a reserved bed', () => {
  assert.throws(() => validateCapacityCoversBeds(1, ['B']), /reserved bed/);
  assert.doesNotThrow(() => validateCapacityCoversBeds(2, ['A', 'B']));
});

test('a reservation supplies a missing legacy tenant bed label exactly once', () => {
  const tenants = [{ id: 't1', roomId: 'r1', status: 'active' }];
  const reservations = [{ id: 'r1_a', roomId: 'r1', bedNumber: 'A', tenantId: 't1' }];
  const labels = reservedBedLabels({ roomId: 'r1', tenants, reservations });
  assert.deepEqual(labels, ['A']);
  assert.doesNotThrow(() => validateCapacityCoversBeds(1, labels));
});

test('tenant profile without room assignment blocks inventory synchronization', () => {
  const conflicts = tenantAssignmentConflicts({
    roomId: 'room-4',
    tenants: [{ id: 'tenant-4a', roomId: 'room-4', bedNumber: 'A', status: 'active' }],
    reservations: [],
  });
  assert.equal(conflicts.length, 1);
  assert.match(conflicts[0], /no single matching room\/bed assignment/);
});

test('tenant assignment synchronization accepts only matching profile and assignment', () => {
  const tenants = [{ id: 'tenant-1', roomId: 'r1', bedNumber: 'A', status: 'active' }];
  const reservations = [{ id: 'r1_a', roomId: 'r1', tenantId: 'tenant-1', bedNumber: 'a' }];
  assert.deepEqual(tenantAssignmentConflicts({ roomId: 'r1', tenants, reservations }), []);
  assert.ok(tenantAssignmentConflicts({
    roomId: 'r1', tenants, reservations: [{ ...reservations[0], bedNumber: 'B' }],
  }).length > 0);
  assert.ok(tenantAssignmentConflicts({
    roomId: 'r1', tenants: [], reservations,
  }).length > 0);
});

test('an assignment with no bed label or reservation remains protected', () => {
  const labels = reservedBedLabels({
    roomId: 'r1', tenants: [{ id: 't1', roomId: 'r1', status: 'active' }], reservations: [],
  });
  assert.deepEqual(labels, [undefined]);
  assert.throws(() => validateCapacityCoversBeds(1, labels), /reserved bed/);
});

test('reservation ownership blocks assigning a bed claimed by another tenant', () => {
  assert.equal(reservationConflicts({ tenantId: 'other' }, 'tenant-1'), true);
  assert.equal(reservationConflicts({ tenantId: 'tenant-1' }, 'tenant-1'), false);
  assert.equal(reservationConflicts(null, 'tenant-1'), false);
});

test('reservation ownership also verifies the room and bed identity', () => {
  const assignment = { tenantId: 'tenant-1', roomId: 'r1', bedNumber: 'A' };
  assert.equal(reservationMatchesAssignment(assignment, {
    tenantId: 'tenant-1', roomId: 'r1', bedNumber: 'a',
  }), true);
  assert.equal(reservationMatchesAssignment(assignment, {
    tenantId: 'tenant-1', roomId: 'r2', bedNumber: 'A',
  }), false);
});

test('tenant assignment mutation rejects duplicate or mismatched assignment documents', () => {
  const matching = {
    id: 'r1_a', tenantId: 't1', roomId: 'r1', bedNumber: 'A',
  };
  const expected = { tenantId: 't1', roomId: 'r1', bedNumber: 'A' };
  assert.equal(tenantReservationIntegrityError({
    reservations: [matching], ...expected,
  }), null);
  assert.equal(tenantReservationIntegrityError({
    reservations: [], ...expected,
  }), null);
  assert.match(tenantReservationIntegrityError({
    reservations: [matching, { ...matching, id: 'r2_a', roomId: 'r2' }],
    ...expected,
  }), /multiple room\/bed assignment records/);
  assert.match(tenantReservationIntegrityError({
    reservations: [{ ...matching, roomId: 'r2' }], ...expected,
  }), /does not match the current room and bed profile/);
});

test('active, pending, and temporarily-away tenant claims block duplicate assignments', () => {
  for (const status of ['active', 'pending', 'temporary_away']) {
    assert.equal(hasConflictingBedAssignment({
      tenants: [{ id: 'other', status, roomId: 'room-1', bedNumber: 'b' }],
      roomId: 'room-1', bedNumber: 'B', tenantId: 'new-tenant',
    }), true);
  }
});

test('room deletion is blocked by any protected assignment or reservation', () => {
  assert.equal(hasProtectedRoomAssignments({
    roomId: 'room-1',
    tenants: [{ id: 't1', roomId: 'room-1', status: 'pending' }],
    reservations: [],
  }), true);
  assert.equal(hasProtectedRoomAssignments({
    roomId: 'room-1', tenants: [],
    reservations: [{ roomId: 'room-1', tenantId: 'orphan', bedNumber: 'A' }],
  }), true);
});
