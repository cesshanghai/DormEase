'use strict';

const ASSIGNABLE_MAINTENANCE_STATUSES = new Set([
  'pending',
  'assigned',
  'in_progress',
  'correction_requested',
]);

function isAssignableMaintenanceStatus(status) {
  return ASSIGNABLE_MAINTENANCE_STATUSES.has(status);
}

module.exports = { isAssignableMaintenanceStatus };
