'use strict';

const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const source = readFileSync(path.join(__dirname, 'index.js'), 'utf8');
const adminPaymentsSource = readFileSync(
  path.join(__dirname, '../lib/admin/payments_page.dart'),
  'utf8',
);

test('billing remains manually callable with no scheduled billing export', () => {
  assert.match(source, /exports\.activateScheduledPendingTenants\s*=\s*onSchedule\s*\(/);
  assert.doesNotMatch(source, /scheduledTenantBillingCycles/);
  assert.doesNotMatch(source, /onSchedule\([^)]*billing/i);
  assert.doesNotMatch(adminPaymentsSource, /daily server schedule/i);

  assert.match(source, /exports\.generateTenantBillingCycles\s*=\s*onCall\s*\(/);
  assert.match(source, /exports\.generateBilling\s*=\s*onCall\s*\(/);
  assert.match(source, /exports\.refreshLateFees\s*=\s*onCall\s*\(/);
  assert.match(source, /async function generateCurrentTenantBillingCycles\s*\(/);
  assert.match(source, /async function refreshBillLateFees\s*\(/);
});
