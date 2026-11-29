const {
  hasConflictingBedAssignment,
  reservationBelongsToTenant,
  allowedTenantStatuses,
} = require('./room_bed_integrity');
const { manilaCalendarDate } = require('./application_confirmation');

const transitions = {
  activate: { from: ['pending'], to: 'active' },
  temporary_away: { from: ['active'], to: 'temporary_away' },
  return_to_active: { from: ['temporary_away'], to: 'active' },
  move_out: { from: ['active', 'temporary_away'], to: 'moved_out' },
};

function resolveTenantLifecycleTransition(currentStatus, action) {
  if (action === 'move_out' && currentStatus === 'moved_out') {
    return { status: 'moved_out', idempotent: true };
  }
  if (action === 'temporary_away' && currentStatus === 'temporary_away') {
    return { status: 'temporary_away', idempotent: true };
  }
  const transition = transitions[action];
  if (!transition) throw new Error('Unsupported tenant lifecycle action.');
  if (!transition.from.includes(currentStatus)) {
    throw new Error(`Cannot ${action.replaceAll('_', ' ')} a tenant with status ${currentStatus || 'unknown'}.`);
  }
  return { status: transition.to, idempotent: false };
}

function hasOfficialMoveInDate(value) {
  const date = value && typeof value.toDate === 'function' ? value.toDate() : value;
  return date instanceof Date && Number.isFinite(date.getTime());
}

function moveInDateInManila(value) {
  const date = value && typeof value.toDate === 'function' ? value.toDate() : value;
  if (!(date instanceof Date) || !Number.isFinite(date.getTime())) return null;
  return manilaCalendarDate(date.getTime());
}

function isMoveInDateDue(value, now = new Date()) {
  const scheduledDate = moveInDateInManila(value);
  if (!scheduledDate || !(now instanceof Date) || !Number.isFinite(now.getTime())) return false;
  return scheduledDate <= manilaCalendarDate(now.getTime());
}

function manilaDateStart(dateOnly) {
  if (typeof dateOnly !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(dateOnly)) return null;
  const date = new Date(`${dateOnly}T00:00:00+08:00`);
  if (!Number.isFinite(date.getTime()) || manilaCalendarDate(date.getTime()) !== dateOnly) return null;
  return date;
}

function shouldReleaseTenantReservations({ operation, action }) {
  return operation === 'lifecycle' && action === 'move_out';
}

function resolveLegacyTenantStatusRepair(currentStatus, targetStatus) {
  if (allowedTenantStatuses.has(currentStatus)) {
    throw new Error('Tenant lifecycle status is already recognized.');
  }
  if (!['pending', 'active'].includes(targetStatus)) {
    throw new Error('Legacy status repair only supports Pending or Active.');
  }
  return targetStatus;
}

function resolveConvertedTenantActivation({ moveInDate, scheduledMoveInDate, now = new Date() }) {
  const effectiveSchedule = hasOfficialMoveInDate(scheduledMoveInDate)
    ? scheduledMoveInDate
    : moveInDate;
  if (!hasOfficialMoveInDate(effectiveSchedule)) {
    throw new Error('A valid scheduled move-in date is required for guest conversion.');
  }
  const due = isMoveInDateDue(effectiveSchedule, now) ||
    (hasOfficialMoveInDate(moveInDate) && isMoveInDateDue(moveInDate, now));
  return {
    status: due ? 'active' : 'pending',
    tenantAccessDisabled: !due,
    scheduledMoveInDate: effectiveSchedule,
    moveInDate: due && hasOfficialMoveInDate(moveInDate) ? moveInDate : effectiveSchedule,
  };
}

module.exports = {
  resolveTenantLifecycleTransition,
  hasOfficialMoveInDate,
  moveInDateInManila,
  isMoveInDateDue,
  manilaDateStart,
  resolveConvertedTenantActivation,
  shouldReleaseTenantReservations,
  hasConflictingBedAssignment,
  reservationBelongsToTenant,
  resolveLegacyTenantStatusRepair,
};

