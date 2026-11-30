const {
  hasConflictingBedAssignment,
  reservationBelongsToTenant,
  allowedTenantStatuses,
} = require('./room_bed_integrity');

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

function resolveLegacyTenantStatusRepair(currentStatus, targetStatus) {
  if (allowedTenantStatuses.has(currentStatus)) {
    throw new Error('Tenant lifecycle status is already recognized.');
  }
  if (!['pending', 'active'].includes(targetStatus)) {
    throw new Error('Legacy status repair only supports Pending or Active.');
  }
  return targetStatus;
}

module.exports = {
  resolveTenantLifecycleTransition,
  hasOfficialMoveInDate,
  hasConflictingBedAssignment,
  reservationBelongsToTenant,
  resolveLegacyTenantStatusRepair,
};

