'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { auditSnapshot, formatTerminal, validateSnapshot } = require('./bedspace_inventory_audit');
const { expectedRoomBedspaces, planRoomBedspaceSync } = require('../functions/bedspace_inventory');

// Entirely synthetic records. IDs are fake and do not represent Live data.
function snapshot(overrides = {}) {
  return {
    asOf: '2026-11-26T00:00:00.000Z',
    rooms: [{ id: 'fake-room-1', roomNumber: 'Test Wing', capacity: 2, status: 'available' }],
    tenants: [],
    roomBedAssignments: [],
    bedspaces: [],
    applicationClaims: [],
    ...overrides,
  };
}

function doc(id, fields = {}) {
  return {
    id,
    roomId: 'fake-room-1', roomNumber: 'Test Wing',
    bunkNumber: 1, position: 'upper', legacyBedNumber: 'A', status: 'available',
    ...fields,
  };
}

function actions(report) {
  return Object.fromEntries(report.documents.filter((item) => item.roomId === 'fake-room-1')
    .map((item) => [item.id, item.action]));
}

test('1. generates inventory candidates from each actual room capacity', () => {
  const result = auditSnapshot(snapshot({ rooms: [
    { id: 'fake-room-1', roomNumber: 'Test Wing', capacity: 3, status: 'available' },
  ] }));
  assert.equal(result.summary.totalCandidateBedspaces, 3);
  assert.deepEqual(result.documents.map((item) => item.position), ['upper', 'lower', 'upper']);
});

test('2. uses the existing deterministic bedspace ID convention', () => {
  const result = auditSnapshot(snapshot());
  assert.deepEqual(result.documents.map((item) => item.id), [
    'fake-room-1__bunk_1_upper', 'fake-room-1__bunk_1_lower',
  ]);
});

test('3. reuses the existing legacy label mapping', () => {
  const result = auditSnapshot(snapshot({
    tenants: [{ id: 'private-user-uid', roomId: 'fake-room-1', bedNumber: 'b', status: 'active' }],
  }));
  const assignment = result.documents.find((item) => item.legacyBedNumber === 'B');
  assert.equal(assignment.id, 'fake-room-1__bunk_1_lower');
  assert.equal(assignment.derivedOccupancy, 'occupied');
  assert.equal(assignment.tenantReferences[0].tenantId, 'tenant-001');
  assert.equal(JSON.stringify(result).includes('private-user-uid'), false);
});

test('4. missing bedspaces collection proposes only unreferenced creates', () => {
  const result = auditSnapshot(snapshot());
  assert.equal(result.summary.create, 2);
  assert.equal(result.documents.every((item) => item.action === 'CREATE'), true);
});

test('omitted bedspaces data is unknown and cannot produce CREATE actions', () => {
  const input = snapshot({ bedspaces: undefined });
  const result = auditSnapshot(input);
  assert.ok(result.conflicts.some((item) => item.code === 'BEDSPACES_SNAPSHOT_OMITTED'));
  assert.equal(result.summary.create, 0);
  assert.equal(result.summary.flag, 2);
});

test('5. existing canonical inventory is preserved', () => {
  const result = auditSnapshot(snapshot({ bedspaces: [doc('fake-room-1__bunk_1_upper')] }));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'PRESERVE');
});

test('6. unavailable status and reason are preserved', () => {
  const result = auditSnapshot(snapshot({ bedspaces: [doc('fake-room-1__bunk_1_upper', {
    status: 'unavailable', unavailableReason: 'Damaged',
  })] }));
  const item = result.documents.find((entry) => entry.id.endsWith('upper'));
  assert.equal(item.action, 'PRESERVE');
  assert.equal(item.existing.unavailableReason, 'Damaged');
  assert.equal(item.derivedOccupancy, 'unavailable');
});

test('7. detects one tenant associated with multiple assignment records', () => {
  const result = auditSnapshot(snapshot({
    tenants: [{ id: 'tenant-a', status: 'active' }],
    roomBedAssignments: [
      { id: 'assign-a', roomId: 'fake-room-1', tenantId: 'tenant-a', bedNumber: 'A' },
      { id: 'assign-b', roomId: 'fake-room-1', tenantId: 'tenant-a', bedNumber: 'B' },
    ],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'DUPLICATE_TENANT_RESERVATION'));
  assert.equal(result.documents.every((item) => item.action === 'BLOCK'), true);
});

test('8. detects multiple tenants assigned to the same bed', () => {
  const result = auditSnapshot(snapshot({
    tenants: [
      { id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' },
      { id: 'tenant-b', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' },
    ],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'DUPLICATE_TENANT_ASSIGNMENT' ||
    item.code === 'DUPLICATE_BED_ASSIGNMENT'));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'BLOCK');
});

test('9. blocks labels outside room capacity', () => {
  const result = auditSnapshot(snapshot({
    tenants: [{ id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'C', status: 'active' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'BED_OUTSIDE_CAPACITY'));
  assert.equal(result.verdict, 'NOT SAFE TO INITIALIZE');
});

test('10. flags invalid legacy labels rather than guessing', () => {
  const result = auditSnapshot(snapshot({
    tenants: [{ id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'upper', status: 'active' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'BED_OUTSIDE_CAPACITY'));
});

test('11. blocks references to a missing room', () => {
  const result = auditSnapshot(snapshot({
    roomBedAssignments: [{ id: 'assign-a', roomId: 'missing-room', tenantId: 'tenant-a', bedNumber: 'A' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'MISSING_ROOM'));
  assert.equal(result.verdict, 'NOT SAFE TO INITIALIZE');
});

test('12. flags a reservation whose tenant document is missing', () => {
  const result = auditSnapshot(snapshot({
    roomBedAssignments: [{ id: 'assign-a', roomId: 'fake-room-1', tenantId: 'missing-tenant', bedNumber: 'A' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'MISSING_TENANT'));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'FLAG');
});

test('13. blocks an application claim conflicting with an active tenant', () => {
  const result = auditSnapshot(snapshot({
    tenants: [{ id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' }],
    applicationClaims: [{ id: 'application-a', roomId: 'fake-room-1', bunkNumber: 1,
      position: 'upper', status: 'pending_application' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'TENANT_APPLICATION_CONFLICT' ||
    item.message.includes('conflicts with an application claim')));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'BLOCK');
});

test('14. derives occupied and reserved states without proposing an occupied status', () => {
  const result = auditSnapshot(snapshot({
    tenants: [
      { id: 'tenant-active', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' },
      { id: 'tenant-pending', roomId: 'fake-room-1', bedNumber: 'B', status: 'pending' },
    ],
  }));
  assert.equal(result.documents[0].derivedOccupancy, 'occupied');
  assert.equal(result.documents[1].derivedOccupancy, 'reserved');
  assert.equal(result.documents.every((item) => item.proposedStatus === 'available'), true);
  assert.equal(result.summary.occupied, 1);
  assert.equal(result.summary.reserved, 1);
});

test('15. blocks malformed existing inventory fields/status', () => {
  const result = auditSnapshot(snapshot({ bedspaces: [doc('wrong-id', { status: 'occupied' })] }));
  assert.equal(result.verdict, 'NOT SAFE TO INITIALIZE');
  assert.ok(result.documents.some((item) => item.action === 'BLOCK'));
});

test('16. reports mismatch with the reference layout without replacing actual capacity', () => {
  const result = auditSnapshot(snapshot({ rooms: [
    { id: 'actual-room-3', roomNumber: 'Room 3', capacity: 6, status: 'available' },
  ] }));
  assert.equal(result.rooms[0].actualCapacity, 6);
  assert.equal(result.rooms[0].expectedCapacity, 8);
  assert.equal(result.rooms[0].capacityDifference, -2);
  assert.equal(result.documents.length, 6);
});

test('17. empty input returns a validation report instead of assuming inventory', () => {
  const result = auditSnapshot({ rooms: [], tenants: [], roomBedAssignments: [] });
  assert.equal(result.inputValidation.status, 'ERROR');
  assert.equal(result.documents.length, 0);
});

test('18. CLI reports invalid JSON and does not contact external services', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'dormease-bedspace-'));
  try {
    const input = path.join(dir, 'invalid.json');
    fs.writeFileSync(input, '{not-json');
    const cli = path.join(__dirname, 'bedspace_inventory_audit.js');
    const result = spawnSync(process.execPath, [cli, '--input', input], { encoding: 'utf8' });
    assert.equal(result.status, 2);
    assert.match(result.stdout, /Input JSON is invalid/);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('CLI creates a JSON report without overwriting its input or an existing output', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'dormease-bedspace-report-'));
  try {
    const input = path.join(dir, 'snapshot.json');
    const output = path.join(dir, 'report.json');
    const source = JSON.stringify(snapshot());
    fs.writeFileSync(input, source);
    const cli = path.join(__dirname, 'bedspace_inventory_audit.js');
    const first = spawnSync(process.execPath,
      [cli, '--input', input, '--json-out', output], { encoding: 'utf8' });
    assert.equal(first.status, 0);
    assert.equal(fs.readFileSync(input, 'utf8'), source);
    assert.equal(JSON.parse(fs.readFileSync(output, 'utf8')).summary.create, 2);
    const second = spawnSync(process.execPath,
      [cli, '--input', input, '--json-out', output], { encoding: 'utf8' });
    assert.equal(second.status, 2);
    assert.equal(JSON.parse(fs.readFileSync(output, 'utf8')).summary.create, 2);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
});

test('19. report output is deterministic for the same snapshot', () => {
  const input = snapshot({
    tenants: [{ id: 'private-user', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' }],
  });
  assert.equal(JSON.stringify(auditSnapshot(input)), JSON.stringify(auditSnapshot(input)));
  assert.equal(formatTerminal(auditSnapshot(input)), formatTerminal(auditSnapshot(input)));
});

test('20. audit does not mutate the supplied snapshot', () => {
  const input = snapshot({
    tenants: [{ id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' }],
    bedspaces: [doc('fake-room-1__bunk_1_upper')],
  });
  const before = JSON.stringify(input);
  auditSnapshot(input);
  assert.equal(JSON.stringify(input), before);
});

test('duplicate collection IDs and invalid capacity are validation errors', () => {
  const duplicate = snapshot({ rooms: [
    { id: 'same', roomNumber: 'Wing A', capacity: 1 },
    { id: 'same', roomNumber: 'Wing B', capacity: 1 },
  ] });
  assert.ok(validateSnapshot(duplicate).errors.some((item) => item.includes('duplicate')));
  assert.ok(validateSnapshot(snapshot({ rooms: [
    { id: 'r', roomNumber: 'Test', capacity: 0 },
  ] })).errors.some((item) => item.includes('capacity')));
});

test('expired claim that remains present is blocked at the supplied asOf', () => {
  const result = auditSnapshot(snapshot({ applicationClaims: [{
    id: 'app-expired', roomId: 'fake-room-1', bedspaceId: 'fake-room-1__bunk_1_upper',
    status: 'reserved', expiresAt: '2026-11-25T00:00:00.000Z',
  }] }));
  assert.ok(result.conflicts.some((item) => item.code === 'EXPIRED_CLAIM_UNRELEASED'));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'BLOCK');
});

test('application claim pointing to a missing bedspace document is blocked', () => {
  const result = auditSnapshot(snapshot({ applicationClaims: [{
    id: 'app-a', roomId: 'fake-room-1', bedspaceId: 'fake-room-1__bunk_1_upper',
    status: 'reserved',
  }] }));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'BLOCK');
});

test('guest application lifecycle states become pending or confirmed bedspace claims', () => {
  const result = auditSnapshot(snapshot({ guestApplications: [
    { id: 'private-app-pending', status: 'approved_awaiting_confirmation',
      assignedRoomId: 'fake-room-1', assignedBedspaceId: 'fake-room-1__bunk_1_upper',
      assignedBedNumber: 'A', assignedBunkNumber: 1, assignedPosition: 'upper',
      confirmationDeadlineAt: '2026-11-27T00:00:00.000Z' },
    { id: 'private-app-confirmed', status: 'confirmed_awaiting_move_in',
      assignedRoomId: 'fake-room-1', assignedBedspaceId: 'fake-room-1__bunk_1_lower',
      assignedBedNumber: 'B', assignedBunkNumber: 1, assignedPosition: 'lower' },
  ] }));
  assert.equal(result.documents[0].derivedOccupancy, 'pending_application');
  assert.equal(result.documents[1].derivedOccupancy, 'reserved');
  assert.equal(JSON.stringify(result).includes('private-app-'), false);
});

test('persisted application claim is blocked when the referenced application is absent', () => {
  const result = auditSnapshot(snapshot({
    bedspaces: [doc('fake-room-1__bunk_1_upper', {
      status: 'pending_application', applicationId: 'private-app',
      claimExpiresAt: '2026-11-27T00:00:00.000Z',
    })],
    guestApplications: [],
  }));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'BLOCK');
  assert.ok(result.conflicts.some((item) => item.code === 'APPLICATION_REFERENCE_MISSING_OR_MISMATCHED'));
  assert.equal(JSON.stringify(result).includes('private-app'), false);
});

test('matching persisted and application claim is preserved', () => {
  const result = auditSnapshot(snapshot({
    bedspaces: [doc('fake-room-1__bunk_1_upper', {
      status: 'pending_application', applicationId: 'private-app',
      claimExpiresAt: '2026-11-27T00:00:00.000Z',
    })],
    guestApplications: [{ id: 'private-app', status: 'approved_awaiting_confirmation',
      assignedRoomId: 'fake-room-1', assignedBedspaceId: 'fake-room-1__bunk_1_upper',
      assignedBedNumber: 'A', assignedBunkNumber: 1, assignedPosition: 'upper',
      confirmationDeadlineAt: '2026-11-27T00:00:00.000Z' }],
  }));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'PRESERVE');
  assert.equal(result.documents[0].derivedOccupancy, 'pending_application');
});

test('guest application location fields that disagree block every affected candidate', () => {
  const result = auditSnapshot(snapshot({
    guestApplications: [{ id: 'private-app', status: 'approved_awaiting_confirmation',
      assignedRoomId: 'fake-room-1', assignedBedspaceId: 'fake-room-1__bunk_1_upper',
      assignedBedNumber: 'B', assignedBunkNumber: 1, assignedPosition: 'lower',
      confirmationDeadlineAt: '2026-11-27T00:00:00.000Z' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'APPLICATION_BEDSPACE_FIELDS_DISAGREE'));
  assert.equal(actions(result)['fake-room-1__bunk_1_upper'], 'BLOCK');
  assert.equal(actions(result)['fake-room-1__bunk_1_lower'], 'BLOCK');
});

test('tenant profile assignment with no assignment document is flagged (Room 4/A regression)', () => {
  const result = auditSnapshot(snapshot({
    rooms: [{ id: 'room-4', roomNumber: 'Room 4', capacity: 6, status: 'available' }],
    tenants: [{ id: 'tenant-a', roomId: 'room-4', bedNumber: 'A', status: 'active' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'TENANT_ASSIGNMENT_RECORD_MISSING' &&
    item.roomId === 'room-4'));
  assert.equal(result.tenantAssignments[0].consistencyStatus, 'MISSING_ASSIGNMENT_RECORD');
  assert.equal(result.documents[0].action, 'FLAG');
  assert.equal(result.documents[0].derivedOccupancy, 'occupied');
});

test('tenant assignment reconciliation reports room and bed mismatches', () => {
  const result = auditSnapshot(snapshot({
    rooms: [
      { id: 'room-a', roomNumber: 'Room A', capacity: 2, status: 'available' },
      { id: 'room-b', roomNumber: 'Room B', capacity: 2, status: 'available' },
    ],
    tenants: [{ id: 'tenant-a', roomId: 'room-a', bedNumber: 'A', status: 'active' }],
    roomBedAssignments: [{ id: 'assignment-a', roomId: 'room-b', tenantId: 'tenant-a', bedNumber: 'B' }],
  }));
  assert.ok(result.conflicts.some((item) => item.code === 'PROFILE_RESERVATION_MISMATCH'));
  assert.equal(result.tenantAssignments[0].consistencyStatus, 'LOCATION_MISMATCH');
});

test('converted application must resolve to its tenant and assigned room/bed', () => {
  const matching = auditSnapshot(snapshot({
    tenants: [{ id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'B', status: 'active' }],
    roomBedAssignments: [{ id: 'assignment-a', roomId: 'fake-room-1', tenantId: 'tenant-a', bedNumber: 'B' }],
    guestApplications: [{ id: 'application-a', status: 'converted', conversionState: 'complete',
      convertedTenantId: 'tenant-a', assignedRoomId: 'fake-room-1', assignedBedNumber: 'B' }],
  }));
  assert.equal(matching.applicationReconciliation[0].consistencyStatus, 'MATCHED');

  const mismatch = auditSnapshot(snapshot({
    tenants: [{ id: 'tenant-a', roomId: 'fake-room-1', bedNumber: 'A', status: 'active' }],
    guestApplications: [{ id: 'application-a', status: 'converted', conversionState: 'complete',
      convertedTenantId: 'tenant-a', assignedRoomId: 'fake-room-1', assignedBedNumber: 'B' }],
  }));
  assert.ok(mismatch.conflicts.some((item) => item.code === 'CONVERTED_APPLICATION_LOCATION_MISMATCH'));
  assert.equal(mismatch.applicationReconciliation[0].consistencyStatus,
    'APPLICATION_TENANT_LOCATION_MISMATCH');
});

test('converted application with a missing tenant is blocked', () => {
  const result = auditSnapshot(snapshot({ guestApplications: [{
    id: 'application-a', status: 'converted', conversionState: 'complete',
    convertedTenantId: 'missing-tenant',
  }] }));
  assert.ok(result.conflicts.some((item) => item.code === 'CONVERTED_TENANT_MISSING'));
});

test('target design reports 23 bunks and 46 bedspaces, including absent rooms', () => {
  const result = auditSnapshot(snapshot({
    evidenceMetadata: {
      roomCollectionComplete: true,
      ownerReportedAbsentRooms: ['Room 6', 'Room 7'],
    },
    rooms: [
      { id: 'r1', roomNumber: 'Room 1', capacity: 2, status: 'available' },
      { id: 'r2', roomNumber: 'Room 2', capacity: 3, status: 'available' },
      { id: 'r3', roomNumber: 'Room 3', capacity: 6, status: 'available' },
      { id: 'r4', roomNumber: 'Room 4', capacity: 2, status: 'available' },
      { id: 'r5', roomNumber: 'Room 5', capacity: 6, status: 'available' },
    ],
  }));
  assert.equal(result.summary.targetRoomCount, 7);
  assert.equal(result.summary.targetBunks, 23);
  assert.equal(result.summary.targetBedspaces, 46);
  assert.equal(result.summary.targetBedspacesForReportedRooms, 32);
  assert.equal(result.summary.reportedCapacityDifference, -13);
  assert.equal(result.summary.targetCapacityDifferenceAgainstObserved, -27);
  assert.equal(result.summary.missingTargetRooms, 2);
  assert.equal(result.summary.missingTargetBedspaces, 14);
  assert.deepEqual(result.targetRooms.map((room) => [room.targetBunks, room.targetBedspaces]), [
    [3, 6], [3, 6], [4, 8], [3, 6], [3, 6], [4, 8], [3, 6],
  ]);
  assert.equal(result.targetRooms[5].recordStatus, 'OWNER_REPORTED_ABSENT');
});

test('target layouts are comparisons only; generated candidates follow stored bedspace capacity', () => {
  const result = auditSnapshot(snapshot({
    rooms: [{ id: 'r3', roomNumber: 'Room 3', capacity: 6, status: 'available' }],
  }));
  assert.equal(result.documents.length, 6);
  assert.equal(result.rooms[0].actualCapacity, 6);
  assert.equal(result.rooms[0].capacityUnit, 'individual bedspaces');
  assert.equal(result.targetRooms[2].targetBunks, 4);
  assert.equal(result.targetRooms[2].targetBedspaces, 8);
});

test('production planner capacity increase is additive and keeps deterministic IDs', () => {
  const existing = expectedRoomBedspaces('room-a', 'Room A', 6)
    .map((item) => ({ ...item, data: { ...item.data, status: 'available' } }));
  const plan = planRoomBedspaceSync({
    roomId: 'room-a', roomNumber: 'Room A', capacity: 8, existing,
  });
  assert.equal(plan.create.length, 2);
  assert.deepEqual(plan.remove, []);
  assert.equal(existing[0].id, 'room-a__bunk_1_upper');
});

test('production planner rejects capacity decrease through occupied or reserved spaces', () => {
  const base = expectedRoomBedspaces('room-a', 'Room A', 8);
  const existing = base.map((item, index) => ({
    ...item,
    data: {
      ...item.data,
      status: index === 7 ? 'reserved' : 'available',
      ...(index === 7 ? { applicationId: 'app-a' } : {}),
    },
  }));
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'room-a', roomNumber: 'Room A', capacity: 6,
    existing, protectedBedLabels: ['H'],
  }), /protected bedspace/);
  assert.throws(() => planRoomBedspaceSync({
    roomId: 'room-a', roomNumber: 'Room A', capacity: 6,
    existing: base.map((item) => ({ ...item, data: { ...item.data, status: 'available' } })),
    protectedBedLabels: ['H'],
  }), /protected bedspace/);
});

test('Phase 6.0.6 owner evidence reconciles bidirectionally with corrected exact IDs', () => {
  const evidence = JSON.parse(fs.readFileSync(
    path.join(__dirname, 'bedspace_inventory_snapshot.phase6_0_6.json'), 'utf8'));
  const result = auditSnapshot(evidence);
  assert.equal(result.inputValidation.status, 'VALID');
  assert.equal(result.summary.totalActualCapacity, 19);
  assert.equal(result.summary.targetBunks, 23);
  assert.equal(result.summary.targetBedspaces, 46);
  assert.equal(result.summary.create, 6);
  assert.equal(result.summary.flag, 13);
  assert.equal(result.summary.block, 0);
  assert.ok(result.conflicts.some((item) =>
    item.code === 'TENANT_ASSIGNMENT_RECORD_MISSING' && item.roomId === 'RMpFDKzaKUiHAQ3oquZV'));
  assert.equal(result.tenantAssignments.find((item) =>
    item.roomId === 'RMpFDKzaKUiHAQ3oquZV' && item.bedNumber === 'A')
    .consistencyStatus, 'MISSING_ASSIGNMENT_RECORD');
  assert.equal(result.applicationReconciliation.find((item) =>
    item.applicationId === 'application-002').consistencyStatus, 'MATCHED');
  assert.equal(result.targetRooms.find((item) => item.roomNumber === 'Room 6').recordStatus,
    'OWNER_REPORTED_ABSENT');
  assert.equal(result.documents.some((item) => item.id.startsWith('LXk2194QpsHZHioGQTFZ__')), true);
  assert.equal(result.documents.some((item) => item.id.startsWith('LXk2194QpsHZHiOGQTFZ__')), false);
  assert.equal(JSON.stringify(result).includes('Et8SKBEk4MCNfp98oSFGo4t7g963'), false);
});
