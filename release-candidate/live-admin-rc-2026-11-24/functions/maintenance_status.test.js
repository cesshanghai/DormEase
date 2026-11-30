'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { isAssignableMaintenanceStatus } = require('./maintenance_status');

test('only known active-work statuses can be assigned or reassigned', () => {
  for (const status of ['pending', 'assigned', 'in_progress', 'correction_requested']) {
    assert.equal(isAssignableMaintenanceStatus(status), true, status);
  }
  for (const status of [
    'pending_admin_verification', 'resolved', 'unknown', null, undefined,
  ]) {
    assert.equal(isAssignableMaintenanceStatus(status), false, String(status));
  }
});
