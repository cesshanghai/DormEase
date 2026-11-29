'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  MAX_ROOM_BEDSPACES,
  bedspaceId,
  bedspaceIdForLabel,
  expectedRoomBedspaces,
  hasBedspacePlanChanges,
  hasRoomManagementChanges,
  isRoomCapacityReduction,
  isCompleteBunkCapacityChange,
  planRoomBedspaceSync,
} = require('./bedspace_inventory');

test('stable bedspace IDs map legacy labels to upper and lower positions', () => {
  assert.equal(bedspaceId('room-3', 1, 'upper'), 'room-3__bunk_1_upper');
  assert.equal(bedspaceIdForLabel('room-3', 'A'), 'room-3__bunk_1_upper');
  assert.equal(bedspaceIdForLabel('room-3', 'b'), 'room-3__bunk_1_lower');
  assert.equal(bedspaceIdForLabel('room-3', '27'), 'room-3__bunk_14_upper');
});

test('inventory generation maps individual positions to complete bunk pairs', () => {
  const room3 = expectedRoomBedspaces('r3', 'Room 3', 8);
  const odd = expectedRoomBedspaces('odd', 'Odd Room', 3);
  assert.equal(room3.length, 8);
  assert.equal(room3[7].data.position, 'lower');
  assert.equal(room3[7].data.legacyBedNumber, 'H');
  assert.deepEqual(room3.slice(6).map((space) => space.data.position), ['upper', 'lower']);
  // Odd values remain parseable to audit legacy records, but are not valid new
  // standard-room capacities or capacity changes.
  assert.equal(odd.length, 3);
  assert.equal(odd[2].data.position, 'upper');
  assert.equal(odd[2].data.legacyBedNumber, 'C');
});

test('standard capacity changes preserve legacy odd no-ops and require whole bunks', () => {
  assert.equal(isCompleteBunkCapacityChange(null, 6), true);
  assert.equal(isCompleteBunkCapacityChange(null, 7), false);
  assert.equal(isCompleteBunkCapacityChange(6, 7), false);
  assert.equal(isCompleteBunkCapacityChange(6, 8), true);
  assert.equal(isCompleteBunkCapacityChange(3, 3), true);
  assert.equal(isCompleteBunkCapacityChange(3, 6), true);
});

test('initialization is idempotent and preserves existing unavailable metadata', () => {
  const initial = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 2,
  });
  const existing = initial.create.map((item, index) => ({
    ...item,
    data: {
      ...item.data,
      status: index === 0 ? 'unavailable' : 'available',
      ...(index === 0 ? { unavailableReason: 'Damaged bunk' } : {}),
    },
  }));
  const retry = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 2, existing,
  });
  assert.deepEqual(retry, { create: [], update: [], remove: [] });
  assert.equal(hasBedspacePlanChanges(retry), false);
  assert.equal(existing[0].data.unavailableReason, 'Damaged bunk');
});

test('assignment version changes only when the inventory plan has writes', () => {
  assert.equal(hasBedspacePlanChanges({ create: [], update: [], remove: [] }), false);
  assert.equal(hasBedspacePlanChanges({ create: [{}], update: [], remove: [] }), true);
  assert.equal(hasBedspacePlanChanges({ create: [], update: [{}], remove: [] }), true);
  assert.equal(hasBedspacePlanChanges({ create: [], update: [], remove: ['old-id'] }), true);
});

test('room management no-op does not require a room/version write', () => {
  const current = { roomNumber: 'Room 1', capacity: 6, monthlyRate: 1500, status: 'available' };
  const requested = { ...current };
  assert.equal(hasRoomManagementChanges({
    current, requested, bedspacePlan: { create: [], update: [], remove: [] },
    tenantRoomNumbers: ['Room 1'],
  }), false);
  assert.equal(hasRoomManagementChanges({
    current, requested: { ...requested, capacity: 8 },
    bedspacePlan: { create: [{ id: 'new' }], update: [], remove: [] },
    tenantRoomNumbers: ['Room 1'],
  }), true);
  assert.equal(hasRoomManagementChanges({
    current, requested, bedspacePlan: { create: [], update: [], remove: [] },
    tenantRoomNumbers: ['Old Room Number'],
  }), true);
});

test('capacity decreases are identified and can be blocked pending full reference review', () => {
  assert.equal(isRoomCapacityReduction(6, 4), true);
  assert.equal(isRoomCapacityReduction(6, 6), false);
  assert.equal(isRoomCapacityReduction(6, 8), false);
  assert.equal(isRoomCapacityReduction(undefined, 4), false);
});

test('capacity increase retains stable records and creates only the new spaces', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 2).map((item) => ({
    ...item, data: { ...item.data, status: 'available' },
  }));
  const plan = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 4, existing,
  });
  assert.deepEqual(plan.create.map((item) => item.data.legacyBedNumber), ['C', 'D']);
  assert.equal(plan.update.length, 0);
  assert.equal(plan.remove.length, 0);
  assert.equal(existing[0].id, 'r1__bunk_1_upper');
});

test('complete bunk expansion creates both positions and preserves existing claims and assignment references', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 6).map((item, index) => ({
    ...item,
    data: {
      ...item.data,
      status: index === 0 ? 'reserved' : 'available',
      ...(index === 0 ? { applicationId: 'app-1', claimExpiresAt: new Date(0) } : {}),
    },
  }));
  const plan = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 8, existing,
    protectedBedLabels: ['A'], allowRemoval: false,
  });
  assert.deepEqual(plan.create.map((space) => [space.data.bunkNumber, space.data.position]), [
    [4, 'upper'], [4, 'lower'],
  ]);
  assert.deepEqual(plan.update, []);
  assert.deepEqual(plan.remove, []);
  assert.equal(existing[0].data.status, 'reserved');
  assert.equal(existing[0].data.applicationId, 'app-1');
  assert.equal(existing.length, 6);
});

test('room number changes update metadata without changing IDs or status', () => {
  const existing = expectedRoomBedspaces('r1', 'Old Room', 1).map((item) => ({
    ...item,
    data: { ...item.data, status: 'unavailable', unavailableReason: 'Cleaning' },
  }));
  const plan = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'New Room', capacity: 1, existing,
  });
  assert.equal(plan.update[0].id, existing[0].id);
  assert.deepEqual(plan.update[0].data, { roomNumber: 'New Room' });
  assert.equal(existing[0].data.status, 'unavailable');
});

test('capacity reduction rejects protected legacy assignments', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 2).map((item) => ({
    ...item, data: { ...item.data, status: 'available' },
  }));
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1,
    existing, protectedBedLabels: ['B'],
  }), /protected bedspace/);
});

test('capacity reduction removes only unassigned available trailing spaces', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 2).map((item) => ({
    ...item, data: { ...item.data, status: 'available' },
  }));
  const plan = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1, existing,
  });
  assert.deepEqual(plan.remove, ['r1__bunk_1_lower']);
  assert.deepEqual(plan.create, []);
});

test('safe room-management planning blocks removal of excess inventory', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 3).map((item) => ({
    ...item, data: { ...item.data, status: 'available' },
  }));
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 2,
    existing, allowRemoval: false,
  }), /protected bedspace/);
});

test('capacity reduction preserves unavailable spaces and refuses to remove them', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 2).map((item, index) => ({
    ...item,
    data: { ...item.data, status: index === 1 ? 'unavailable' : 'available' },
  }));
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1, existing,
  }), /protected bedspace/);
});

test('capacity sync preserves application claims and refuses to reduce through them', () => {
  const existing = expectedRoomBedspaces('r1', 'Room 1', 2).map((item, index) => ({
    ...item,
    data: {
      ...item.data,
      status: index === 1 ? 'pending_application' : 'available',
      ...(index === 1 ? { applicationId: 'app-1', claimExpiresAt: new Date() } : {}),
    },
  }));
  const sameCapacity = planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 2, existing,
  });
  assert.deepEqual(sameCapacity, { create: [], update: [], remove: [] });
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1, existing,
  }), /protected bedspace/);
});

test('inventory rejects duplicate, malformed, assigned, and unsupported records', () => {
  const [space] = expectedRoomBedspaces('r1', 'Room 1', 1);
  const valid = { ...space, data: { ...space.data, status: 'available' } };
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1, existing: [valid, valid],
  }), /invalid or duplicate/);
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1,
    existing: [{ ...valid, id: 'wrong-id' }],
  }), /location or identifier/);
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1,
    existing: [{ ...valid, data: { ...valid.data, status: 'available', tenantId: 't1' } }],
  }), /assignment reference/);
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1,
    existing: [{ ...valid, data: { ...valid.data, status: 'occupied' } }],
  }), /unsupported stored status/);
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'r1', roomNumber: 'Room 1', capacity: 1,
    existing: [{
      ...valid,
      data: { ...valid.data, status: 'unavailable', applicationId: 'app-1' },
    }],
  }), /assignment reference/);
});

test('capacity is bounded to keep initialization transactions within safe write limits', () => {
  assert.throws(() => expectedRoomBedspaces('r1', 'Room 1', MAX_ROOM_BEDSPACES + 1), /between 1 and 499/);
});
