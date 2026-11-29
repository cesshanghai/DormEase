'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { recordAdminActivity } = require('./admin_activity');

test('records a consistent activity entry without sensitive fields', async () => {
  let written;
  const db = { collection: (name) => ({
    add: async (entry) => { assert.equal(name, 'adminActivity'); written = entry; },
  }) };
  const occurredAt = { serverTimestamp: true };
  const result = await recordAdminActivity(db, {
    type: 'tenant_created', title: 'Tenant added',
    description: 'Tenant profile created for Room 3, Bed 2.',
    actorUid: 'admin-1', subjectType: 'tenant', subjectId: 'tenant-1', occurredAt,
  });
  assert.equal(result, true);
  assert.deepEqual(Object.keys(written).sort(), [
    'actorRole', 'actorUid', 'description', 'occurredAt', 'subjectId', 'subjectType', 'title', 'type',
  ]);
  assert.equal(written.actorRole, 'admin');
  assert.equal(written.occurredAt, occurredAt);
  assert.equal('password' in written, false);
});

test('activity write failure is non-fatal to the primary action', async () => {
  const db = { collection: () => ({ add: async () => { throw new Error('offline'); } }) };
  const oldError = console.error;
  console.error = () => {};
  try {
    assert.equal(await recordAdminActivity(db, {
      type: 'room_created', title: 'Room added', description: 'Room 3 added.',
      actorUid: 'admin-1', subjectType: 'room', subjectId: 'room-3', occurredAt: {},
    }), false);
  } finally {
    console.error = oldError;
  }
});
