'use strict';

const { bedLabels } = require('./room_bed_integrity');

const MAX_ROOM_BEDSPACES = 499;

function bedspaceId(roomId, bunkNumber, position) {
  if (typeof roomId !== 'string' || !roomId.trim() ||
      !Number.isInteger(bunkNumber) || bunkNumber < 1 ||
      !['upper', 'lower'].includes(position)) {
    throw new Error('Bedspace location is invalid.');
  }
  return `${roomId.trim()}__bunk_${bunkNumber}_${position}`;
}

function bedspaceIdForLabel(roomId, legacyBedNumber) {
  if (typeof legacyBedNumber !== 'string') throw new Error('Bed label is invalid.');
  const label = legacyBedNumber.trim().toUpperCase();
  const index = /^[A-Z]$/.test(label)
    ? label.charCodeAt(0) - 65
    : /^\d+$/.test(label) ? Number(label) - 1 : -1;
  if (!Number.isSafeInteger(index) || index < 0) throw new Error('Bed label is invalid.');
  return bedspaceId(roomId, Math.floor(index / 2) + 1, index % 2 === 0 ? 'upper' : 'lower');
}

function expectedRoomBedspaces(roomId, roomNumber, capacity) {
  if (typeof roomNumber !== 'string' || !roomNumber.trim() ||
      !Number.isInteger(capacity) || capacity < 1 || capacity > MAX_ROOM_BEDSPACES) {
    throw new Error(`Room capacity must be between 1 and ${MAX_ROOM_BEDSPACES} bedspaces.`);
  }
  return bedLabels(capacity).map((legacyBedNumber, index) => {
    const bunkNumber = Math.floor(index / 2) + 1;
    const position = index % 2 === 0 ? 'upper' : 'lower';
    return {
      id: bedspaceId(roomId, bunkNumber, position),
      data: {
        roomId,
        roomNumber: roomNumber.trim(),
        bunkNumber,
        position,
        legacyBedNumber,
      },
    };
  });
}

function hasBedspacePlanChanges(plan) {
  return Boolean(plan && ['create', 'update', 'remove'].some((key) =>
    Array.isArray(plan[key]) && plan[key].length > 0));
}

function hasRoomManagementChanges({ current, requested, bedspacePlan, tenantRoomNumbers = [] }) {
  if (!current || !requested) return true;
  return current.roomNumber !== requested.roomNumber ||
    current.capacity !== requested.capacity ||
    current.monthlyRate !== requested.monthlyRate ||
    current.status !== requested.status ||
    tenantRoomNumbers.some((roomNumber) => roomNumber !== requested.roomNumber) ||
    hasBedspacePlanChanges(bedspacePlan);
}

function isRoomCapacityReduction(currentCapacity, requestedCapacity) {
  return Number.isInteger(currentCapacity) && Number.isInteger(requestedCapacity) &&
    requestedCapacity < currentCapacity;
}

/** New standard rooms and changed capacities must contain complete bunk pairs.
 * An unchanged odd legacy capacity remains editable for non-capacity fields. */
function isCompleteBunkCapacityChange(currentCapacity, requestedCapacity) {
  if (!Number.isInteger(requestedCapacity) || requestedCapacity < 1) return false;
  if (Number.isInteger(currentCapacity) && currentCapacity === requestedCapacity) return true;
  return requestedCapacity % 2 === 0;
}

/** Produces safe creates, room-number updates, and removals for one room. */
function planRoomBedspaceSync({
  roomId,
  roomNumber,
  capacity,
  existing = [],
  protectedBedLabels = [],
  allowRemoval = true,
}) {
  const expected = expectedRoomBedspaces(roomId, roomNumber, capacity);
  const byId = new Map();
  for (const item of existing) {
    if (!item || typeof item.id !== 'string' || !item.data ||
        item.data.roomId !== roomId || byId.has(item.id)) {
      throw new Error('Existing bedspace inventory contains invalid or duplicate records.');
    }
    const bunkNumber = item.data.bunkNumber;
    const position = item.data.position;
    if (!Number.isInteger(bunkNumber) || bunkNumber < 1 ||
        !['upper', 'lower'].includes(position) ||
        item.id !== bedspaceId(roomId, bunkNumber, position)) {
      throw new Error('Existing bedspace location or identifier is invalid.');
    }
    const labelIndex = (bunkNumber - 1) * 2 + (position === 'upper' ? 0 : 1);
    if (item.data.legacyBedNumber !== bedLabels(labelIndex + 1)[labelIndex]) {
      throw new Error(`Bedspace ${item.id} has an inconsistent legacy bed mapping.`);
    }
    byId.set(item.id, item.data);
  }

  const expectedById = new Map(expected.map((item) => [item.id, item.data]));
  const protectedLabels = new Set(protectedBedLabels
    .filter((label) => typeof label === 'string')
    .map((label) => label.trim().toLowerCase()));
  const create = [];
  const update = [];
  const remove = [];

  for (const item of expected) {
    const current = byId.get(item.id);
    if (!current) {
      create.push(item);
      continue;
    }
    for (const key of ['roomId', 'bunkNumber', 'position', 'legacyBedNumber']) {
      if (current[key] !== item.data[key]) {
        throw new Error(`Bedspace ${item.id} does not match its stable location.`);
      }
    }
    if (!['available', 'unavailable', 'pending_application', 'reserved'].includes(current.status)) {
      throw new Error(`Bedspace ${item.id} has an unsupported stored status.`);
    }
    const applicationClaim = ['pending_application', 'reserved'].includes(current.status);
    if (current.tenantId != null ||
        (applicationClaim && (typeof current.applicationId !== 'string' || !current.applicationId.trim())) ||
        (!applicationClaim && current.applicationId != null)) {
      throw new Error(`Bedspace ${item.id} contains inconsistent assignment references.`);
    }
    if (current.roomNumber !== item.data.roomNumber) {
      update.push({ id: item.id, data: { roomNumber: item.data.roomNumber } });
    }
  }

  for (const [id, current] of byId) {
    if (expectedById.has(id)) continue;
    const label = typeof current.legacyBedNumber === 'string'
      ? current.legacyBedNumber.trim().toLowerCase() : '';
    if (!allowRemoval || !label || protectedLabels.has(label) ||
        current.status !== 'available' || current.tenantId != null ||
        current.applicationId != null) {
      throw new Error(`Capacity reduction would remove protected bedspace ${id}.`);
    }
    remove.push(id);
  }

  return { create, update, remove };
}

module.exports = {
  MAX_ROOM_BEDSPACES,
  bedspaceId,
  bedspaceIdForLabel,
  expectedRoomBedspaces,
  hasBedspacePlanChanges,
  hasRoomManagementChanges,
  isRoomCapacityReduction,
  isCompleteBunkCapacityChange,
  planRoomBedspaceSync,
};
