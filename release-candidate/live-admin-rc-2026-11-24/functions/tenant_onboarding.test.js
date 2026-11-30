'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { ensureTenantAuthAccount, hasPassword } = require('./tenant_onboarding');

test('tenant Auth account is created without a chosen password', async () => {
  let payload;
  const auth = { createUser: async (user) => {
    payload = user;
    return { uid: 'tenant-uid', ...user, providerData: [] };
  } };
  const result = await ensureTenantAuthAccount(auth, {
    email: ' Resident@Example.test ', displayName: 'Resident',
  });
  assert.equal(payload.email, 'resident@example.test');
  assert.equal(Object.hasOwn(payload, 'password'), false);
  assert.equal(result.created, true);
  assert.equal(hasPassword(result.user), false);
});

test('guest retry reuses matching Auth identity without changing its password', async () => {
  const existing = {
    uid: 'guest-id', email: 'guest@example.test',
    providerData: [{ providerId: 'password' }],
  };
  let created = false;
  let updated = false;
  const auth = {
    getUser: async () => existing,
    createUser: async () => { created = true; },
    updateUser: async () => { updated = true; },
  };
  const result = await ensureTenantAuthAccount(auth, {
    uid: 'guest-id', email: 'GUEST@example.test', displayName: 'Guest',
  });
  assert.equal(result.user, existing);
  assert.equal(result.created, false);
  assert.equal(created, false);
  assert.equal(updated, false);
  assert.equal(hasPassword(existing), true);
});

test('guest retry rejects an existing reserved UID with another email', async () => {
  const auth = { getUser: async () => ({ uid: 'guest-id', email: 'other@example.test' }) };
  await assert.rejects(
    ensureTenantAuthAccount(auth, {
      uid: 'guest-id', email: 'guest@example.test', displayName: 'Guest',
    }),
    /different email/,
  );
});
