const allowedRoomStatuses = new Set(['available', 'maintenance']);
const reservingTenantStatuses = new Set(['active', 'pending', 'temporary_away']);
const allowedTenantStatuses = new Set([...reservingTenantStatuses, 'inactive', 'moved_out']);

function roomAssignmentStatusError(status, allowExistingMaintenance = false) {
  if (!allowedRoomStatuses.has(status)) return 'invalid';
  if (status === 'maintenance' && !allowExistingMaintenance) return 'maintenance';
  return null;
}

function bedLabels(capacity) {
  if (!Number.isInteger(capacity) || capacity < 1) return [];
  return Array.from({ length: capacity }, (_, i) =>
    i < 26 ? String.fromCharCode(65 + i) : String(i + 1));
}

function canonicalBedLabel(capacity, requested) {
  if (typeof requested !== 'string') return null;
  const normalized = requested.trim().toLowerCase();
  return bedLabels(capacity).find((label) => label.toLowerCase() === normalized) || null;
}

function reservationBelongsToTenant(reservation, tenantId) {
  return reservation != null && reservation.tenantId === tenantId;
}

function reservationConflicts(reservation, tenantId) {
  return reservation != null && reservation.tenantId !== tenantId;
}

function reservationMatchesAssignment(reservation, { tenantId, roomId, bedNumber }) {
  return reservation != null &&
    reservation.tenantId === tenantId &&
    reservation.roomId === roomId &&
    typeof reservation.bedNumber === 'string' &&
    reservation.bedNumber.trim().toLowerCase() === bedNumber.trim().toLowerCase();
}

/** Detect duplicate or profile-mismatched assignment documents for one tenant. */
function tenantReservationIntegrityError({ reservations, tenantId, roomId, bedNumber }) {
  const owned = reservations.filter((reservation) => reservation.tenantId === tenantId);
  if (owned.length > 1) {
    return 'Tenant has multiple room/bed assignment records; reconcile them before changing the assignment.';
  }
  if (owned.length === 1 &&
      (owned[0].id !== `${roomId}_${bedNumber.trim().toLowerCase()}` ||
       !reservationMatchesAssignment(owned[0], { tenantId, roomId, bedNumber }))) {
    return 'Tenant assignment record does not match the current room and bed profile.';
  }
  return null;
}

function hasConflictingBedAssignment({ tenants, roomId, bedNumber, tenantId }) {
  const normalizedBed = bedNumber.trim().toLowerCase();
  return tenants.some((tenant) =>
    tenant.id !== tenantId &&
    reservingTenantStatuses.has(tenant.status) &&
    tenant.roomId === roomId &&
    typeof tenant.bedNumber === 'string' &&
    tenant.bedNumber.trim().toLowerCase() === normalizedBed);
}

function reservedBedLabels({ roomId, tenants, reservations }) {
  const labels = [];
  const roomReservations = reservations.filter((reservation) => reservation.roomId === roomId);
  for (const tenant of tenants) {
    if (tenant.roomId === roomId && reservingTenantStatuses.has(tenant.status)) {
      const bed = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim() : '';
      const reservationSuppliesBed = !bed && roomReservations.some((reservation) =>
        reservation.tenantId === tenant.id &&
        typeof reservation.bedNumber === 'string' && reservation.bedNumber.trim());
      // Legacy profiles may omit bedNumber while the reservation remains the
      // authoritative claim. Do not treat that same claim as an invalid extra bed.
      if (!reservationSuppliesBed) labels.push(tenant.bedNumber);
    }
  }
  for (const reservation of roomReservations) labels.push(reservation.bedNumber);
  return labels;
}

/** Returns room-local profile/assignment mismatches that make automatic inventory unsafe. */
function tenantAssignmentConflicts({ roomId, tenants, reservations }) {
  const roomReservations = reservations.filter((item) => item.roomId === roomId);
  const tenantById = new Map(tenants.map((tenant) => [tenant.id, tenant]));
  const conflicts = [];

  for (const tenant of tenants) {
    if (tenant.roomId !== roomId || !reservingTenantStatuses.has(tenant.status)) continue;
    const links = roomReservations.filter((item) => item.tenantId === tenant.id);
    const profileBed = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim() : '';
    const linkedBeds = links.filter((item) =>
      typeof item.bedNumber === 'string' && item.bedNumber.trim());
    const resolvedBed = profileBed || (linkedBeds.length === 1 ? linkedBeds[0].bedNumber.trim() : '');
    if (!resolvedBed || links.length !== 1 || linkedBeds.length !== 1 ||
        linkedBeds[0].bedNumber.trim().toLowerCase() !== resolvedBed.toLowerCase()) {
      conflicts.push(`Tenant ${tenant.id} has no single matching room/bed assignment.`);
    }
  }

  const seenTenantIds = new Set();
  for (const assignment of roomReservations) {
    const tenantId = assignment.tenantId;
    const tenant = tenantById.get(tenantId);
    if (typeof tenantId !== 'string' || !tenantId || seenTenantIds.has(tenantId)) {
      conflicts.push(`Assignment ${assignment.id || '(unknown)'} has a missing or duplicate tenant reference.`);
      continue;
    }
    seenTenantIds.add(tenantId);
    if (!tenant || tenant.roomId !== roomId || !reservingTenantStatuses.has(tenant.status) ||
        (typeof tenant.bedNumber === 'string' && tenant.bedNumber.trim() &&
          typeof assignment.bedNumber === 'string' &&
          tenant.bedNumber.trim().toLowerCase() !== assignment.bedNumber.trim().toLowerCase())) {
      conflicts.push(`Assignment ${assignment.id || '(unknown)'} does not match a reserving Tenant profile.`);
    }
  }
  return conflicts;
}

function validateCapacityCoversBeds(capacity, beds) {
  if (!Number.isInteger(capacity) || capacity < 1) {
    throw new Error('Room capacity must be at least one bed.');
  }
  const invalid = [...new Set(beds.filter((bed) => canonicalBedLabel(capacity, bed) == null))];
  if (invalid.length) {
    throw new Error(`Capacity cannot be reduced; reserved bed(s) ${invalid.join(', ')} would no longer exist.`);
  }
}

function hasProtectedRoomAssignments({ roomId, tenants, reservations }) {
  return tenants.some((tenant) => tenant.roomId === roomId && reservingTenantStatuses.has(tenant.status)) ||
    reservations.some((reservation) => reservation.roomId === roomId);
}

function hasValidRoomInput({ roomNumber, capacity, monthlyRate, status }) {
  return typeof roomNumber === 'string' && roomNumber.trim().length > 0 &&
    roomNumber.trim().length <= 40 && Number.isInteger(capacity) && capacity >= 1 &&
    Number.isFinite(monthlyRate) && monthlyRate >= 0 && allowedRoomStatuses.has(status);
}

module.exports = {
  allowedRoomStatuses,
  reservingTenantStatuses,
  allowedTenantStatuses,
  roomAssignmentStatusError,
  bedLabels,
  canonicalBedLabel,
  reservationBelongsToTenant,
  reservationConflicts,
  reservationMatchesAssignment,
  tenantReservationIntegrityError,
  hasConflictingBedAssignment,
  reservedBedLabels,
  tenantAssignmentConflicts,
  validateCapacityCoversBeds,
  hasProtectedRoomAssignments,
  hasValidRoomInput,
};
