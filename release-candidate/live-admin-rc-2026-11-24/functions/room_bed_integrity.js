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
  hasConflictingBedAssignment,
  reservedBedLabels,
  validateCapacityCoversBeds,
  hasProtectedRoomAssignments,
  hasValidRoomInput,
};
