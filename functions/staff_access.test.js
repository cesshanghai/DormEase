'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { staffAccessDenial } = require('./staff_access');

const valid = {
  uid: 'staff-auth-1',
  profile: { role: 'staff', staffId: 'staff-1' },
  staff: { authUid: 'staff-auth-1', status: 'active' },
  authUser: { uid: 'staff-auth-1', disabled: false },
};

test('allows only an active Staff profile linked to the signed-in UID', () => {
  assert.equal(staffAccessDenial(valid), null);
});

test('denies tenant, missing profile, and missing staff linkage', () => {
  assert.match(staffAccessDenial({ ...valid, profile: { role: 'tenant' } }), /not linked/);
  assert.match(staffAccessDenial({ ...valid, profile: null }), /not linked/);
  assert.match(staffAccessDenial({ ...valid, profile: { role: 'staff' } }), /not linked/);
});

test('denies missing, inactive, pending-deletion, and mismatched Staff records', () => {
  assert.match(staffAccessDenial({ ...valid, staff: null }), /inactive or no longer linked/);
  assert.match(staffAccessDenial({ ...valid, staff: { ...valid.staff, status: 'inactive' } }), /inactive or no longer linked/);
  assert.match(staffAccessDenial({ ...valid, staff: { ...valid.staff, deletionState: 'pending' } }), /inactive or no longer linked/);
  assert.match(staffAccessDenial({ ...valid, staff: { ...valid.staff, authUid: 'other' } }), /inactive or no longer linked/);
});

test('denies disabled or mismatched Auth identities', () => {
  assert.match(staffAccessDenial({ ...valid, authUser: { uid: valid.uid, disabled: true } }), /unavailable/);
  assert.match(staffAccessDenial({ ...valid, authUser: { uid: 'other', disabled: false } }), /unavailable/);
});
