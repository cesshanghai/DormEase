'use strict';

const {
  hasConflictingBedAssignment,
  tenantAssignmentConflicts,
  reservingTenantStatuses,
} = require('./room_bed_integrity');
const { planRoomBedspaceSync, bedspaceIdForLabel } = require('./bedspace_inventory');

const ROOM_ID = 'RMpFDKzaKUiHAQ3oquZV';
const TENANT_A_ID = 'MnMHYomgDlYigAhGKLVUCkLDLSf2';
const TENANT_B_ID = 'QiGrQXi7aJXvwTa2CbHWPexLZD23';

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

function roomNumberIsFour(value) {
  return typeof value === 'string' && value.trim().replace(/^room\s*/i, '') === '4';
}

function exactTenant(tenant, id, bedNumber) {
  return tenant && tenant.id === id && tenant.roomId === ROOM_ID &&
    roomNumberIsFour(tenant.roomNumber) &&
    reservingTenantStatuses.has(tenant.status) && tenant.status === 'active' &&
    typeof tenant.bedNumber === 'string' &&
    tenant.bedNumber.trim().toLowerCase() === bedNumber.toLowerCase();
}

function exactAssignment(assignment, id, bedNumber) {
  return assignment && assignment.id === `${ROOM_ID}_${bedNumber.toLowerCase()}` &&
    assignment.roomId === ROOM_ID && assignment.tenantId === id &&
    typeof assignment.bedNumber === 'string' &&
    assignment.bedNumber.trim().toLowerCase() === bedNumber.toLowerCase();
}

/** Pure validation/planning only. Firestore reads and writes stay in the Admin callable. */
function planRoom4Reconciliation({
  room,
  tenantA,
  tenantB,
  roomAssignments = [],
  tenantAAssignments = [],
  tenantBAssignments = [],
  roomTenants = [],
  existingBedspaces = [],
  applications = [],
}) {
  assert(room && room.id === ROOM_ID && roomNumberIsFour(room.roomNumber),
    'Room 4 identity does not match the approved record.');
  assert(room.status === 'available', 'Room 4 is no longer available; review its status before correction.');
  assert(room.capacity === 2 || room.capacity === 6,
    `Room 4 capacity changed to ${room.capacity}; expected 2 or already-completed 6.`);
  assert(exactTenant(tenantA, TENANT_A_ID, 'A'),
    'Tenant A no longer matches the approved active Room 4/A profile.');
  assert(exactTenant(tenantB, TENANT_B_ID, 'B'),
    'Tenant B no longer matches the approved active Room 4/B profile.');
  for (const [bedNumber, tenantId] of [['A', TENANT_A_ID], ['B', TENANT_B_ID]]) {
    assert(!hasConflictingBedAssignment({
      tenants: roomTenants,
      roomId: ROOM_ID,
      bedNumber,
      tenantId,
    }), `Room 4/${bedNumber} is claimed by another active tenant.`);
  }

  const aAssignments = tenantAAssignments.filter((item) => item.tenantId === TENANT_A_ID);
  assert(aAssignments.length <= 1 &&
    (aAssignments.length === 0 || exactAssignment(aAssignments[0], TENANT_A_ID, 'A')),
  'Tenant A has a conflicting or duplicate assignment; no changes were planned.');
  const bAssignments = tenantBAssignments.filter((item) => item.tenantId === TENANT_B_ID);
  assert(bAssignments.length === 1 && exactAssignment(bAssignments[0], TENANT_B_ID, 'B'),
    'Tenant B must have exactly one matching Room 4/B assignment; no changes were planned.');

  const aRoomAssignments = roomAssignments.filter((item) => item.tenantId === TENANT_A_ID);
  const bRoomAssignments = roomAssignments.filter((item) => item.tenantId === TENANT_B_ID);
  assert(aRoomAssignments.length === aAssignments.length &&
    bRoomAssignments.length === 1,
  'Room 4 assignments conflict with tenant-indexed assignment records.');
  for (const assignment of roomAssignments) {
    assert(exactAssignment(assignment, TENANT_A_ID, 'A') ||
      exactAssignment(assignment, TENANT_B_ID, 'B'),
    `Unexpected Room 4 assignment ${assignment.id}; manual review required.`);
  }
  const projectedAssignments = [...roomAssignments];
  if (aAssignments.length === 0) {
    projectedAssignments.push({
      id: `${ROOM_ID}_a`, roomId: ROOM_ID, tenantId: TENANT_A_ID, bedNumber: 'A',
    });
  }
  assert(tenantAssignmentConflicts({
    roomId: ROOM_ID,
    tenants: roomTenants,
    reservations: projectedAssignments,
  }).length === 0,
  'Room 4 still has a tenant/assignment integrity conflict.');

  const claimedIds = new Set([
    bedspaceIdForLabel(ROOM_ID, 'A'),
    bedspaceIdForLabel(ROOM_ID, 'B'),
  ]);
  assert(applications.length === 0,
    'A Room 4 application or bedspace claim exists; reconcile it before proceeding.');
  const byId = new Map(existingBedspaces.map((item) => [item.id, item.data]));
  for (const id of claimedIds) {
    const current = byId.get(id);
    if (!current) continue;
    assert(current.status === 'available' && current.tenantId == null &&
      current.applicationId == null,
    `Bedspace ${id} already has a conflicting status or reference.`);
  }
  const bedspacePlan = planRoomBedspaceSync({
    roomId: ROOM_ID,
    roomNumber: room.roomNumber,
    capacity: 6,
    existing: existingBedspaces,
    protectedBedLabels: ['A', 'B'],
    allowRemoval: false,
  });
  assert(bedspacePlan.remove.length === 0 && bedspacePlan.update.length === 0,
    'Existing Room 4 bedspaces require a metadata change or retirement; preserving them for manual review.');

  return {
    createAssignmentA: aAssignments.length === 0,
    preserveAssignmentB: true,
    bedspacePlan,
    updateCapacity: room.capacity !== 6,
    changed: aAssignments.length === 0 || bedspacePlan.create.length > 0 || room.capacity !== 6,
  };
}

module.exports = {
  ROOM_ID,
  TENANT_A_ID,
  TENANT_B_ID,
  planRoom4Reconciliation,
};
