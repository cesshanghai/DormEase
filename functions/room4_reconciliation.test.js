'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { expectedRoomBedspaces } = require('./bedspace_inventory');
const {
  ROOM_ID,
  TENANT_A_ID,
  TENANT_B_ID,
  planRoom4Reconciliation,
} = require('./room4_reconciliation');

function fixture(overrides = {}) {
  const tenantA = { id: TENANT_A_ID, roomId: ROOM_ID, roomNumber: '4', bedNumber: 'A', status: 'active' };
  const tenantB = { id: TENANT_B_ID, roomId: ROOM_ID, roomNumber: '4', bedNumber: 'B', status: 'active' };
  const assignmentB = { id: `${ROOM_ID}_b`, roomId: ROOM_ID, tenantId: TENANT_B_ID, bedNumber: 'B' };
  return {
    room: { id: ROOM_ID, roomNumber: '4', capacity: 2, status: 'available', assignmentVersion: 2 },
    tenantA,
    tenantB,
    roomAssignments: [assignmentB],
    tenantAAssignments: [],
    tenantBAssignments: [assignmentB],
    roomTenants: [tenantA, tenantB],
    existingBedspaces: [],
    applications: [],
    ...overrides,
  };
}

test('uses the verified Room 4 tenant document IDs', () => {
  assert.equal(TENANT_A_ID, 'MnMHYomgDlYigAhGKLVUCkLDLSf2');
  assert.equal(TENANT_B_ID, 'QiGrQXi7aJXvwTa2CbHWPexLZD23');
  const plan = planRoom4Reconciliation(fixture());
  assert.equal(plan.createAssignmentA, true);
  assert.equal(plan.preserveAssignmentB, true);
});

test('plans the missing Room 4/A assignment, six spaces, and capacity increase', () => {
  const plan = planRoom4Reconciliation(fixture());
  assert.equal(plan.createAssignmentA, true);
  assert.equal(plan.preserveAssignmentB, true);
  assert.equal(plan.updateCapacity, true);
  assert.equal(plan.bedspacePlan.create.length, 6);
  assert.deepEqual(plan.bedspacePlan.remove, []);
});

test('is idempotent when Room 4 is already reconciled', () => {
  const allBeds = expectedRoomBedspaces(ROOM_ID, '4', 6)
    .map((item) => ({ id: item.id, data: { ...item.data, status: 'available' } }));
  const assignmentA = { id: `${ROOM_ID}_a`, roomId: ROOM_ID, tenantId: TENANT_A_ID, bedNumber: 'A' };
  const assignmentB = { id: `${ROOM_ID}_b`, roomId: ROOM_ID, tenantId: TENANT_B_ID, bedNumber: 'B' };
  const plan = planRoom4Reconciliation(fixture({
    room: { id: ROOM_ID, roomNumber: '4', capacity: 6, status: 'available', assignmentVersion: 4 },
    roomAssignments: [assignmentA, assignmentB],
    tenantAAssignments: [assignmentA],
    existingBedspaces: allBeds,
  }));
  assert.equal(plan.createAssignmentA, false);
  assert.equal(plan.updateCapacity, false);
  assert.equal(plan.bedspacePlan.create.length, 0);
  assert.equal(plan.changed, false);
});

test('blocks assignment elsewhere and duplicate tenant assignments', () => {
  const elsewhere = { id: 'other_room_a', roomId: 'other_room', tenantId: TENANT_A_ID, bedNumber: 'A' };
  assert.throws(() => planRoom4Reconciliation(fixture({
    tenantAAssignments: [elsewhere],
  })), /conflicting or duplicate assignment/);

  const duplicateB = { id: `${ROOM_ID}_b_copy`, roomId: ROOM_ID, tenantId: TENANT_B_ID, bedNumber: 'B' };
  assert.throws(() => planRoom4Reconciliation(fixture({
    tenantBAssignments: [fixture().tenantBAssignments[0], duplicateB],
  })), /exactly one matching Room 4\/B assignment/);
});

test('blocks application claims and unavailable occupied bedspaces', () => {
  assert.throws(() => planRoom4Reconciliation(fixture({
    applications: [{ id: 'application', assignedRoomId: ROOM_ID }],
  })), /application or bedspace claim exists/);

  const upper = expectedRoomBedspaces(ROOM_ID, '4', 6)[0];
  assert.throws(() => planRoom4Reconciliation(fixture({
    existingBedspaces: [{ id: upper.id, data: { ...upper.data, status: 'unavailable' } }],
  })), /conflicting status or reference/);
});
