'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  staffAccessDenial,
  classifyStaffAuthLookupError,
  validateStaffAccountLink,
} = require('./staff_access');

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

test('classifyStaffAuthLookupError maps auth errors safely without internal', () => {
  const notFound = classifyStaffAuthLookupError({ code: 'auth/user-not-found' });
  assert.equal(notFound.code, 'not-found');
  assert.match(notFound.message, /No existing Firebase Authentication account/);

  const invalidEmail = classifyStaffAuthLookupError({ code: 'auth/invalid-email' });
  assert.equal(invalidEmail.code, 'invalid-argument');

  const credError = classifyStaffAuthLookupError({
    code: 'app/invalid-credential',
    message: 'Could not load the default credentials',
  });
  assert.equal(credError.code, 'failed-precondition');
  assert.doesNotMatch(credError.message, /internal/i);

  const networkError = classifyStaffAuthLookupError({ code: 'auth/network-request-failed' });
  assert.equal(networkError.code, 'unavailable');

  const fallback = classifyStaffAuthLookupError({ code: 'unknown/error' });
  assert.equal(fallback.code, 'unavailable');
  assert.doesNotMatch(fallback.message, /internal/i);
});

test('validateStaffAccountLink links a valid existing Auth account and preserves Staff data', () => {
  const plan = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'Juan Dela Cruz', status: 'active' },
    uid: 'auth-uid-1',
    email: 'juan.staff@gmail.com',
    userProfile: null,
    tenantExists: false,
    otherStaffIdsWithUid: [],
  });
  assert.equal(plan.error, undefined);
  assert.equal(plan.alreadyLinked, false);
  assert.deepEqual(plan.staffDocUpdate, {
    authUid: 'auth-uid-1',
    accountEmail: 'juan.staff@gmail.com',
  });
  assert.deepEqual(plan.userDocUpdate, {
    username: 'juan.staff@gmail.com',
    fullName: 'Juan Dela Cruz',
    role: 'staff',
    staffId: 'staff-1',
    mustChangePassword: false,
    onboardingStatus: 'complete',
  });
});

test('validateStaffAccountLink handles same-staff relink idempotently', () => {
  const plan = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: {
      fullName: 'Juan Dela Cruz',
      status: 'active',
      authUid: 'auth-uid-1',
      accountEmail: 'juan.staff@gmail.com',
    },
    uid: 'auth-uid-1',
    email: 'juan.staff@gmail.com',
    userProfile: {
      role: 'staff',
      staffId: 'staff-1',
      username: 'juan.staff@gmail.com',
    },
    tenantExists: false,
    otherStaffIdsWithUid: ['staff-1'],
  });
  assert.equal(plan.error, undefined);
  assert.equal(plan.alreadyLinked, true);
});

test('validateStaffAccountLink rejects role conflicts, inactive staff, and cross-staff links', () => {
  const missing = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: null,
    uid: 'u1',
    email: 'a@gmail.com',
  });
  assert.equal(missing.error.code, 'not-found');

  const inactive = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'A', status: 'inactive' },
    uid: 'u1',
    email: 'a@gmail.com',
  });
  assert.equal(inactive.error.code, 'failed-precondition');

  const adminConflict = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'A', status: 'active' },
    uid: 'u1',
    email: 'admin@gmail.com',
    userProfile: { role: 'admin' },
  });
  assert.equal(adminConflict.error.code, 'already-exists');
  assert.equal(adminConflict.error.details, 'email-role-conflict');

  const tenantConflict = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'A', status: 'active' },
    uid: 'u1',
    email: 'tenant@gmail.com',
    tenantExists: true,
  });
  assert.equal(tenantConflict.error.code, 'already-exists');
  assert.equal(tenantConflict.error.details, 'email-role-conflict');

  const otherStaffViaUser = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'A', status: 'active' },
    uid: 'u1',
    email: 'other@gmail.com',
    userProfile: { role: 'staff', staffId: 'staff-2' },
  });
  assert.equal(otherStaffViaUser.error.code, 'already-exists');

  const otherStaffViaQuery = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'A', status: 'active' },
    uid: 'u1',
    email: 'other@gmail.com',
    otherStaffIdsWithUid: ['staff-2'],
  });
  assert.equal(otherStaffViaQuery.error.code, 'already-exists');

  const staffAlreadyHasOtherUid = validateStaffAccountLink({
    staffId: 'staff-1',
    staff: { fullName: 'A', status: 'active', authUid: 'u2' },
    uid: 'u1',
    email: 'a@gmail.com',
  });
  assert.equal(staffAlreadyHasOtherUid.error.code, 'already-exists');
});
