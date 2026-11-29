'use strict';

// Offline-only audit. This module intentionally imports only pure helpers from
// the Functions source; it never imports Firebase SDKs or reads credentials.
const fs = require('node:fs');
const path = require('node:path');
const {
  bedspaceIdForLabel,
  expectedRoomBedspaces,
  planRoomBedspaceSync,
} = require('../functions/bedspace_inventory');
const {
  canonicalBedLabel,
  reservingTenantStatuses,
} = require('../functions/room_bed_integrity');

const TARGET_LAYOUT = [
  { roomNumber: 'Room 1', bunks: 3, bedspaces: 6 },
  { roomNumber: 'Room 2', bunks: 3, bedspaces: 6 },
  { roomNumber: 'Room 3', bunks: 4, bedspaces: 8 },
  { roomNumber: 'Room 4', bunks: 3, bedspaces: 6 },
  { roomNumber: 'Room 5', bunks: 3, bedspaces: 6 },
  { roomNumber: 'Room 6', bunks: 4, bedspaces: 8 },
  { roomNumber: 'Room 7', bunks: 3, bedspaces: 6 },
];
const EXPECTED_LAYOUT = new Map(TARGET_LAYOUT.map((room) => [
  room.roomNumber.match(/\d+/)[0], room,
]));
const VALID_INVENTORY_STATUSES = new Set([
  'available', 'unavailable', 'pending_application', 'reserved',
]);
const CLAIM_STATUSES = new Set(['pending_application', 'reserved']);
const CLAIMING_APPLICATION_STATES = new Map([
  ['approved_awaiting_confirmation', 'pending_application'],
  ['confirmed_awaiting_move_in', 'reserved'],
]);
const TENANT_STATUSES = new Set([
  'active', 'pending', 'temporary_away', 'inactive', 'moved_out',
]);

function issue(severity, code, message, scope = {}) {
  return { severity, code, message, ...scope };
}

function isRecord(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function nonEmptyString(value) {
  return typeof value === 'string' && value.trim().length > 0;
}

function roomExpectedCapacity(roomNumber) {
  const match = /^\s*room\s+(\d+)\s*$/i.exec(roomNumber);
  return match ? EXPECTED_LAYOUT.get(match[1])?.bedspaces ?? null : null;
}

function roomExpectedBunks(roomNumber) {
  const match = /^\s*room\s+(\d+)\s*$/i.exec(roomNumber);
  return match ? EXPECTED_LAYOUT.get(match[1])?.bunks ?? null : null;
}

function emptyReport(errors = []) {
  return {
    schemaVersion: 1,
    verdict: 'NOT SAFE TO INITIALIZE',
    inputValidation: { status: 'ERROR', errors, warnings: [] },
    summary: {
      totalRooms: 0, totalActualCapacity: 0, totalExpectedCapacity: 0,
      totalCandidateBedspaces: 0, existingBedspaceRecords: 0,
      missingRecords: 0, create: 0, preserve: 0, flag: 0, block: 0,
      occupied: 0, reserved: 0, unavailable: 0, conflictCount: 0,
      targetRoomCount: TARGET_LAYOUT.length, targetBunks: 23,
      targetBedspaces: 46, missingTargetRooms: 0,
      targetBedspacesForReportedRooms: 0, reportedCapacityDifference: 0,
      targetCapacityDifferenceAgainstObserved: 0, missingTargetBedspaces: 0,
    },
    rooms: [],
    documents: [],
    assignments: [],
    tenantAssignments: [],
    applicationReconciliation: [],
    targetRooms: [],
    initializerBehavior: {
      source: 'functions/index.js:initializeRoomBedspaces',
      createsMissingWithStatus: 'available',
      removesRecords: false,
      incrementsAssignmentVersionEveryCall: true,
      invoked: false,
      authorizationGranted: false,
    },
    conflicts: errors.map((message) => issue('ERROR', 'INPUT_INVALID', message)),
  };
}

function validateSnapshot(snapshot) {
  const errors = [];
  const warnings = [];
  if (!isRecord(snapshot)) return { errors: ['Root JSON value must be an object.'], warnings };

  for (const key of ['rooms', 'tenants', 'roomBedAssignments']) {
    if (!Array.isArray(snapshot[key])) errors.push(`"${key}" must be an array.`);
  }
  for (const key of ['bedspaces', 'applicationClaims', 'guestApplications']) {
    if (snapshot[key] !== undefined && !Array.isArray(snapshot[key])) {
      errors.push(`"${key}" must be an array when provided.`);
    }
  }
  if (snapshot.evidenceMetadata !== undefined && !isRecord(snapshot.evidenceMetadata)) {
    errors.push('"evidenceMetadata" must be an object when provided.');
  }
  if (!Array.isArray(snapshot.rooms) || !Array.isArray(snapshot.tenants) ||
      !Array.isArray(snapshot.roomBedAssignments)) {
    return { errors, warnings };
  }
  if (snapshot.rooms.length === 0) errors.push('At least one room record is required.');
  if (snapshot.asOf !== undefined &&
      (typeof snapshot.asOf !== 'string' || !Number.isFinite(Date.parse(snapshot.asOf)))) {
    errors.push('"asOf" must be a valid ISO-8601 timestamp when provided.');
  }

  const checks = [
    ['rooms', snapshot.rooms, (row, i) => {
      if (!nonEmptyString(row?.id)) errors.push(`rooms[${i}].id is required.`);
      if (!nonEmptyString(row?.roomNumber)) errors.push(`rooms[${i}].roomNumber is required.`);
      if (!Number.isInteger(row?.capacity) || row.capacity < 1 || row.capacity > 499) {
        errors.push(`rooms[${i}].capacity must be an integer from 1 to 499.`);
      }
    }],
    ['tenants', snapshot.tenants, (row, i) => {
      if (!nonEmptyString(row?.id)) errors.push(`tenants[${i}].id is required.`);
      for (const field of ['roomId', 'bedNumber']) {
        if (row?.[field] !== undefined && row[field] !== null && !nonEmptyString(row[field])) {
          errors.push(`tenants[${i}].${field} must be a non-empty string when provided.`);
        }
      }
      if (row?.status !== undefined && !TENANT_STATUSES.has(row.status)) {
        warnings.push(`tenants[${i}].status is not recognized by current assignment logic.`);
      }
      if (row?.active !== undefined && typeof row.active !== 'boolean') {
        errors.push(`tenants[${i}].active must be boolean when provided.`);
      }
    }],
    ['roomBedAssignments', snapshot.roomBedAssignments, (row, i) => {
      for (const field of ['id', 'roomId', 'tenantId', 'bedNumber']) {
        if (!nonEmptyString(row?.[field])) errors.push(`roomBedAssignments[${i}].${field} is required.`);
      }
    }],
    ['bedspaces', snapshot.bedspaces || [], (row, i) => {
      if (!nonEmptyString(row?.id)) errors.push(`bedspaces[${i}].id is required.`);
      for (const field of ['roomId', 'roomNumber', 'legacyBedNumber']) {
        if (row?.[field] !== undefined && row[field] !== null && !nonEmptyString(row[field])) {
          errors.push(`bedspaces[${i}].${field} must be a non-empty string when provided.`);
        }
      }
      if (row?.bunkNumber !== undefined &&
          (!Number.isInteger(row.bunkNumber) || row.bunkNumber < 1)) {
        warnings.push(`bedspaces[${i}].bunkNumber is invalid.`);
      }
      if (row?.position !== undefined && !['upper', 'lower'].includes(row.position)) {
        warnings.push(`bedspaces[${i}].position must be upper or lower.`);
      }
      if (row?.status !== undefined && !VALID_INVENTORY_STATUSES.has(row.status)) {
        warnings.push(`bedspaces[${i}].status is not valid in the current persistent schema.`);
      }
    }],
    ['applicationClaims', snapshot.applicationClaims || [], (row, i) => {
      if (!nonEmptyString(row?.id)) errors.push(`applicationClaims[${i}].id is required.`);
      if (!nonEmptyString(row?.roomId)) errors.push(`applicationClaims[${i}].roomId is required.`);
      if (!nonEmptyString(row?.status)) errors.push(`applicationClaims[${i}].status is required.`);
      if (row?.expiresAt !== undefined && row.expiresAt !== null &&
          (typeof row.expiresAt !== 'string' || !Number.isFinite(Date.parse(row.expiresAt)))) {
        warnings.push(`applicationClaims[${i}].expiresAt is invalid.`);
      }
    }],
    ['guestApplications', snapshot.guestApplications || [], (row, i) => {
      if (!nonEmptyString(row?.id)) errors.push(`guestApplications[${i}].id is required.`);
      if (!nonEmptyString(row?.status)) {
        errors.push(`guestApplications[${i}].status is required.`);
      }
      for (const field of ['assignedRoomId', 'assignedBedspaceId', 'assignedBedNumber', 'convertedTenantId']) {
        if (row?.[field] !== undefined && row[field] !== null && !nonEmptyString(row[field])) {
          errors.push(`guestApplications[${i}].${field} must be a non-empty string when provided.`);
        }
      }
      if (row?.assignedBunkNumber !== undefined && row.assignedBunkNumber !== null &&
          (!Number.isInteger(row.assignedBunkNumber) || row.assignedBunkNumber < 1)) {
        warnings.push(`guestApplications[${i}].assignedBunkNumber is invalid.`);
      }
      if (row?.assignedPosition !== undefined && row.assignedPosition !== null &&
          !['upper', 'lower'].includes(row.assignedPosition)) {
        warnings.push(`guestApplications[${i}].assignedPosition must be upper or lower.`);
      }
      if (row?.confirmationDeadlineAt !== undefined && row.confirmationDeadlineAt !== null &&
          (typeof row.confirmationDeadlineAt !== 'string' ||
            !Number.isFinite(Date.parse(row.confirmationDeadlineAt)))) {
        warnings.push(`guestApplications[${i}].confirmationDeadlineAt is invalid.`);
      }
    }],
  ];

  for (const [name, rows, check] of checks) {
    const ids = new Set();
    rows.forEach((row, index) => {
      if (!isRecord(row)) {
        errors.push(`${name}[${index}] must be an object.`);
        return;
      }
      check(row, index);
      const id = row.id;
      if (nonEmptyString(id)) {
        if (ids.has(id)) errors.push(`${name} contains duplicate document ID "${id}".`);
        ids.add(id);
      }
    });
  }

  const roomIds = new Set();
  for (const room of snapshot.rooms) {
    if (!nonEmptyString(room?.id)) continue;
    if (roomIds.has(room.id)) errors.push(`rooms contains duplicate document ID "${room.id}".`);
    roomIds.add(room.id);
  }
  return { errors, warnings };
}

function auditSnapshot(snapshot) {
  const validation = validateSnapshot(snapshot);
  if (validation.errors.length) {
    const report = emptyReport(validation.errors);
    report.inputValidation.warnings = validation.warnings;
    return report;
  }

  const conflicts = validation.warnings.map((message) =>
    issue('WARNING', 'INPUT_WARNING', message));
  const rooms = new Map(snapshot.rooms.map((room) => [room.id, room]));
  const tenantRows = new Map(snapshot.tenants.map((tenant) => [tenant.id, tenant]));
  const existingRows = snapshot.bedspaces || [];
  const bedspacesSnapshotSupplied = Array.isArray(snapshot.bedspaces);
  const docsById = new Map();
  const logicalDocs = new Map();
  const refs = new Map();
  const assignments = [];
  const roomPlans = new Map();
  const tenantLocations = new Map();
  const tenantProfileLocations = [];
  const reservationLocations = new Map();
  const blockedRoomIds = new Set();
  const flaggedRoomIds = new Set();
  const asOfMillis = snapshot.asOf ? Date.parse(snapshot.asOf) : null;

  function addConflict(severity, code, message, scope = {}) {
    conflicts.push(issue(severity, code, message, scope));
    if (scope.bedspaceId) {
      const bucket = refBucket(scope.bedspaceId);
      bucket.issues.push(message);
      if (severity === 'BLOCK') bucket.blocks.push(message);
      else if (severity === 'FLAG') bucket.flags.push(message);
    }
    else if (scope.roomId && severity === 'BLOCK') blockedRoomIds.add(scope.roomId);
    else if (scope.roomId && severity === 'FLAG') flaggedRoomIds.add(scope.roomId);
  }

  function refBucket(id) {
    if (!refs.has(id)) refs.set(id, {
      tenants: [], reservations: [], claims: [], issues: [], blocks: [], flags: [],
    });
    return refs.get(id);
  }

  function mapLegacy(roomId, bedNumber, source, sourceId, tenantId = null) {
    const room = rooms.get(roomId);
    if (!room) {
      addConflict('BLOCK', 'MISSING_ROOM', `${source} references a room that does not exist.`,
        { sourceId, roomId });
      return null;
    }
    const canonical = canonicalBedLabel(room.capacity, bedNumber);
    if (!canonical) {
      addConflict('BLOCK', 'BED_OUTSIDE_CAPACITY',
        `${source} bed label "${bedNumber}" is invalid or exceeds Room ${room.roomNumber} capacity.`,
        { sourceId, roomId });
      return null;
    }
    let id;
    try { id = bedspaceIdForLabel(roomId, canonical); }
    catch {
      addConflict('BLOCK', 'INVALID_BED_LABEL', `${source} bed label cannot map to a canonical bedspace.`,
        { sourceId, roomId });
      return null;
    }
    return { id, room, canonical };
  }

  function normalizeTenantStatus(tenant) {
    if (typeof tenant.status === 'string' && tenant.status.length) return tenant.status;
    if (tenant.active === true) return 'active';
    if (tenant.active === false) return 'inactive';
    return null;
  }

  for (const room of rooms.values()) {
    const expected = roomExpectedCapacity(room.roomNumber);
    const plan = {
      room, expectedCapacity: expected, candidates: [], conflicts: [],
      existingCount: 0, missingCount: 0, assignedTenants: 0,
      reservations: 0, safe: true,
    };
    roomPlans.set(room.id, plan);
    if (expected !== null && room.capacity !== expected) {
      addConflict('FLAG', 'EXPECTED_CAPACITY_MISMATCH',
        `Room ${room.roomNumber} capacity is ${room.capacity}; reference layout expects ${expected}.`,
        { roomId: room.id });
    }
    if (room.status !== undefined && room.status !== 'available' && room.status !== 'maintenance') {
      addConflict('FLAG', 'UNKNOWN_ROOM_STATUS', `Room ${room.roomNumber} has an unrecognized status.`,
        { roomId: room.id });
    }
    if (room.status === 'maintenance') {
      addConflict('FLAG', 'ROOM_MAINTENANCE', `Room ${room.roomNumber} is in maintenance.`,
        { roomId: room.id });
    }
  }

  const roomsByNumber = new Map();
  for (const room of rooms.values()) {
    const normalized = room.roomNumber.trim().toLowerCase();
    if (!roomsByNumber.has(normalized)) roomsByNumber.set(normalized, []);
    roomsByNumber.get(normalized).push(room);
  }
  for (const matches of roomsByNumber.values()) {
    if (matches.length > 1) {
      for (const room of matches) addConflict('FLAG', 'DUPLICATE_ROOM_NUMBER',
        `Room number "${room.roomNumber}" is used by multiple room documents.`, { roomId: room.id });
    }
  }

  // Reconcile tenant profile assignments. The source occupancy logic treats
  // active, pending, and temporary_away tenants as reserving a bed.
  for (const tenant of tenantRows.values()) {
    const hasRoom = nonEmptyString(tenant.roomId);
    const hasBed = nonEmptyString(tenant.bedNumber);
    if (!hasRoom && !hasBed) continue;
    if (!hasRoom || !hasBed) {
      addConflict('FLAG', 'INCOMPLETE_TENANT_ASSIGNMENT',
        'Tenant profile has only one of roomId/bedNumber.', { tenantId: tenant.id });
      continue;
    }
    const location = mapLegacy(tenant.roomId, tenant.bedNumber, 'Tenant profile', tenant.id, tenant.id);
    if (!location) continue;
    const status = normalizeTenantStatus(tenant);
    const reserves = status ? reservingTenantStatuses.has(status) : false;
    const info = { tenantId: tenant.id, roomId: tenant.roomId, bedNumber: location.canonical,
      status, source: 'tenant_profile', reserves };
    if (!tenantLocations.has(tenant.id)) tenantLocations.set(tenant.id, []);
    tenantLocations.get(tenant.id).push(info);
    tenantProfileLocations.push({ ...info, canonicalBedspaceId: location.id });
    if (reserves) refBucket(location.id).tenants.push(info);
    else if (!status) {
      addConflict('FLAG', 'UNKNOWN_TENANT_STATUS',
        'Assigned tenant has no recognized status; occupancy cannot be safely classified.',
        { roomId: tenant.roomId, bedspaceId: location.id, tenantId: tenant.id });
    } else {
      addConflict('FLAG', 'INACTIVE_TENANT_ASSIGNMENT',
        `Tenant status "${status}" has an assignment that needs review.`,
        { roomId: tenant.roomId, bedspaceId: location.id, tenantId: tenant.id });
    }
  }

  // Reservation documents are authoritative claims even if the Tenant profile
  // is missing. Matching profile+reservation records are one logical owner.
  for (const assignment of snapshot.roomBedAssignments) {
    const location = mapLegacy(assignment.roomId, assignment.bedNumber,
      'roomBedAssignments', assignment.id, assignment.tenantId);
    const tenant = tenantRows.get(assignment.tenantId);
    const entry = {
      documentId: assignment.id, roomId: assignment.roomId, tenantId: assignment.tenantId,
      bedNumber: assignment.bedNumber, canonicalBedspaceId: location?.id ?? null,
      bunkNumber: location ? Number(/__bunk_(\d+)_/.exec(location.id)?.[1]) : null,
      position: location ? /_(upper|lower)$/.exec(location.id)?.[1] : null,
      mappingStatus: location ? 'MAPPED' : 'BLOCKED', conflictStatus: 'NONE',
    };
    assignments.push(entry);
    if (!location) {
      entry.conflictStatus = 'BLOCKED';
      continue;
    }
    const info = { tenantId: assignment.tenantId, roomId: assignment.roomId,
      bedNumber: location.canonical, source: 'roomBedAssignments', documentId: assignment.id };
    if (!reservationLocations.has(assignment.tenantId)) reservationLocations.set(assignment.tenantId, []);
    reservationLocations.get(assignment.tenantId).push(info);
    refBucket(location.id).reservations.push(info);
    if (!tenant) {
      entry.conflictStatus = 'FLAG';
      addConflict('FLAG', 'MISSING_TENANT',
        'Reservation references a tenant document that is missing; reservation still claims the bed.',
        { roomId: assignment.roomId, bedspaceId: location.id, sourceId: assignment.id,
          tenantId: assignment.tenantId });
    } else if (!tenant.roomId && !tenant.bedNumber) {
      entry.conflictStatus = 'FLAG';
      addConflict('FLAG', 'ASSIGNMENT_TENANT_PROFILE_UNASSIGNED',
        'Assignment references a tenant whose profile has no room/bed assignment.',
        { roomId: assignment.roomId, bedspaceId: location.id, sourceId: assignment.id,
          tenantId: assignment.tenantId });
    } else if (!tenant.roomId || !tenant.bedNumber) {
      entry.conflictStatus = 'BLOCKED';
      addConflict('BLOCK', 'ASSIGNMENT_TENANT_PROFILE_INCOMPLETE',
        'Assignment references a tenant whose profile has an incomplete room/bed assignment.',
        { roomId: assignment.roomId, bedspaceId: location.id, sourceId: assignment.id,
          tenantId: assignment.tenantId });
    } else {
      const matching = tenant.roomId === assignment.roomId &&
        canonicalBedLabel(location.room.capacity, tenant.bedNumber)?.toLowerCase() ===
          location.canonical.toLowerCase();
      if (!matching) {
        entry.conflictStatus = 'BLOCKED';
        addConflict('BLOCK', 'PROFILE_RESERVATION_MISMATCH',
          'Tenant profile and roomBedAssignments point to different beds.',
          { roomId: assignment.roomId, bedspaceId: location.id, sourceId: assignment.id,
            tenantId: assignment.tenantId });
      }
    }
  }

  // Reconcile in the opposite direction too: a profile assignment without a
  // corresponding roomBedAssignments document can otherwise look occupied
  // while the authoritative assignment collection silently omits it.
  const tenantAssignments = tenantProfileLocations.map((profile) => {
    const related = snapshot.roomBedAssignments.filter((assignment) =>
      assignment.tenantId === profile.tenantId);
    const matching = related.filter((assignment) => {
      if (assignment.roomId !== profile.roomId) return false;
      const room = rooms.get(profile.roomId);
      const assignmentLabel = room && canonicalBedLabel(room.capacity, assignment.bedNumber);
      return assignmentLabel?.toLowerCase() === profile.bedNumber.toLowerCase();
    });
    let consistencyStatus = 'MATCHED';
    if (related.length === 0) {
      consistencyStatus = 'MISSING_ASSIGNMENT_RECORD';
      addConflict('FLAG', 'TENANT_ASSIGNMENT_RECORD_MISSING',
        'Tenant profile has a room/bed assignment but no corresponding roomBedAssignments document.',
        { roomId: profile.roomId, bedspaceId: profile.canonicalBedspaceId,
          tenantId: profile.tenantId });
    } else if (matching.length < related.length && matching.length > 0) {
      consistencyStatus = 'LOCATION_MISMATCH';
      // The assignment-to-tenant pass reports the concrete mismatching row.
    } else if (matching.length === 0) {
      consistencyStatus = 'LOCATION_MISMATCH';
      // The assignment-to-tenant pass reports the concrete mismatching row.
    } else if (matching.length > 1) {
      consistencyStatus = 'DUPLICATE_ASSIGNMENT_RECORDS';
    }
    return {
      tenantId: profile.tenantId,
      roomId: profile.roomId,
      roomNumber: rooms.get(profile.roomId)?.roomNumber ?? null,
      bedNumber: profile.bedNumber,
      status: profile.status,
      canonicalBedspaceId: profile.canonicalBedspaceId,
      assignmentDocumentIds: related.map((assignment) => assignment.id),
      consistencyStatus,
    };
  });

  for (const [tenantId, locations] of tenantLocations) {
    const distinct = new Set(locations.map((item) => `${item.roomId}\0${item.bedNumber.toLowerCase()}`));
    if (distinct.size > 1) {
      for (const item of locations) addConflict('BLOCK', 'DUPLICATE_TENANT_ASSIGNMENT',
        'One tenant profile is associated with multiple room/bed locations.',
        { roomId: item.roomId, tenantId });
    }
  }
  for (const [tenantId, locations] of reservationLocations) {
    const distinct = new Set(locations.map((item) => `${item.roomId}\0${item.bedNumber.toLowerCase()}`));
    if (locations.length > 1 || distinct.size > 1) {
      for (const item of locations) addConflict('BLOCK', 'DUPLICATE_TENANT_RESERVATION',
        'Tenant has multiple roomBedAssignments records.',
        { roomId: item.roomId, bedspaceId: mapLegacy(item.roomId, item.bedNumber,
          'roomBedAssignments', tenantId)?.id, tenantId });
    }
  }

  for (const assignment of assignments) {
    if (assignment.canonicalBedspaceId) {
      const bucket = refs.get(assignment.canonicalBedspaceId);
      const owners = new Set(bucket.reservations.map((item) => item.tenantId));
      if (owners.size > 1) {
        assignment.conflictStatus = 'BLOCKED';
        addConflict('BLOCK', 'DUPLICATE_BED_ASSIGNMENT',
          'Multiple tenants are assigned or reserved for the same bedspace.',
          { roomId: assignment.roomId, bedspaceId: assignment.canonicalBedspaceId });
      }
    }
  }

  const asOf = asOfMillis;
  const claims = [...(snapshot.applicationClaims || [])];
  for (const application of snapshot.guestApplications || []) {
    const claimStatus = CLAIMING_APPLICATION_STATES.get(application.status);
    if (!claimStatus) continue;
    const applicationRoom = rooms.get(application.assignedRoomId);
    const locationIds = [];
    const malformedLocation =
      (application.assignedBunkNumber != null &&
        (!Number.isInteger(application.assignedBunkNumber) || application.assignedBunkNumber < 1)) ||
      (application.assignedPosition != null &&
        !['upper', 'lower'].includes(application.assignedPosition)) ||
      ((application.assignedBunkNumber == null) !== (application.assignedPosition == null));
    if (nonEmptyString(application.assignedBedspaceId)) {
      locationIds.push(application.assignedBedspaceId);
    }
    if (applicationRoom && Number.isInteger(application.assignedBunkNumber) &&
        ['upper', 'lower'].includes(application.assignedPosition)) {
      locationIds.push(`${application.assignedRoomId}__bunk_${application.assignedBunkNumber}_${application.assignedPosition}`);
    }
    if (applicationRoom && nonEmptyString(application.assignedBedNumber)) {
      const mapped = mapLegacy(application.assignedRoomId, application.assignedBedNumber,
        'Guest application', application.id);
      if (mapped) locationIds.push(mapped.id);
    }
    const distinctLocationIds = [...new Set(locationIds)];
    if (malformedLocation) {
      addConflict('BLOCK', 'APPLICATION_BEDSPACE_FIELDS_INVALID',
        'Guest application bunk/position fields are invalid or incomplete.',
        { roomId: application.assignedRoomId,
          bedspaceId: application.assignedBedspaceId || distinctLocationIds[0],
          applicationId: application.id });
    }
    if (distinctLocationIds.length > 1) {
      for (const bedspaceId of distinctLocationIds) {
        addConflict('BLOCK', 'APPLICATION_BEDSPACE_FIELDS_DISAGREE',
          'Guest application bedspace ID, bunk/position, and legacy label do not agree.',
          { roomId: application.assignedRoomId, bedspaceId, applicationId: application.id });
      }
    }
    claims.push({
      id: application.id,
      roomId: application.assignedRoomId,
      bedspaceId: application.assignedBedspaceId,
      bunkNumber: application.assignedBunkNumber,
      position: application.assignedPosition,
      legacyBedNumber: application.assignedBedNumber,
      status: claimStatus,
      expiresAt: application.confirmationDeadlineAt,
      source: 'guest_application',
    });
  }
  for (const claim of claims) {
    let bedspaceId = claim.bedspaceId;
    if (!bedspaceId && nonEmptyString(claim.legacyBedNumber)) {
      bedspaceId = mapLegacy(claim.roomId, claim.legacyBedNumber,
        'Application claim', claim.id)?.id;
    }
    if (!bedspaceId && Number.isInteger(claim.bunkNumber) &&
        ['upper', 'lower'].includes(claim.position)) {
      bedspaceId = `${claim.roomId}__bunk_${claim.bunkNumber}_${claim.position}`;
    }
    const room = rooms.get(claim.roomId);
    if (!room) {
      addConflict('BLOCK', 'CLAIM_MISSING_ROOM', 'Application claim references a missing room.',
        { sourceId: claim.id, roomId: claim.roomId });
      continue;
    }
    const status = claim.status;
    if (!CLAIM_STATUSES.has(status)) {
      addConflict('BLOCK', 'INVALID_CLAIM_STATUS', 'Application claim status is missing or unsupported.',
        { sourceId: claim.id, roomId: claim.roomId, bedspaceId });
    }
    const validClaimLocation = bedspaceId && expectedRoomBedspaces(
      room.id, room.roomNumber, room.capacity,
    ).some((candidate) => candidate.id === bedspaceId);
    if (!validClaimLocation) {
      addConflict('BLOCK', 'INVALID_CLAIM_LOCATION', 'Application claim has no valid canonical bedspace location.',
        { sourceId: claim.id, roomId: claim.roomId });
      continue;
    }
    const bucket = refBucket(bedspaceId);
    if (!CLAIM_STATUSES.has(status)) {
      bucket.issues.push('Application claim status is invalid.');
      bucket.blocks.push('Application claim status is invalid.');
    }
    let expiration = 'not provided';
    if (claim.expiresAt) {
      if (!Number.isFinite(Date.parse(claim.expiresAt))) {
        expiration = 'invalid timestamp';
        addConflict('FLAG', 'CLAIM_EXPIRATION_INVALID',
          'Claim expiration timestamp is invalid.',
          { roomId: claim.roomId, bedspaceId, sourceId: claim.id });
      } else if (asOf === null) {
        expiration = 'not evaluated (asOf missing)';
        addConflict('FLAG', 'CLAIM_EXPIRATION_UNKNOWN',
          'Claim has an expiration but snapshot asOf was not provided.',
          { roomId: claim.roomId, bedspaceId, sourceId: claim.id });
      } else if (Date.parse(claim.expiresAt) <= asOf) {
        expiration = 'expired but still present';
        addConflict('BLOCK', 'EXPIRED_CLAIM_UNRELEASED',
          'Claim expiration is at or before snapshot asOf but the claim still exists.',
          { roomId: claim.roomId, bedspaceId, sourceId: claim.id });
      } else expiration = 'not expired at asOf';
    }
    bucket.claims.push({ applicationId: claim.id, roomId: claim.roomId,
      status, source: claim.source || 'application_claim', expiresAt: claim.expiresAt ?? null, expiration });
  }

  // A converted application must resolve to the converted Tenant record and
  // agree with its stored assignment where the application recorded a place.
  const applicationReconciliation = (snapshot.guestApplications || []).map((application) => {
    const converted = application.status === 'converted' ||
      application.conversionState === 'complete';
    const tenantId = application.convertedTenantId;
    const tenant = tenantId ? tenantRows.get(tenantId) : null;
    let consistencyStatus = 'NOT_CONVERTED';
    if (converted) {
      if (!tenantId) {
        consistencyStatus = 'MISSING_CONVERTED_TENANT_ID';
        addConflict('BLOCK', 'CONVERTED_APPLICATION_TENANT_ID_MISSING',
          'Converted application does not identify its converted tenant.',
          { applicationId: application.id, roomId: application.assignedRoomId });
      } else if (!tenant) {
        consistencyStatus = 'CONVERTED_TENANT_MISSING';
        addConflict('BLOCK', 'CONVERTED_TENANT_MISSING',
          'Converted application references a tenant document absent from the supplied snapshot.',
          { applicationId: application.id, tenantId, roomId: application.assignedRoomId });
      } else {
        const hasAppRoom = nonEmptyString(application.assignedRoomId);
        const hasAppBed = nonEmptyString(application.assignedBedNumber);
        if ((hasAppRoom || hasAppBed) && (!hasAppRoom || !hasAppBed)) {
          consistencyStatus = 'INCOMPLETE_APPLICATION_LOCATION';
          addConflict('BLOCK', 'CONVERTED_APPLICATION_LOCATION_INCOMPLETE',
            'Converted application has an incomplete assigned room/bed location.',
            { applicationId: application.id, tenantId, roomId: application.assignedRoomId });
        } else if (hasAppRoom) {
          const appRoom = rooms.get(application.assignedRoomId);
          const tenantLabel = appRoom
            ? canonicalBedLabel(appRoom.capacity, tenant.bedNumber) : null;
          const applicationLabel = appRoom
            ? canonicalBedLabel(appRoom.capacity, application.assignedBedNumber) : null;
          if (!appRoom || !tenantLabel || !applicationLabel) {
            consistencyStatus = 'INVALID_APPLICATION_LOCATION';
            addConflict('BLOCK', 'CONVERTED_APPLICATION_LOCATION_INVALID',
              'Converted application or tenant points to a missing room or invalid bed label.',
              { applicationId: application.id, tenantId,
                roomId: application.assignedRoomId });
          } else if (tenant.roomId !== application.assignedRoomId ||
              tenantLabel.toLowerCase() !== applicationLabel.toLowerCase()) {
            consistencyStatus = 'APPLICATION_TENANT_LOCATION_MISMATCH';
            addConflict('BLOCK', 'CONVERTED_APPLICATION_LOCATION_MISMATCH',
              'Converted application and tenant profile disagree on the assigned room/bed.',
              { applicationId: application.id, tenantId,
                roomId: application.assignedRoomId });
          } else {
            consistencyStatus = 'MATCHED';
          }
        } else {
          consistencyStatus = 'MATCHED';
        }
      }
    } else if (tenantId || application.conversionState === 'complete') {
      consistencyStatus = 'UNEXPECTED_CONVERSION_REFERENCE';
      addConflict('BLOCK', 'UNCONVERTED_APPLICATION_HAS_TENANT',
        'Application is not in a converted state but contains a converted tenant reference.',
        { applicationId: application.id, tenantId, roomId: application.assignedRoomId });
    }
    return {
      applicationId: application.id,
      status: application.status,
      conversionState: application.conversionState ?? null,
      convertedTenantId: tenantId ?? null,
      assignedRoomId: application.assignedRoomId ?? null,
      assignedBedNumber: application.assignedBedNumber ?? null,
      consistencyStatus,
    };
  });

  // Inventory records are allowlisted and indexed without echoing arbitrary
  // source fields, which may accidentally contain private data.
  for (const doc of existingRows) {
    docsById.set(doc.id, doc);
    if (nonEmptyString(doc.roomId) && Number.isInteger(doc.bunkNumber) &&
        ['upper', 'lower'].includes(doc.position)) {
      const key = `${doc.roomId}__bunk_${doc.bunkNumber}_${doc.position}`;
      if (!logicalDocs.has(key)) logicalDocs.set(key, []);
      logicalDocs.get(key).push(doc);
    }
  }

  const candidateDocs = [];
  for (const plan of roomPlans.values()) {
    if (!bedspacesSnapshotSupplied) {
      addConflict('FLAG', 'BEDSPACES_SNAPSHOT_OMITTED',
        'Bedspaces were not included in the supplied snapshot; existing inventory state is unknown.',
        { roomId: plan.room.id });
    }
    let expected;
    try {
      expected = expectedRoomBedspaces(plan.room.id, plan.room.roomNumber, plan.room.capacity);
    } catch (error) {
      addConflict('BLOCK', 'INVALID_ROOM_INVENTORY', error.message, { roomId: plan.room.id });
      continue;
    }
    let plannerError = null;
    try {
      planRoomBedspaceSync({
        roomId: plan.room.id,
        roomNumber: plan.room.roomNumber,
        capacity: plan.room.capacity,
        existing: existingRows.filter((row) => row.roomId === plan.room.id)
          .map((row) => ({ id: row.id, data: { ...row } })),
        allowRemoval: false,
      });
    } catch (error) {
      plannerError = error.message;
      addConflict('BLOCK', 'PLANNER_REJECTED_INVENTORY',
        `Existing inventory is not safely synchronizable: ${error.message}`,
        { roomId: plan.room.id });
    }

    for (const expectedDoc of expected) {
      const persisted = docsById.get(expectedDoc.id) || null;
      const bucket = refBucket(expectedDoc.id);
      const logical = logicalDocs.get(expectedDoc.id) || [];
      const matchingExisting = persisted;
      let derivedState = 'available';
      const tenantRefs = [...bucket.tenants];
      const reservationRefs = [...bucket.reservations];
      const applicationRefs = [...bucket.claims];
      if (persisted && CLAIM_STATUSES.has(persisted.status) &&
          nonEmptyString(persisted.applicationId) &&
          !applicationRefs.some((ref) => ref.applicationId === persisted.applicationId)) {
        applicationRefs.push({
          applicationId: persisted.applicationId,
          roomId: plan.room.id,
          status: persisted.status,
          source: 'bedspace_document',
          expiresAt: persisted.claimExpiresAt ?? null,
          expiration: 'derived from persisted claim',
        });
      }
      const tenantIds = new Set(tenantRefs.map((ref) => ref.tenantId));
      const reservationOwners = new Set(reservationRefs.map((ref) => ref.tenantId));
      const activeIds = new Set(tenantRefs.filter((ref) => ref.status === 'active')
        .map((ref) => ref.tenantId));
      const conflictingTenantClaims = tenantIds.size > 1 || reservationOwners.size > 1;
      if (activeIds.size) derivedState = 'occupied';
      else if (tenantRefs.length || reservationRefs.length) derivedState = 'reserved';
      else if (applicationRefs.some((ref) => ref.status === 'pending_application')) {
        derivedState = 'pending_application';
      } else if (applicationRefs.some((ref) => ref.status === 'reserved') &&
          derivedState === 'available') derivedState = 'reserved';
      else if (!tenantRefs.length && !reservationRefs.length &&
          persisted?.status === 'pending_application') derivedState = 'pending_application';
      else if (derivedState === 'available' && persisted?.status === 'reserved') derivedState = 'reserved';
      else if (persisted && !VALID_INVENTORY_STATUSES.has(persisted.status)) derivedState = 'unknown';
      if (matchingExisting?.status === 'unavailable' && derivedState === 'available') {
        derivedState = 'unavailable';
      } else if (plan.room.status === 'maintenance' && derivedState === 'available') {
        derivedState = 'unavailable';
      }

      const docConflicts = [...bucket.blocks];
      const docWarnings = [...bucket.flags];
      if (persisted && CLAIM_STATUSES.has(persisted.status) &&
          !Array.isArray(snapshot.guestApplications) &&
          !Array.isArray(snapshot.applicationClaims)) {
        const missingApplicationSnapshotWarning =
          'Application collection snapshot was omitted; persisted claim cannot be cross-checked.';
        docWarnings.push(missingApplicationSnapshotWarning);
        addConflict('FLAG', 'APPLICATION_SNAPSHOT_OMITTED',
          missingApplicationSnapshotWarning,
          { roomId: plan.room.id, bedspaceId: expectedDoc.id });
      }
      if (logical.length > 1) docConflicts.push('Multiple inventory documents describe the same logical bedspace.');
      if (persisted && (persisted.roomId !== plan.room.id ||
          persisted.roomNumber !== plan.room.roomNumber ||
          persisted.bunkNumber !== expectedDoc.data.bunkNumber ||
          persisted.position !== expectedDoc.data.position ||
          persisted.legacyBedNumber !== expectedDoc.data.legacyBedNumber)) {
        docConflicts.push('Existing document fields do not match the deterministic candidate.');
      }
      if (persisted && !VALID_INVENTORY_STATUSES.has(persisted.status)) {
        docConflicts.push(`Unsupported stored status "${String(persisted.status)}".`);
      }
      if (persisted && CLAIM_STATUSES.has(persisted.status) &&
          !nonEmptyString(persisted.applicationId)) {
        docConflicts.push('Claim status is present but applicationId is missing.');
      }
      if (persisted && CLAIM_STATUSES.has(persisted.status) && persisted.tenantId != null) {
        docConflicts.push('Application-claimed inventory unexpectedly contains tenantId.');
      }
      if (persisted && applicationRefs.length) {
        const claimIds = new Set(applicationRefs.map((ref) => ref.applicationId));
        if (!CLAIM_STATUSES.has(persisted.status) || !claimIds.has(persisted.applicationId)) {
          docConflicts.push('Application record and persisted bedspace claim disagree.');
        }
      }
      if (persisted && CLAIM_STATUSES.has(persisted.status) &&
          nonEmptyString(persisted.applicationId) &&
          (Array.isArray(snapshot.guestApplications) || Array.isArray(snapshot.applicationClaims))) {
        const externalClaims = bucket.claims.filter((ref) =>
          ref.applicationId === persisted.applicationId);
        if (!externalClaims.length) {
          const message = 'Persisted applicationId has no matching claim/application record at this bedspace.';
          docConflicts.push(message);
          addConflict('BLOCK', 'APPLICATION_REFERENCE_MISSING_OR_MISMATCHED', message,
            { roomId: plan.room.id, bedspaceId: expectedDoc.id,
              applicationId: persisted.applicationId });
        } else if (externalClaims.some((ref) => ref.status !== persisted.status)) {
          const message = 'Persisted bedspace claim status disagrees with its application record.';
          docConflicts.push(message);
          addConflict('BLOCK', 'APPLICATION_STATUS_MISMATCH', message,
            { roomId: plan.room.id, bedspaceId: expectedDoc.id,
              applicationId: persisted.applicationId });
        }
      }
      if (persisted && CLAIM_STATUSES.has(persisted.status) && persisted.claimExpiresAt) {
        const storedExpiry = typeof persisted.claimExpiresAt === 'string'
          ? Date.parse(persisted.claimExpiresAt) : NaN;
        if (asOf === null || !Number.isFinite(storedExpiry)) {
          docWarnings.push('Stored claim expiry cannot be evaluated from this snapshot.');
          if (asOf === null) addConflict('FLAG', 'CLAIM_EXPIRATION_UNKNOWN',
            'Stored claim has an expiration but snapshot asOf was not provided.',
            { roomId: plan.room.id, bedspaceId: expectedDoc.id });
        } else if (storedExpiry <= asOf) {
          docConflicts.push('Stored claim is expired but still present.');
          addConflict('BLOCK', 'EXPIRED_CLAIM_UNRELEASED',
            'Stored claim is expired but still present at snapshot asOf.',
            { roomId: plan.room.id, bedspaceId: expectedDoc.id });
        }
      }
      if (persisted?.status === 'unavailable' &&
          (tenantRefs.length || reservationRefs.length || applicationRefs.length)) {
        docConflicts.push('Unavailable bedspace has an active occupancy/reservation/claim reference.');
      }
      if (!matchingExisting && (tenantRefs.length || reservationRefs.length)) {
        const missingInventoryWarning =
          'A legacy tenant/reservation assignment maps to a missing inventory document; review before initialization.';
        docWarnings.push(missingInventoryWarning);
        addConflict('FLAG', 'ASSIGNMENT_WITH_MISSING_INVENTORY',
          missingInventoryWarning,
          { roomId: plan.room.id, bedspaceId: expectedDoc.id });
      }
      if (conflictingTenantClaims) {
        docConflicts.push('More than one tenant references this bedspace.');
        addConflict('BLOCK', 'DUPLICATE_TENANT_ASSIGNMENT',
          'More than one tenant references this bedspace.',
          { roomId: plan.room.id, bedspaceId: expectedDoc.id });
      }
      if ((tenantRefs.length || reservationRefs.length) && applicationRefs.length) {
        docConflicts.push('Tenant/reservation occupancy conflicts with an application claim.');
        addConflict('BLOCK', 'TENANT_APPLICATION_CONFLICT',
          'Tenant/reservation occupancy conflicts with an application claim.',
          { roomId: plan.room.id, bedspaceId: expectedDoc.id });
      }
      if (applicationRefs.length > 1 &&
          new Set(applicationRefs.map((ref) => ref.applicationId)).size > 1) {
        docConflicts.push('Multiple applications claim the same bedspace.');
      }
      if (!matchingExisting && applicationRefs.length) {
        docConflicts.push('Application claim points to a bedspace document that is missing.');
      }
      if (plan.room.status && plan.room.status !== 'available') {
        docConflicts.push('Room is not currently marked available.');
      }
      if (plannerError) docConflicts.push('Room planner rejected existing inventory.');

      let action;
      let reason;
      if (docConflicts.length || blockedRoomIds.has(plan.room.id)) {
        action = 'BLOCK';
        reason = docConflicts[0] || 'Room has a blocking inventory or assignment conflict.';
      } else if (docWarnings.length || flaggedRoomIds.has(plan.room.id)) {
        action = 'FLAG';
        reason = docWarnings[0] || 'Room has a review warning; do not initialize until reviewed.';
      } else if (matchingExisting) {
        action = 'PRESERVE';
        reason = 'Canonical document exists; retain its status and metadata.';
      } else {
        action = 'CREATE';
        reason = tenantRefs.length || reservationRefs.length
          ? 'Create the base availability record; effective occupancy is derived from these mapped assignments.'
          : 'Candidate is missing and no conflicting assignment or claim was found in the supplied snapshot.';
      }

      const listedExisting = matchingExisting ? {
        id: matchingExisting.id,
        roomId: matchingExisting.roomId ?? null,
        roomNumber: matchingExisting.roomNumber ?? null,
        bunkNumber: matchingExisting.bunkNumber ?? null,
        position: matchingExisting.position ?? null,
        legacyBedNumber: matchingExisting.legacyBedNumber ?? null,
        status: matchingExisting.status ?? null,
        applicationId: matchingExisting.applicationId ?? null,
        tenantId: matchingExisting.tenantId ?? null,
        unavailableReason: matchingExisting.unavailableReason ?? null,
      } : null;
      const document = {
        id: expectedDoc.id,
        roomId: plan.room.id,
        roomNumber: plan.room.roomNumber,
        bunkNumber: expectedDoc.data.bunkNumber,
        position: expectedDoc.data.position,
        legacyBedNumber: expectedDoc.data.legacyBedNumber,
        // The current initializer creates every absent candidate with this
        // baseline status. Showing it even for FLAG/BLOCK makes that behavior
        // reviewable; it is not an instruction to create the record.
        proposedStatus: matchingExisting?.status ?? 'available',
        exists: Boolean(matchingExisting),
        existing: listedExisting,
        derivedOccupancy: derivedState,
        tenantReferences: tenantRefs.map((ref) => ({
          tenantId: ref.tenantId, status: ref.status, source: ref.source,
        })),
        reservationReferences: reservationRefs.map((ref) => ({
          tenantId: ref.tenantId, documentId: ref.documentId,
        })),
        applicationClaims: applicationRefs,
        action,
        reason,
        risk: action === 'CREATE' || action === 'PRESERVE' ? 'LOW' : 'HIGH',
        conflicts: [...docConflicts, ...docWarnings],
      };
      candidateDocs.push(document);
      plan.candidates.push(document);
      if (matchingExisting) plan.existingCount++;
      else plan.missingCount++;
      plan.assignedTenants += tenantIds.size;
      plan.reservations += reservationRefs.length;
      if (docConflicts.length || action === 'BLOCK') plan.safe = false;
    }
  }

  const extras = [];
  for (const doc of existingRows) {
    const room = rooms.get(doc.roomId);
    const expectedId = room && Number.isInteger(doc.bunkNumber) &&
      ['upper', 'lower'].includes(doc.position)
      ? `${doc.roomId}__bunk_${doc.bunkNumber}_${doc.position}` : null;
    if (!room || !expectedId || !roomPlans.get(doc.roomId)?.candidates.some((c) => c.id === doc.id)) {
      const extra = {
        id: doc.id, roomId: doc.roomId ?? null, roomNumber: doc.roomNumber ?? null,
        bunkNumber: doc.bunkNumber ?? null, position: doc.position ?? null,
        legacyBedNumber: doc.legacyBedNumber ?? null, status: doc.status ?? null,
        action: 'BLOCK', reason: !room ? 'Existing bedspace references a missing room.'
          : 'Existing record is outside the room capacity or has a noncanonical identifier.',
        risk: 'HIGH',
      };
      extras.push(extra);
      addConflict('BLOCK', 'ORPHAN_OR_EXTRA_BEDSPACE', extra.reason,
        { roomId: doc.roomId, bedspaceId: doc.id });
    }
  }

  // Stable pseudonyms keep report output useful without exposing raw Auth UIDs.
  const tenantIds = [...new Set([
    ...tenantRows.keys(),
    ...(snapshot.guestApplications || []).map((application) => application.convertedTenantId),
    ...assignments.map((item) => item.tenantId),
    ...candidateDocs.flatMap((doc) => [
      ...doc.tenantReferences.map((ref) => ref.tenantId),
      ...doc.reservationReferences.map((ref) => ref.tenantId),
    ]),
  ].filter(Boolean))].sort();
  const tenantAliases = new Map(tenantIds.map((id, index) => [id, `tenant-${String(index + 1).padStart(3, '0')}`]));
  const appIds = [...new Set([
    ...(snapshot.applicationClaims || []).map((claim) => claim.id),
    ...(snapshot.guestApplications || []).map((application) => application.id),
    ...existingRows.map((doc) => doc.applicationId),
    ...candidateDocs.flatMap((doc) => doc.applicationClaims.map((claim) => claim.applicationId)),
  ].filter(Boolean))].sort();
  const appAliases = new Map(appIds.map((id, index) => [id, `application-${String(index + 1).padStart(3, '0')}`]));
  const scrubTenant = (id) => tenantAliases.get(id) || 'tenant-unknown';
  const scrubApp = (id) => appAliases.get(id) || 'application-unknown';
  for (const assignment of assignments) assignment.tenantId = scrubTenant(assignment.tenantId);
  for (const assignment of tenantAssignments) assignment.tenantId = scrubTenant(assignment.tenantId);
  for (const application of applicationReconciliation) {
    application.applicationId = scrubApp(application.applicationId);
    if (application.convertedTenantId) {
      application.convertedTenantId = scrubTenant(application.convertedTenantId);
    }
  }
  for (const conflict of conflicts) {
    if (conflict.tenantId) conflict.tenantId = scrubTenant(conflict.tenantId);
    if (conflict.applicationId) conflict.applicationId = scrubApp(conflict.applicationId);
    if (conflict.sourceId && tenantAliases.has(conflict.sourceId)) {
      conflict.sourceId = scrubTenant(conflict.sourceId);
    } else if (conflict.sourceId && appAliases.has(conflict.sourceId)) {
      conflict.sourceId = scrubApp(conflict.sourceId);
    }
  }
  for (const doc of candidateDocs) {
    for (const ref of [...doc.tenantReferences, ...doc.reservationReferences]) ref.tenantId = scrubTenant(ref.tenantId);
    for (const claim of doc.applicationClaims) claim.applicationId = scrubApp(claim.applicationId);
    if (doc.existing?.tenantId) doc.existing.tenantId = scrubTenant(doc.existing.tenantId);
    if (doc.existing?.applicationId) doc.existing.applicationId = scrubApp(doc.existing.applicationId);
  }
  for (const item of extras) item.action = 'BLOCK';

  const roomReports = [...roomPlans.values()].map((plan) => {
    const roomDocs = [...candidateDocs.filter((doc) => doc.roomId === plan.room.id)];
    const roomConflicts = conflicts.filter((item) => item.roomId === plan.room.id);
    const occupancyCount = (state) => roomDocs.filter((doc) => doc.derivedOccupancy === state).length;
    return {
      roomId: plan.room.id,
      roomNumber: plan.room.roomNumber,
      actualCapacity: plan.room.capacity,
      capacityUnit: 'individual bedspaces',
      assignmentVersion: Number.isInteger(plan.room.assignmentVersion)
        ? plan.room.assignmentVersion : null,
      targetBunks: roomExpectedBunks(plan.room.roomNumber),
      expectedCapacity: plan.expectedCapacity,
      capacityDifference: plan.expectedCapacity === null ? null : plan.room.capacity - plan.expectedCapacity,
      existingBedspaces: plan.existingCount,
      candidateBedspaces: roomDocs.length,
      missingDocuments: plan.missingCount,
      occupiedBedspaces: occupancyCount('occupied'),
      reservedBedspaces: occupancyCount('reserved'),
      pendingBedspaces: occupancyCount('pending_application'),
      unavailableBedspaces: occupancyCount('unavailable'),
      availableBedspaces: occupancyCount('available'),
      assignedTenants: plan.assignedTenants,
      reservations: plan.reservations,
      conflicts: roomConflicts,
      safetyStatus: roomConflicts.some((item) => item.severity === 'BLOCK') ? 'BLOCKED'
        : roomConflicts.length ? 'REVIEW' : 'CLEAR',
      statusMeaning: 'Room operational/assignment status; occupancy is derived separately.',
      statusAndOccupancy: plan.room.status === 'available' &&
          (occupancyCount('occupied') + occupancyCount('reserved') +
            occupancyCount('pending_application') > 0)
        ? 'Operational status is available while one or more bedspaces are occupied/reserved; this status is not a vacancy metric.'
        : null,
    };
  });

  const evidence = snapshot.evidenceMetadata || {};
  const ownerReportedAbsent = new Set(Array.isArray(evidence.ownerReportedAbsentRooms)
    ? evidence.ownerReportedAbsentRooms.map((item) => String(item).trim().toLowerCase()) : []);
  const targetRooms = TARGET_LAYOUT.map((target) => {
    const matches = [...rooms.values()].filter((room) =>
      room.roomNumber.trim().toLowerCase() === target.roomNumber.toLowerCase());
    const actual = matches.length === 1 ? matches[0] : null;
    const absentByOwner = ownerReportedAbsent.has(target.roomNumber.toLowerCase());
    const recordStatus = matches.length > 1 ? 'AMBIGUOUS_DUPLICATE_ROOM_NUMBER'
      : actual ? 'PRESENT'
        : absentByOwner ? 'OWNER_REPORTED_ABSENT'
          : evidence.roomCollectionComplete === true ? 'MISSING_FROM_COMPLETE_SNAPSHOT'
            : 'NOT_IN_SNAPSHOT';
    return {
      roomNumber: target.roomNumber,
      roomId: actual?.id ?? null,
      recordStatus,
      targetBunks: target.bunks,
      targetBedspaces: target.bedspaces,
      actualCapacity: actual?.capacity ?? null,
      capacityUnit: 'individual bedspaces',
      capacityDifference: actual ? actual.capacity - target.bedspaces : null,
    };
  });
  const targetBedspacesForReportedRooms = targetRooms
    .filter((room) => room.recordStatus === 'PRESENT')
    .reduce((sum, room) => sum + room.targetBedspaces, 0);
  const missingTargetRooms = targetRooms.filter((room) =>
    room.recordStatus === 'OWNER_REPORTED_ABSENT' ||
    room.recordStatus === 'MISSING_FROM_COMPLETE_SNAPSHOT').length;
  const missingTargetBedspaces = targetRooms.filter((room) =>
    room.recordStatus === 'OWNER_REPORTED_ABSENT' ||
    room.recordStatus === 'MISSING_FROM_COMPLETE_SNAPSHOT')
    .reduce((sum, room) => sum + room.targetBedspaces, 0);

  const count = (action) => candidateDocs.filter((doc) => doc.action === action).length +
    extras.filter((doc) => doc.action === action).length;
  const summary = {
    totalRooms: rooms.size,
    totalActualCapacity: [...rooms.values()].reduce((sum, room) => sum + room.capacity, 0),
    totalExpectedCapacity: roomReports.reduce((sum, room) => sum + (room.expectedCapacity ?? 0), 0),
    totalCandidateBedspaces: candidateDocs.length,
    existingBedspaceRecords: existingRows.length,
    missingRecords: candidateDocs.filter((doc) => !doc.exists).length,
    create: count('CREATE'), preserve: count('PRESERVE'), flag: count('FLAG'), block: count('BLOCK'),
    occupied: candidateDocs.filter((doc) => doc.derivedOccupancy === 'occupied').length,
    reserved: candidateDocs.filter((doc) => doc.derivedOccupancy === 'reserved').length,
    pending: candidateDocs.filter((doc) => doc.derivedOccupancy === 'pending_application').length,
    unavailable: candidateDocs.filter((doc) => doc.proposedStatus === 'unavailable' ||
      doc.derivedOccupancy === 'unavailable').length,
    conflictCount: conflicts.filter((item) => item.severity === 'BLOCK' || item.severity === 'FLAG').length,
    targetRoomCount: TARGET_LAYOUT.length,
    targetBunks: TARGET_LAYOUT.reduce((sum, room) => sum + room.bunks, 0),
    targetBedspaces: TARGET_LAYOUT.reduce((sum, room) => sum + room.bedspaces, 0),
    missingTargetRooms,
    targetBedspacesForReportedRooms,
    reportedCapacityDifference: [...rooms.values()].reduce((sum, room) => {
      const target = roomExpectedCapacity(room.roomNumber);
      return sum + (target === null ? 0 : room.capacity - target);
    }, 0),
    targetCapacityDifferenceAgainstObserved:
      [...rooms.values()].reduce((sum, room) => sum + room.capacity, 0) - 46,
    missingTargetBedspaces,
  };
  const hasBlock = summary.block > 0 || conflicts.some((item) => item.severity === 'BLOCK');
  const hasReview = summary.flag > 0 || conflicts.some((item) => item.severity === 'FLAG');
  return {
    schemaVersion: 1,
    verdict: hasBlock ? 'NOT SAFE TO INITIALIZE' : hasReview ? 'SAFE WITH BLOCKERS' : 'SAFE FOR REVIEW',
    inputValidation: {
      status: validation.warnings.length ? 'WARNING' : 'VALID',
      errors: [], warnings: validation.warnings,
    },
    summary,
    rooms: roomReports,
    targetRooms,
    documents: [...candidateDocs, ...extras],
    assignments,
    tenantAssignments,
    applicationReconciliation,
    initializerBehavior: {
      source: 'functions/index.js:initializeRoomBedspaces',
      createsMissingWithStatus: 'available',
      removesRecords: false,
      incrementsAssignmentVersionEveryCall: true,
      invoked: false,
      authorizationGranted: false,
      note: 'The callable processes all missing candidates for a room; it cannot skip a FLAG/BLOCK document.',
    },
    conflicts,
    limitations: [
      'This is an offline report from the supplied snapshot; it does not verify Firestore or authorize initialization.',
      'Persistent status "available" means not administratively unavailable; occupancy is derived from tenants/reservations.',
      'Room status "available" is an operational/assignment status, not proof that the room is vacant; inspect derived bedspace occupancy separately.',
      'Application claim expiry is evaluated only when snapshot asOf is supplied.',
      'An omitted bedspaces array is unknown; provide an explicit empty array only when the owner-confirmed collection snapshot contains no records.',
    ],
  };
}

function formatTerminal(report) {
  const lines = [
    `Bedspace inventory audit: ${report.verdict}`,
    `Input validation: ${report.inputValidation.status}`,
  ];
  if (report.inputValidation.errors.length) {
    lines.push(...report.inputValidation.errors.map((item) => `ERROR: ${item}`));
    return lines.join('\n');
  }
  const s = report.summary;
  lines.push(`Rooms: ${s.totalRooms}; capacity: ${s.totalActualCapacity}; expected reference: ${s.totalExpectedCapacity}`);
  lines.push(`Target layout: ${s.targetRoomCount} rooms, ${s.targetBunks} bunks, ${s.targetBedspaces} bedspaces; target rooms absent from the supplied inventory: ${s.missingTargetRooms}`);
  lines.push(`Reported-room target capacity: ${s.targetBedspacesForReportedRooms}; observed capacity difference: ${s.reportedCapacityDifference}; missing-room target bedspaces: ${s.missingTargetBedspaces}`);
  lines.push(`Candidates: ${s.totalCandidateBedspaces}; existing: ${s.existingBedspaceRecords}; missing: ${s.missingRecords}`);
  lines.push(`Actions: CREATE ${s.create}, PRESERVE ${s.preserve}, FLAG ${s.flag}, BLOCK ${s.block}`);
  lines.push(`Derived occupancy: occupied ${s.occupied}, reserved ${s.reserved}, unavailable ${s.unavailable}`);
  lines.push('Initializer: not invoked; it creates all missing room candidates, increments assignmentVersion, and has no per-document skip.');
  lines.push('Rooms:');
  for (const room of report.rooms) {
    lines.push(`  ${room.roomNumber} [${room.roomId}] cap ${room.actualCapacity}` +
      `${room.expectedCapacity === null ? '' : ` (expected ${room.expectedCapacity})`}: ` +
      `${room.occupiedBedspaces} occupied, ${room.reservedBedspaces} reserved, ` +
      `${room.availableBedspaces} available, ${room.existingBedspaces} inventory records, ` +
      `${room.missingDocuments} missing, ${room.safetyStatus}`);
  }
  lines.push('Target layout:');
  for (const room of report.targetRooms) {
    lines.push(`  ${room.roomNumber}: ${room.targetBunks} bunks / ${room.targetBedspaces} bedspaces; ${room.recordStatus}`);
  }
  if (report.tenantAssignments.length) {
    lines.push('Tenant-to-assignment reconciliation:');
    for (const item of report.tenantAssignments) {
      lines.push(`  ${item.tenantId} ${item.roomNumber || item.roomId}/${item.bedNumber}: ${item.consistencyStatus}`);
    }
  }
  if (report.applicationReconciliation.length) {
    lines.push('Application conversion reconciliation:');
    for (const item of report.applicationReconciliation) {
      lines.push(`  ${item.applicationId} (${item.status}): ${item.consistencyStatus}`);
    }
  }
  lines.push('Documents:');
  for (const doc of report.documents) {
    lines.push(`  ${doc.action} ${doc.id} — ${doc.derivedOccupancy || doc.status || 'unknown'} — ${doc.reason}`);
  }
  if (report.conflicts.length) {
    lines.push('Conflicts and warnings:');
    for (const item of report.conflicts) lines.push(`  ${item.severity} ${item.code}: ${item.message}`);
  }
  return lines.join('\n');
}

function parseArgs(argv) {
  const parsed = {};
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--help' || argv[i] === '-h') { parsed.help = true; continue; }
    if (argv[i] !== '--input' && argv[i] !== '--json-out') {
      throw new Error(`Unknown argument: ${argv[i]}`);
    }
    const key = argv[i] === '--input' ? 'input' : 'jsonOut';
    const value = argv[++i];
    if (!value) throw new Error(`${argv[i - 1]} requires a path.`);
    parsed[key] = value;
  }
  return parsed;
}

function main(argv = process.argv.slice(2)) {
  let args;
  try { args = parseArgs(argv); }
  catch (error) {
    const report = emptyReport([error.message]);
    process.stderr.write(`${formatTerminal(report)}\n`);
    process.exitCode = 2;
    return report;
  }
  if (args.help) {
    process.stdout.write('Usage: node tools/bedspace_inventory_audit.js --input <sanitized.json> [--json-out <report.json>]\n');
    return null;
  }
  if (!args.input) {
    const report = emptyReport(['--input is required.']);
    process.stderr.write(`${formatTerminal(report)}\n`);
    process.exitCode = 2;
    return report;
  }

  let report;
  try {
    const inputPath = path.resolve(args.input);
    const snapshot = JSON.parse(fs.readFileSync(inputPath, 'utf8'));
    report = auditSnapshot(snapshot);
  } catch (error) {
    report = emptyReport([error instanceof SyntaxError
      ? `Input JSON is invalid: ${error.message}`
      : `Could not read input: ${error.message}`]);
  }
  process.stdout.write(`${formatTerminal(report)}\n`);
  if (args.jsonOut) {
    const outputPath = path.resolve(args.jsonOut);
    if (args.input && outputPath === path.resolve(args.input)) {
      process.stderr.write('Refusing to overwrite the input snapshot.\n');
      process.exitCode = 2;
      return report;
    }
    try {
      fs.writeFileSync(outputPath, `${JSON.stringify(report, null, 2)}\n`, { flag: 'wx' });
    } catch (error) {
      process.stderr.write(`Could not create report file: ${error.message}\n`);
      process.exitCode = 2;
    }
  }
  if (report.inputValidation.errors.length) process.exitCode = 2;
  return report;
}

if (require.main === module) main();

module.exports = { auditSnapshot, formatTerminal, validateSnapshot };
