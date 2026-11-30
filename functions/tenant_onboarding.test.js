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
    displayName: null,
    providerData: [{ providerId: 'password' }],
  };
  let created = false;
  let updatedUser;
  const auth = {
    getUser: async () => existing,
    createUser: async () => { created = true; },
    updateUser: async (uid, update) => {
      updatedUser = { ...existing, ...update };
      return updatedUser;
    },
  };
  const result = await ensureTenantAuthAccount(auth, {
    uid: 'guest-id', email: 'GUEST@example.test', displayName: 'Guest',
  });
  assert.equal(result.user, updatedUser);
  assert.equal(result.created, false);
  assert.equal(created, false);
  assert.deepEqual(updatedUser, {
    ...existing,
    displayName: 'Guest',
  });
  assert.equal(hasPassword(existing), true);
});

test('tenant retry preserves an already matching Auth display name', async () => {
  const existing = {
    uid: 'tenant-id', email: 'tenant@example.test', displayName: 'Taylor Tenant',
    providerData: [{ providerId: 'password' }],
  };
  let updated = false;
  const auth = {
    getUser: async () => existing,
    updateUser: async () => { updated = true; },
  };
  const result = await ensureTenantAuthAccount(auth, {
    uid: existing.uid,
    email: existing.email,
    displayName: existing.displayName,
  });
  assert.equal(result.user, existing);
  assert.equal(updated, false);
});

test('tenant retry leaves Auth display name unchanged when profile name is missing', async () => {
  const existing = {
    uid: 'tenant-id', email: 'tenant@example.test', displayName: 'Existing Name',
  };
  let updated = false;
  const auth = {
    getUser: async () => existing,
    updateUser: async () => { updated = true; },
  };
  const result = await ensureTenantAuthAccount(auth, {
    uid: existing.uid, email: existing.email, displayName: '  ',
  });
  assert.equal(result.user, existing);
  assert.equal(updated, false);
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
