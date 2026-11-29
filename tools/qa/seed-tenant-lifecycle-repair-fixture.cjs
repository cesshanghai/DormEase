'use strict';

// One-time, QA-only fixture seeder. This deliberately creates no Auth account,
// room, bill, payment, or email. The matching user profile and bed reservation
// are required by repairLegacyTenantStatus; all three documents are created
// atomically in the local Firestore Emulator.

const { createRequire } = require('node:module');
const path = require('node:path');
const { randomUUID } = require('node:crypto');

const PROJECT_ID = 'demo-dormease-qa';
const HOSTS = Object.freeze({
  auth: '127.0.0.1:9199',
  firestore: '127.0.0.1:8180',
  functions: '127.0.0.1:5101',
});
const FIXTURE_TYPE = 'tenant_lifecycle_status_repair';
const INVALID_STATUS = 'legacy_qa_repair_unknown';
const requireFromFunctions = createRequire(
  path.resolve(__dirname, '../../functions/package.json'),
);
const { initializeApp } = requireFromFunctions('firebase-admin/app');
const { getFirestore, FieldValue } = requireFromFunctions('firebase-admin/firestore');
const { bedLabels } = requireFromFunctions('./room_bed_integrity.js');

function assertRuntimeGuards() {
  const expected = {
    DORMEASE_QA_FIXTURE_PROJECT_ID: PROJECT_ID,
    GCLOUD_PROJECT: PROJECT_ID,
    FIREBASE_AUTH_EMULATOR_HOST: HOSTS.auth,
    FIRESTORE_EMULATOR_HOST: HOSTS.firestore,
    FUNCTIONS_EMULATOR_HOST: HOSTS.functions,
  };
  for (const [name, value] of Object.entries(expected)) {
    if (process.env[name] !== value) {
      throw new Error(`Safety guard failed: ${name} must equal ${value}. No writes were attempted.`);
    }
  }
  if (process.env.GOOGLE_CLOUD_PROJECT && process.env.GOOGLE_CLOUD_PROJECT !== PROJECT_ID) {
    throw new Error('Safety guard failed: GOOGLE_CLOUD_PROJECT is not the QA project. No writes were attempted.');
  }
  if (process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    throw new Error('Safety guard failed: explicit Google credentials are present. No writes were attempted.');
  }
  if (process.env.DORMEASE_QA_FIXTURE_CONFIRM !== PROJECT_ID) {
    throw new Error(`Safety guard failed: set DORMEASE_QA_FIXTURE_CONFIRM=${PROJECT_ID}. No writes were attempted.`);
  }
  let config;
  try {
    config = JSON.parse(process.env.FIREBASE_CONFIG || '');
  } catch (_) {
    throw new Error('Safety guard failed: FIREBASE_CONFIG must be JSON for the QA project. No writes were attempted.');
  }
  if (config.projectId !== PROJECT_ID) {
    throw new Error('Safety guard failed: FIREBASE_CONFIG projectId is not QA. No writes were attempted.');
  }
}

async function assertEmulatorHub() {
  const response = await fetch('http://127.0.0.1:4410/emulators', {
    signal: AbortSignal.timeout(3000),
  });
  if (!response.ok) throw new Error('QA Emulator Hub did not return HTTP 200. No writes were attempted.');
  const hub = await response.json();
  for (const [name, endpoint] of Object.entries(HOSTS)) {
    const [host, port] = endpoint.split(':');
    const actual = hub[name];
    if (!actual || actual.host !== host || Number(actual.port) !== Number(port)) {
      throw new Error(`Safety guard failed: Hub ${name} endpoint is not ${endpoint}. No writes were attempted.`);
    }
  }
}

function fixtureIdFromArgs() {
  const [id, mode] = process.argv.slice(2);
  if (!id || !/^qa_lifecycle_repair_[a-f0-9]{12}$/.test(id)) {
    throw new Error('Usage: node tools/qa/seed-tenant-lifecycle-repair-fixture.cjs qa_lifecycle_repair_<12 lowercase hex> [--dry-run]');
  }
  if (mode !== undefined && mode !== '--dry-run') {
    throw new Error('Only the optional --dry-run argument is supported.');
  }
  return { id, dryRun: mode === '--dry-run' };
}

function reservationId(roomId, bedNumber) {
  return `${roomId}_${bedNumber.trim().toLowerCase()}`;
}

function chooseAvailableBed(roomDocs, tenantDocs, reservationDocs) {
  const tenants = tenantDocs.map((doc) => ({ id: doc.id, ...doc.data() }));
  const reservations = reservationDocs.map((doc) => ({ id: doc.id, ...doc.data() }));
  for (const roomDoc of roomDocs) {
    const room = roomDoc.data();
    if (room.status !== 'available' || !Number.isInteger(room.capacity) ||
        room.capacity < 1 || room.capacity > 500 ||
        typeof room.roomNumber !== 'string' || !room.roomNumber.trim()) continue;

    const used = new Set();
    for (const reservation of reservations) {
      if (reservation.roomId === roomDoc.id && typeof reservation.bedNumber === 'string') {
        used.add(reservation.bedNumber.trim().toLowerCase());
      }
    }
    for (const tenant of tenants) {
      const status = typeof tenant.status === 'string' ? tenant.status : '';
      const mayStillOccupy = !['inactive', 'moved_out'].includes(status);
      if (mayStillOccupy && tenant.roomId === roomDoc.id && typeof tenant.bedNumber === 'string') {
        used.add(tenant.bedNumber.trim().toLowerCase());
      }
    }
    const bed = bedLabels(room.capacity).find((label) => !used.has(label.toLowerCase()));
    if (bed) return { roomId: roomDoc.id, roomNumber: room.roomNumber.trim(), bedNumber: bed };
  }
  throw new Error('No clearly available bed exists in an available QA room. No writes were attempted.');
}

async function main() {
  assertRuntimeGuards();
  const { id, dryRun } = fixtureIdFromArgs();
  await assertEmulatorHub();

  const app = initializeApp({ projectId: PROJECT_ID }, `qa-fixture-${id}`);
  const db = getFirestore(app);
  const tenantsRef = db.collection('tenants');
  const usersRef = db.collection('users');
  const assignmentsRef = db.collection('roomBedAssignments');
  const [roomSnap, tenantSnap, assignmentSnap, existingFixtureSnap] = await Promise.all([
    db.collection('rooms').get(),
    tenantsRef.get(),
    assignmentsRef.get(),
    tenantsRef.where('qaFixtureType', '==', FIXTURE_TYPE).get(),
  ]);
  if (existingFixtureSnap.size > 0) {
    throw new Error('A tenant lifecycle repair fixture already exists. The one-time seeder will not create another.');
  }

  const slot = chooseAvailableBed(roomSnap.docs, tenantSnap.docs, assignmentSnap.docs);
  const tenantRef = tenantsRef.doc(id);
  const userRef = usersRef.doc(id);
  const assignmentRef = assignmentsRef.doc(reservationId(slot.roomId, slot.bedNumber));
  const [tenantExisting, userExisting, assignmentExisting] = await Promise.all([
    tenantRef.get(), userRef.get(), assignmentRef.get(),
  ]);
  if (tenantExisting.exists || userExisting.exists || assignmentExisting.exists) {
    throw new Error('A target fixture document already exists. No existing document will be overwritten.');
  }

  const suffix = id.slice(-12);
  const fullName = `QA Legacy Repair Fixture ${suffix}`;
  const email = `${id}@example.test`;
  const tenant = {
    fullName,
    username: email,
    contactNumber: '+639000000000',
    roomId: slot.roomId,
    roomNumber: slot.roomNumber,
    bedNumber: slot.bedNumber,
    status: INVALID_STATUS,
    onboardingStatus: 'pending',
    province: '',
    city: '',
    barangay: '',
    street: '',
    address: 'Synthetic QA fixture only',
    emergencyName: '',
    emergencyRelationship: '',
    emergencyNumber: '',
    qaFixtureType: FIXTURE_TYPE,
    createdAt: FieldValue.serverTimestamp(),
  };
  const profile = {
    fullName,
    username: email,
    role: 'tenant',
    tenantAccessDisabled: false,
    onboardingStatus: 'pending',
    qaFixtureType: FIXTURE_TYPE,
    createdAt: FieldValue.serverTimestamp(),
  };
  const reservation = {
    tenantId: id,
    roomId: slot.roomId,
    bedNumber: slot.bedNumber,
    assignedAt: FieldValue.serverTimestamp(),
    qaFixtureType: FIXTURE_TYPE,
  };

  if (dryRun) {
    console.log(JSON.stringify({
      result: 'DRY_RUN_PASS', projectId: PROJECT_ID, id, fullName,
      initialStatus: INVALID_STATUS, targetForUI: 'pending',
      roomId: slot.roomId, roomNumber: slot.roomNumber, bedNumber: slot.bedNumber,
      documentsToCreate: ['tenants/{id}', 'users/{id}', 'roomBedAssignments/{roomId}_{bed}'],
      authAccountCreated: false, billingOrPaymentCreated: false, writesPerformed: false,
    }, null, 2));
    return;
  }

  await db.runTransaction(async (tx) => {
    const [roomCurrent, tenantCurrent, userCurrent, assignmentCurrent, fixtureCurrent,
      roomTenantsCurrent, roomAssignmentsCurrent] = await Promise.all([
      tx.get(db.doc(`rooms/${slot.roomId}`)),
      tx.get(tenantRef),
      tx.get(userRef),
      tx.get(assignmentRef),
      tx.get(tenantsRef.where('qaFixtureType', '==', FIXTURE_TYPE)),
      tx.get(tenantsRef.where('roomId', '==', slot.roomId)),
      tx.get(assignmentsRef.where('roomId', '==', slot.roomId)),
    ]);
    if (!roomCurrent.exists || roomCurrent.data().status !== 'available' ||
        roomCurrent.data().roomNumber !== slot.roomNumber ||
        roomCurrent.data().capacity < 1 ||
        !bedLabels(roomCurrent.data().capacity).some((label) => label.toLowerCase() === slot.bedNumber.toLowerCase())) {
      throw new Error('The selected room changed or is no longer eligible. No writes were committed.');
    }
    if (tenantCurrent.exists || userCurrent.exists || assignmentCurrent.exists || fixtureCurrent.size > 0) {
      throw new Error('A fixture document or lifecycle repair fixture appeared before commit. No writes were committed.');
    }
    const bedKey = slot.bedNumber.toLowerCase();
    const tenantClaimsBed = roomTenantsCurrent.docs.some((doc) => {
      const data = doc.data();
      const status = typeof data.status === 'string' ? data.status : '';
      return !['inactive', 'moved_out'].includes(status) &&
        typeof data.bedNumber === 'string' && data.bedNumber.trim().toLowerCase() === bedKey;
    });
    const reservationClaimsBed = roomAssignmentsCurrent.docs.some((doc) =>
      typeof doc.data().bedNumber === 'string' &&
      doc.data().bedNumber.trim().toLowerCase() === bedKey);
    if (tenantClaimsBed || reservationClaimsBed) {
      throw new Error('The selected bed became occupied before commit. No writes were committed.');
    }
    tx.create(tenantRef, tenant);
    tx.create(userRef, profile);
    tx.create(assignmentRef, reservation);
  });

  const [createdTenant, createdProfile, createdAssignment] = await Promise.all([
    tenantRef.get(), userRef.get(), assignmentRef.get(),
  ]);
  if (!createdTenant.exists || !createdProfile.exists || !createdAssignment.exists ||
      createdTenant.data().status !== INVALID_STATUS ||
      createdProfile.data().role !== 'tenant' || createdAssignment.data().tenantId !== id) {
    throw new Error('Post-create verification failed. Stop and inspect the QA Emulator before any repair action.');
  }
  console.log(JSON.stringify({
    result: 'CREATED_AND_VERIFIED', projectId: PROJECT_ID, id, fullName,
    initialStatus: createdTenant.data().status,
    roomId: createdTenant.data().roomId, roomNumber: createdTenant.data().roomNumber,
    bedNumber: createdTenant.data().bedNumber,
    profileRole: createdProfile.data().role,
    assignmentTenantId: createdAssignment.data().tenantId,
    authAccountCreated: false, billingOrPaymentCreated: false,
    fieldsCreated: Object.keys(createdTenant.data()).sort(),
  }, null, 2));
}

main().catch((error) => {
  console.error(`QA fixture seeder stopped: ${error.message}`);
  process.exitCode = 1;
});
