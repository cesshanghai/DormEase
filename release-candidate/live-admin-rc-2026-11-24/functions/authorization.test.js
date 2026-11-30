const { test } = require('node:test');
const assert = require('node:assert/strict');
const { isAdminProfile, isEnabledAuthAccount } = require('./authorization');

test('only an Admin profile authorizes protected callable operations', () => {
  assert.equal(isAdminProfile({ role: 'admin' }), true);
  assert.equal(isAdminProfile({ role: 'tenant' }), false);
  assert.equal(isAdminProfile({}), false);
  assert.equal(isAdminProfile(null), false);
});

test('disabled Auth accounts cannot be treated as sign-in eligible', () => {
  assert.equal(isEnabledAuthAccount({ uid: 'active', disabled: false }), true);
  assert.equal(isEnabledAuthAccount({ uid: 'legacy', disabled: undefined }), true);
  assert.equal(isEnabledAuthAccount({ uid: 'disabled', disabled: true }), false);
  assert.equal(isEnabledAuthAccount(null), false);
});
