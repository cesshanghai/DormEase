const { before, after, test } = require('node:test');
const assert = require('node:assert/strict');
const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { calculateLateFee } = require('./billing');
const { guestApplicationDocumentId } = require('./input_validation');
const { manilaCalendarDate, addCalendarDays } = require('./application_confirmation');
const { manilaDateStart } = require('./tenant_lifecycle');

const projectId = process.env.GCLOUD_PROJECT || 'demo-dormease';
const adminApp = initializeApp({ projectId }, 'dormease-emulator-tests');
const auth = getAuth(adminApp);
const db = getFirestore(adminApp);
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST || '127.0.0.1:9099';
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const functionsHost = process.env.FUNCTIONS_EMULATOR_HOST || '127.0.0.1:5001';
const baseAuth = `http://${authHost}/identitytoolkit.googleapis.com/v1`;
const baseFirestore = `http://${firestoreHost}/v1/projects/${projectId}/databases/(default)/documents`;
const baseFunctions = `http://${functionsHost}/${projectId}/us-central1`;
const suffix = `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`;
function manilaMonth(date = new Date()) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit',
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map(({ type, value }) => [type, value]));
  return `${values.year}-${values.month}`;
}
function nextMonth(month) {
  const [year, number] = month.split('-').map(Number);
  return number === 12
    ? `${year + 1}-01`
    : `${year}-${String(number + 1).padStart(2, '0')}`;
}
const createdAuthUids = new Set();
const createdStaffIds = new Set();
const createdMaintenanceIds = new Set();
let adminToken;
let tenantToken;
let otherTenantToken;
let tenantAToken;
let staffToken;
let otherStaffToken;
let staffUid;
let staffId;
let otherStaffUid;
let otherStaffId;
let roomA;
let roomB;
let roomC;
let tenantA;
let tenantUid;
let originalReceiptCounter;
let emulatorSetupComplete = false;

async function deleteOwnedDocs(refs) {
  for (let start = 0; start < refs.length; start += 400) {
    const batch = db.batch();
    for (const ref of refs.slice(start, start + 400)) batch.delete(ref);
    await batch.commit();
  }
}

async function signUp(email, password = 'LocalTest-12345') {
  const response = await fetch(`${baseAuth}/accounts:signUp?key=emulator-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const body = await response.json();
  assert.equal(response.ok, true, JSON.stringify(body));
  createdAuthUids.add(body.localId);
  return body;
}

async function tokenFor(email, password = 'LocalTest-12345') {
  const response = await fetch(`${baseAuth}/accounts:signInWithPassword?key=emulator-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email, password, returnSecureToken: true }),
  });
  const body = await response.json();
  assert.equal(response.ok, true, JSON.stringify(body));
  return body.idToken;
}

async function setPasswordFromEmulatorEmail(email, newPassword = 'TenantSet-12345') {
  const emailResult = await fetch(`${baseAuth}/accounts:sendOobCode?key=emulator-key`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ requestType: 'PASSWORD_RESET', email }),
  });
  const emailBody = await emailResult.json();
  assert.equal(emailResult.ok, true, JSON.stringify(emailBody));
  // With email-enumeration protection, sendOobCode only returns the email.
  // The Auth Emulator exposes the generated action code on its local test API.
  const codesResponse = await fetch(`${baseAuth.replace('/identitytoolkit.googleapis.com/v1', '')}/emulator/v1/projects/${projectId}/oobCodes`);
  const codesBody = await codesResponse.json();
  const matchingCode = (codesBody.oobCodes || []).find((item) =>
    item.email === email && item.requestType === 'PASSWORD_RESET');
  assert.ok(matchingCode?.oobCode, JSON.stringify({ emailBody, codesBody }));
  // This Auth Emulator version emits the reset action but returns NOT_IMPLEMENTED
  // for applying PASSWORD_RESET OOB codes. Set the test password through its
  // local Admin SDK and then validate the actual authenticated completion call.
  const user = await auth.getUserByEmail(email);
  await auth.updateUser(user.uid, { password: newPassword });
  return { idToken: await tokenFor(email, newPassword), oobCode: matchingCode.oobCode };
}

async function callFunction(name, data, token) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  const response = await fetch(`${baseFunctions}/${name}`, {
    method: 'POST',
    headers,
    body: JSON.stringify({ data }),
  });
  return { response, body: await response.json() };
}

function expectCallableError(result, status) {
  assert.equal(result.body.error?.status, status, JSON.stringify(result.body));
}

function firestoreDocument(fields) {
  const encode = (value) => {
    if (value instanceof Timestamp) return { timestampValue: value.toDate().toISOString() };
    if (typeof value === 'string') return { stringValue: value };
    if (typeof value === 'boolean') return { booleanValue: value };
    if (typeof value === 'number') {
      return Number.isInteger(value)
        ? { integerValue: String(value) }
        : { doubleValue: value };
    }
    return { nullValue: 'NULL_VALUE' };
  };
  return { fields: Object.fromEntries(Object.entries(fields).map(([key, value]) => [key, encode(value)])) };
}

async function directFirestore(path, method, token, fields, updateMask = false) {
  const url = new URL(`${baseFirestore}/${path}`);
  if (fields && updateMask) {
    for (const key of Object.keys(fields)) url.searchParams.append('updateMask.fieldPaths', key);
  }
  const response = await fetch(url, {
    method,
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    ...(fields ? { body: JSON.stringify(firestoreDocument(fields)) } : {}),
  });
  return response;
}

async function directFirestoreProofWithServerTimestamp(path, token, fields) {
  const timestampField = 'proofSubmittedAt';
  const { [timestampField]: _timestamp, ...updateFields } = fields;
  const encoded = firestoreDocument(updateFields);
  const response = await fetch(`${baseFirestore}:commit`, {
    method: 'POST',
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      writes: [{
        update: {
          name: `projects/${projectId}/databases/(default)/documents/${path}`,
          fields: encoded.fields,
        },
        updateMask: { fieldPaths: Object.keys(updateFields) },
        updateTransforms: [{
          fieldPath: timestampField,
          setToServerValue: 'REQUEST_TIME',
        }],
      }],
    }),
  });
  return response;
}

async function directFirestoreQuery(structuredQuery, token) {
  const headers = { 'Content-Type': 'application/json' };
  if (token) headers.Authorization = `Bearer ${token}`;
  const response = await fetch(`${baseFirestore}:runQuery`, {
    method: 'POST',
    headers,
    body: JSON.stringify({ structuredQuery }),
  });
  return { response, body: await response.json() };
}

before(async () => {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, firestoreHost,
    'Tests require the local Firestore emulator.');
  assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, authHost,
    'Tests require the local Auth emulator.');
  assert.match(projectId, /^demo-dormease(?:-qa)?$/,
    'Tests require a local DormEase demo project ID.');
  const counterSnapshot = await db.doc('counters/receipt').get();
  originalReceiptCounter = counterSnapshot.exists ? counterSnapshot.data() : null;
  emulatorSetupComplete = true;

  const admin = await signUp(`admin-${suffix}@example.test`);
  adminToken = admin.idToken;
  await db.doc(`users/${admin.localId}`).set({
    role: 'admin', username: admin.email, fullName: 'Synthetic Admin',
  });

  const tenant = await signUp(`tenant-${suffix}@example.test`);
  tenantUid = tenant.localId;
  tenantToken = tenant.idToken;
  await db.doc(`users/${tenant.localId}`).set({ role: 'tenant', tenantAccessDisabled: false });
  await db.doc(`tenants/${tenant.localId}`).set({
    fullName: 'Synthetic Tenant', username: tenant.email, status: 'active',
    roomId: 'seed-room', roomNumber: 'S-0', bedNumber: 'A',
  });

  const other = await signUp(`other-${suffix}@example.test`);
  otherTenantToken = other.idToken;
  await db.doc(`users/${other.localId}`).set({ role: 'tenant', tenantAccessDisabled: false });
  await db.doc(`tenants/${other.localId}`).set({
    fullName: 'Other Synthetic Tenant', username: other.email, status: 'active',
  });

  const staffAuth = await signUp(`staff-${suffix}@example.test`);
  staffUid = staffAuth.localId;
  staffToken = staffAuth.idToken;
  staffId = `test-${suffix}`;
  await db.doc(`staff/${staffId}`).set({
    fullName: 'Synthetic Active Staff', status: 'active',
  });
  const otherStaffAuth = await signUp(`other-staff-${suffix}@example.test`);
  otherStaffUid = otherStaffAuth.localId;
  otherStaffToken = otherStaffAuth.idToken;
  otherStaffId = `other-test-${suffix}`;
  await db.doc(`staff/${otherStaffId}`).set({
    fullName: 'Other Synthetic Staff', status: 'active', authUid: otherStaffUid,
  });
  await db.doc(`users/${otherStaffUid}`).set({
    role: 'staff', staffId: otherStaffId, username: otherStaffAuth.email,
  });

  let result = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-1`, capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  roomA = result.body.result.roomId;
  result = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-2`, capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  roomB = result.body.result.roomId;
  result = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-3`, capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  roomC = result.body.result.roomId;
});

after(async () => {
  if (emulatorSetupComplete) {
    const ownedUids = new Set(createdAuthUids);
    const [roomsSnapshot, reservationsSnapshot, billsSnapshot, announcementsSnapshot, bedspacesSnapshot, activitySnapshot] =
      await Promise.all([
        db.collection('rooms').get(),
        db.collection('roomBedAssignments').get(),
        db.collection('bills').get(),
        db.collection('announcements').get(),
        db.collection('bedspaces').get(),
        db.collection('adminActivity').get(),
      ]);
    const ownedRooms = roomsSnapshot.docs.filter((doc) =>
      doc.id.includes(suffix) || String(doc.data().roomNumber || '').startsWith(`R-${suffix}-`));
    const ownedRoomIds = new Set(ownedRooms.map((doc) => doc.id));
    const ownedReservations = reservationsSnapshot.docs.filter((doc) => {
      const data = doc.data();
      return ownedUids.has(data.tenantId) || ownedRoomIds.has(data.roomId);
    });
    const ownedBedspaces = bedspacesSnapshot.docs.filter((doc) => ownedRoomIds.has(doc.data().roomId));
    const ownedBills = billsSnapshot.docs.filter((doc) => ownedUids.has(doc.data().tenantId));
    const ownedPaymentHistory = (await Promise.all(ownedBills.map((bill) =>
      bill.ref.collection('payments').get(),
    ))).flatMap((snapshot) => snapshot.docs.map((doc) => doc.ref));
    const ownedAnnouncements = announcementsSnapshot.docs.filter((doc) => doc.id.includes(suffix));
    const guestApps = await db.collection('guestApplications')
      .where('email', '==', `guest-onboard-${suffix}@example.test`).get();
    const refs = [
      ...ownedReservations.map((doc) => doc.ref),
      ...ownedBedspaces.map((doc) => doc.ref),
      ...ownedBills.map((doc) => doc.ref),
      ...ownedPaymentHistory,
      ...ownedAnnouncements.map((doc) => doc.ref),
      ...activitySnapshot.docs
        .filter((doc) => String(doc.data().subjectId || '').includes(suffix))
        .map((doc) => doc.ref),
      ...[...createdMaintenanceIds].map((id) => db.doc(`maintenance/${id}`)),
      ...guestApps.docs.map((doc) => doc.ref),
      ...ownedRooms.map((doc) => doc.ref),
      db.doc(`tenants/public-room-occupant-${suffix}`),
      ...[...ownedUids].flatMap((uid) => [db.doc(`users/${uid}`), db.doc(`tenants/${uid}`)]),
      ...[...createdStaffIds].map((id) => db.doc(`staff/${id}`)),
      db.doc(`staff/${staffId}`),
      db.doc(`staff/${otherStaffId}`),
    ];
    await deleteOwnedDocs(refs);

    // Preserve any pre-existing emulator counter; only remove the one created by
    // this suite when no counter existed before the run.
    const counterRef = db.doc('counters/receipt');
    if (originalReceiptCounter) await counterRef.set(originalReceiptCounter);
    else await counterRef.delete().catch(() => {});

    // guestApplicationRateLimits is keyed by the emulator's shared request IP,
    // so deleting it could erase another local user's rate-limit state.
    for (const uid of createdAuthUids) {
      try { await auth.deleteUser(uid); } catch (_) { /* emulator teardown cleanup */ }
    }
    await deleteApp(adminApp);
  }
});

test('callable authorization rejects unauthenticated and non-admin callers', async () => {
  const unauthenticated = await callFunction('manageRoom', {
    action: 'create', roomNumber: 'unauth', capacity: 1, monthlyRate: 1, status: 'available',
  });
  expectCallableError(unauthenticated, 'UNAUTHENTICATED');

  const nonAdmin = await callFunction('manageRoom', {
    action: 'create', roomNumber: 'nonadmin', capacity: 1, monthlyRate: 1, status: 'available',
  }, tenantToken);
  expectCallableError(nonAdmin, 'PERMISSION_DENIED');

  const nonAdminOnboarding = await callFunction('requestTenantOnboardingEmail', {
    tenantId: tenantA || 'unknown-tenant',
  }, tenantToken);
  expectCallableError(nonAdminOnboarding, 'PERMISSION_DENIED');

  expectCallableError(await callFunction('refreshLateFees', {}), 'UNAUTHENTICATED');
  expectCallableError(await callFunction('generateBilling', {
    year: 2098, month: 1, dueDate: '2098-01-07',
  }, tenantToken), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('deleteBill', { billId: 'not-a-bill' }, tenantToken), 'PERMISSION_DENIED');
});

test('late fee refresh and settlement are server-calculated and idempotent', async () => {
  const billId = `${tenantUid}-latefee-${suffix}`;
  const dueDate = new Date('2026-01-01T00:00:00+08:00');
  await db.doc(`bills/${billId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', month: '2026-01',
    amount: 1000, lateFee: 0, overdueDays: 0, dueDate: Timestamp.fromDate(dueDate),
    status: 'pending', hasProof: true, paymentMethod: 'GCash',
  });

  let result = await callFunction('refreshLateFees', {}, tenantToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  const expected = calculateLateFee(dueDate, new Date());
  let bill = (await db.doc(`bills/${billId}`).get()).data();
  assert.equal(bill.lateFee, expected.lateFee);
  assert.equal(bill.overdueDays, expected.overdueDays);
  await callFunction('refreshLateFees', {}, tenantToken);
  bill = (await db.doc(`bills/${billId}`).get()).data();
  assert.equal(bill.lateFee, expected.lateFee, 'repeat refresh must not add another fee');

  const concurrentSettlements = await Promise.all([
    callFunction('verifyBillPayment', { billId }, adminToken),
    callFunction('verifyBillPayment', { billId }, adminToken),
  ]);
  for (const settled of concurrentSettlements) {
    assert.equal(settled.response.ok, true, JSON.stringify(settled.body));
  }
  const repeated = await callFunction('verifyBillPayment', { billId }, adminToken);
  assert.equal(repeated.response.ok, true, JSON.stringify(repeated.body));
  bill = (await db.doc(`bills/${billId}`).get()).data();
  assert.equal(bill.status, 'paid');
  assert.equal(bill.lateFee, expected.lateFee);
  assert.equal(bill.verifiedBy, (await auth.verifyIdToken(adminToken)).uid);
  assert.equal(bill.rentPaid, 1000);
  assert.equal(bill.lateFeePaid, expected.lateFee);
  const paymentHistory = await db.doc(`bills/${billId}`).collection('payments').get();
  assert.equal(paymentHistory.size, 1, 'repeated proof settlement must not duplicate payment history');
  const paymentId = paymentHistory.docs[0].id;
  const adminHistoryRead = await directFirestore(
    `bills/${billId}/payments/${paymentId}`, 'GET', adminToken,
  );
  assert.equal(adminHistoryRead.status, 200,
    'Admin can read the payment history path used by the Admin UI');
  const ownerHistoryRead = await directFirestore(
    `bills/${billId}/payments/${paymentId}`, 'GET', tenantToken,
  );
  assert.equal(ownerHistoryRead.status, 200,
    'the bill owner can read their own payment history');
  const otherHistoryRead = await directFirestore(
    `bills/${billId}/payments/${paymentId}`, 'GET', otherTenantToken,
  );
  assert.equal(otherHistoryRead.status, 403,
    'another tenant cannot read this payment history');
  const adminHistoryList = await directFirestore(
    `bills/${billId}/payments`, 'GET', adminToken,
  );
  assert.equal(adminHistoryList.status, 200,
    'Admin can list the nested payment collection queried by the UI');
  const otherHistoryList = await directFirestore(
    `bills/${billId}/payments`, 'GET', otherTenantToken,
  );
  assert.equal(otherHistoryList.status, 403,
    'another tenant cannot list a different tenant payment history');
  await db.doc(`bills/${billId}/payments/legacy-${suffix}`).set({
    amount: 125, rentAmount: 125, lateFeeAmount: 0,
    method: 'Cash', paymentDate: Timestamp.fromDate(new Date()),
  });
  const multipleHistoryResponse = await directFirestore(
    `bills/${billId}/payments`, 'GET', adminToken,
  );
  assert.equal(multipleHistoryResponse.status, 200);
  const multipleHistory = await multipleHistoryResponse.json();
  assert.equal(multipleHistory.documents?.length, 2,
    'the Admin collection read used by Flutter returns all payment records');
  const removed = await callFunction('deleteBill', { billId }, adminToken);
  expectCallableError(removed, 'FAILED_PRECONDITION');
});

test('payment history collection reads allow Admin and owner when empty, but deny other tenants', async () => {
  const billId = `${tenantUid}-empty-history-${suffix}`;
  await db.doc(`bills/${billId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', month: manilaMonth(),
    amount: 1000, lateFee: 0, status: 'pending', hasProof: false,
  });

  const adminRead = await directFirestore(`bills/${billId}/payments`, 'GET', adminToken);
  assert.equal(adminRead.status, 200,
    'Admin may query an empty payment subcollection');
  const emptyResult = await adminRead.json();
  assert.equal(emptyResult.documents?.length ?? 0, 0,
    'a successful empty collection read is distinct from a permission error');

  const ownerRead = await directFirestore(`bills/${billId}/payments`, 'GET', tenantToken);
  assert.equal(ownerRead.status, 200,
    'the bill owner may query their empty payment history');
  const otherTenantRead = await directFirestore(
    `bills/${billId}/payments`, 'GET', otherTenantToken,
  );
  assert.equal(otherTenantRead.status, 403,
    'another Tenant cannot query an empty collection under someone else\'s bill');
});

test('payment history rule allows scoped reads and denies all client writes', async () => {
  const billId = `${tenantUid}-payment-rule-${suffix}`;
  const paymentRef = db.doc(`bills/${billId}/payments/payment-${suffix}`);
  await db.doc(`bills/${billId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', month: manilaMonth(),
    amount: 1000, lateFee: 0, status: 'paid', hasProof: false,
  });
  await paymentRef.set({
    amount: 1000, rentAmount: 1000, lateFeeAmount: 0,
    method: 'GCash', paymentDate: Timestamp.fromDate(new Date()),
  });

  assert.equal((await directFirestore(paymentRef.path, 'GET', adminToken)).status, 200,
    'Admin can read the itemized record');
  assert.equal((await directFirestore(paymentRef.path, 'GET', tenantToken)).status, 200,
    'Tenant can read their own itemized record');
  assert.equal((await directFirestore(paymentRef.path, 'GET', otherTenantToken)).status, 403,
    'Tenant cannot read another tenant\'s itemized record');
  assert.equal((await directFirestore(paymentRef.path, 'GET', null)).status, 403,
    'unauthenticated users cannot read itemized records');

  const createFields = {
    amount: 10, rentAmount: 10, lateFeeAmount: 0,
    method: 'Cash', paymentDate: Timestamp.fromDate(new Date()),
  };
  assert.equal((await directFirestore(
    `bills/${billId}/payments`, 'POST', adminToken, createFields,
  )).status, 403, 'Admin client cannot create payment records');
  assert.equal((await directFirestore(
    `bills/${billId}/payments`, 'POST', tenantToken, createFields,
  )).status, 403, 'Tenant client cannot create payment records');

  const updateFields = { amount: 1 };
  assert.equal((await directFirestore(paymentRef.path, 'PATCH', adminToken, updateFields)).status, 403,
    'Admin client cannot update payment records');
  assert.equal((await directFirestore(paymentRef.path, 'PATCH', tenantToken, updateFields)).status, 403,
    'Tenant client cannot update payment records');
  assert.equal((await directFirestore(paymentRef.path, 'DELETE', adminToken)).status, 403,
    'Admin client cannot delete payment records');
  assert.equal((await directFirestore(paymentRef.path, 'DELETE', tenantToken)).status, 403,
    'Tenant client cannot delete payment records');
});

test('bill cancellation preserves financial records and blocks deletion', async () => {
  const proofBillId = `${tenantUid}-delete-proof-${suffix}`;
  const proofBill = db.doc(`bills/${proofBillId}`);
  await proofBill.set({
    tenantId: tenantUid, amount: 1000, lateFee: 0, status: 'pending',
    hasProof: true,
    proofUrl: 'https://res.cloudinary.com/dormease-test/image/upload/proof.png',
    proofAmount: 1000,
  });
  const proofCancel = await callFunction('cancelBill', {
    billId: proofBillId, reason: 'Synthetic proof preservation check',
  }, adminToken);
  expectCallableError(proofCancel, 'FAILED_PRECONDITION');
  assert.equal((await proofBill.get()).data().proofUrl,
    'https://res.cloudinary.com/dormease-test/image/upload/proof.png');

  const partialBillId = `${tenantUid}-delete-partial-${suffix}`;
  const partialBill = db.doc(`bills/${partialBillId}`);
  await partialBill.set({
    tenantId: tenantUid, amount: 1000, rentPaid: 250, lateFee: 0,
    lateFeePaid: 0, status: 'partially_paid', hasProof: false,
  });
  const partialCancel = await callFunction('cancelBill', {
    billId: partialBillId, reason: 'Synthetic partial payment check',
  }, adminToken);
  expectCallableError(partialCancel, 'FAILED_PRECONDITION');
  assert.equal((await partialBill.get()).data().rentPaid, 250);

  const unpaidBillId = `${tenantUid}-delete-unpaid-${suffix}`;
  const unpaidBill = db.doc(`bills/${unpaidBillId}`);
  await unpaidBill.set({
    tenantId: tenantUid, amount: 1000, rentPaid: 0, lateFee: 0,
    lateFeePaid: 0, status: 'pending', hasProof: false,
  });
  const deletion = await callFunction('deleteBill', { billId: unpaidBillId }, adminToken);
  expectCallableError(deletion, 'FAILED_PRECONDITION');
  assert.equal((await unpaidBill.get()).exists, true,
    'legacy delete endpoint must preserve the bill document');
  const cancelled = await callFunction('cancelBill', {
    billId: unpaidBillId, reason: 'Synthetic cancellation regression test',
  }, adminToken);
  assert.equal(cancelled.response.ok, true, JSON.stringify(cancelled.body));
  const cancelledBill = (await unpaidBill.get()).data();
  assert.equal(cancelledBill.status, 'cancelled');
  assert.equal(cancelledBill.cancellationReason,
    'Synthetic cancellation regression test');
  assert.equal(cancelledBill.cancelledBy,
    (await auth.verifyIdToken(adminToken)).uid);
  assert.ok(cancelledBill.cancelledAt);
  const cancelledHistoryRead = await directFirestore(
    `bills/${unpaidBillId}/payments`, 'GET', adminToken,
  );
  assert.equal(cancelledHistoryRead.status, 200,
    'Admin payment history access is independent of the bill status');
  assert.equal((await cancelledHistoryRead.json()).documents?.length ?? 0, 0,
    'a cancelled bill with no transactions returns a valid empty history');
  const repeatedCancellation = await callFunction('cancelBill', {
    billId: unpaidBillId, reason: 'Duplicate retry must not overwrite audit data',
  }, adminToken);
  assert.equal(repeatedCancellation.response.ok, true,
    JSON.stringify(repeatedCancellation.body));
  assert.equal(repeatedCancellation.body.result.alreadyCancelled, true);
  assert.equal((await unpaidBill.get()).data().cancellationReason,
    'Synthetic cancellation regression test');
  const deletionActivity = await db.collection('adminActivity')
    .where('subjectId', '==', unpaidBillId).get();
  assert.equal(deletionActivity.size, 1,
    'successful bill cancellation is recorded in Admin activity');
});

test('manual partial payments are atomic, idempotent, rent-first, and preserve history', async () => {
  const billId = `${tenantUid}-partial-${suffix}`;
  const dueDate = new Date(Date.now() - 9 * 86400000);
  await db.doc(`bills/${billId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', month: '2026-11',
    amount: 1000, lateFee: 0, lateFeePaid: 0, rentPaid: 0, overdueDays: 0,
    dueDate: Timestamp.fromDate(dueDate), status: 'pending', hasProof: false,
  });
  const request = {
    tenantId: tenantUid, billId, amount: 600,
    dueDate: '2026-11-01', paymentDate: new Date().toISOString().slice(0, 10),
    method: 'Cash', transactionId: `partial_${suffix}`,
    address: '', notes: 'Synthetic partial payment', receiptUrl: null,
  };
  const futureDated = await callFunction('recordManualPayment', {
    ...request, paymentDate: '2098-01-01', transactionId: `future_payment_${suffix}`,
  }, adminToken);
  expectCallableError(futureDated, 'INVALID_ARGUMENT');
  const concurrent = await Promise.all([
    callFunction('recordManualPayment', request, adminToken),
    callFunction('recordManualPayment', request, adminToken),
  ]);
  for (const result of concurrent) assert.equal(result.response.ok, true, JSON.stringify(result.body));
  let bill = (await db.doc(`bills/${billId}`).get()).data();
  const expectedFee = calculateLateFee(dueDate, new Date()).lateFee;
  assert.equal(expectedFee, 50);
  assert.equal(bill.status, 'partially_paid');
  assert.equal(bill.amount, 1000, 'payment must not overwrite rent snapshot');
  assert.equal(bill.rentPaid, 600);
  assert.equal(bill.lateFee, 50);
  assert.equal(bill.lateFeePaid, 0);
  assert.equal((await db.doc(`bills/${billId}`).collection('payments').get()).size, 1);
  const directFinancialEdit = await directFirestore(`bills/${billId}`, 'PATCH', adminToken, { rentPaid: 900 }, true);
  assert.equal(directFinancialEdit.status, 403, 'client Admin cannot bypass payment callables');
  const directPaymentCreate = await directFirestore(
    `bills/${billId}/payments/forged`, 'PATCH', tenantToken,
    { amount: 1, method: 'Cash' },
  );
  assert.equal(directPaymentCreate.status, 403, 'payment ledger is server-write-only');
  const tenantHistoryRead = await directFirestore(
    `bills/${billId}/payments/partial_${suffix}`, 'GET', tenantToken,
  );
  assert.equal(tenantHistoryRead.status, 200, 'tenant may read own bill history');

  const repeat = await callFunction('recordManualPayment', request, adminToken);
  assert.equal(repeat.response.ok, true, JSON.stringify(repeat.body));
  assert.equal(repeat.body.result.alreadyRecorded, true);
  const second = await callFunction('recordManualPayment', {
    ...request, amount: 450, transactionId: `partial_two_${suffix}`,
  }, adminToken);
  assert.equal(second.response.ok, true, JSON.stringify(second.body));
  bill = (await db.doc(`bills/${billId}`).get()).data();
  assert.equal(bill.status, 'paid');
  assert.equal(bill.rentPaid, 1000);
  assert.equal(bill.lateFeePaid, 50);
  assert.equal((await db.doc(`bills/${billId}`).collection('payments').get()).size, 2);

  const overpay = await callFunction('recordManualPayment', {
    ...request, amount: 1, transactionId: `overpay_${suffix}`,
  }, adminToken);
  expectCallableError(overpay, 'FAILED_PRECONDITION');
});

test('manual payment cannot seed a bill before an official eligible move-in cycle', async () => {
  const tenantRef = db.doc(`tenants/${tenantUid}`);
  await tenantRef.update({ roomId: roomA, roomNumber: `R-${suffix}-1` });
  const dueDate = '2098-01-07';
  const missingMoveInBillId = `${tenantUid}_2098-01`;
  const missingMoveIn = await callFunction('recordManualPayment', {
    tenantId: tenantUid, amount: 100, dueDate,
    paymentDate: new Date().toISOString().slice(0, 10),
    method: 'Cash', transactionId: `missing_move_in_${suffix}`,
    address: '', notes: '', receiptUrl: null,
  }, adminToken);
  expectCallableError(missingMoveIn, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`bills/${missingMoveInBillId}`).get()).exists, false);

  await tenantRef.update({ moveInDate: Timestamp.fromDate(new Date('2099-02-01T00:00:00+08:00')) });
  const futureMoveIn = await callFunction('recordManualPayment', {
    tenantId: tenantUid, amount: 100, dueDate,
    paymentDate: new Date().toISOString().slice(0, 10),
    method: 'Cash', transactionId: `future_move_in_${suffix}`,
    address: '', notes: '', receiptUrl: null,
  }, adminToken);
  expectCallableError(futureMoveIn, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`bills/${missingMoveInBillId}`).get()).exists, false);
  await tenantRef.update({ moveInDate: FieldValue.delete() });
});

test('tenant GCash proof records the submitted partial amount instead of settling the full bill', async () => {
  const invalidBillId = `${tenantUid}-proof-over-${suffix}`;
  await db.doc(`bills/${invalidBillId}`).set({
    tenantId: tenantUid, month: '2097-03', amount: 1000, rentPaid: 0,
    lateFee: 0, lateFeePaid: 0, status: 'pending', hasProof: false,
  });
  const overBalanceProof = await directFirestore(`bills/${invalidBillId}`, 'PATCH', tenantToken, {
    hasProof: true,
    proofUrl: 'https://res.cloudinary.com/dormease-test/image/upload/synthetic.png',
    proofAmount: 1001,
    paymentMethod: 'GCash',
    proofSubmittedAt: Timestamp.now(),
    rejectionReason: null,
  }, true);
  assert.equal(overBalanceProof.status, 403, 'Rules reject a proof amount above the current balance');

  // Bill.fromDoc interprets missing legacy status/proof flags as pending and
  // no proof. Firestore Rules must accept the same safe legacy bill state.
  const legacyBillId = `${tenantUid}-proof-legacy-${suffix}`;
  await db.doc(`bills/${legacyBillId}`).set({
    tenantId: tenantUid, amount: 1000, lateFee: 0, dueDate: Timestamp.now(),
  });
  const legacyProof = await directFirestoreProofWithServerTimestamp(
      `bills/${legacyBillId}`, tenantToken, {
    hasProof: true,
    proofUrl: 'https://res.cloudinary.com/dormease-test/image/upload/legacy.png',
    proofAmount: 300,
    paymentMethod: 'GCash',
    proofSubmittedAt: null,
    rejectionReason: null,
  });
  assert.equal(legacyProof.status, 200,
    'owner can submit proof for a legacy bill with omitted status/proof fields');

  const billId = `${tenantUid}-proof-partial-${suffix}`;
  const billRef = db.doc(`bills/${billId}`);
  await billRef.set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', month: '2097-02',
    amount: 1000, rentPaid: 0, lateFee: 0, lateFeePaid: 0,
    dueDate: Timestamp.fromDate(new Date('2097-02-01T00:00:00+08:00')),
    status: 'pending', hasProof: false, paymentMethod: null,
  });
  const invalidAttempts = [
    ['fractional-cent amount', { proofAmount: 1.234 }],
    ['zero amount', { proofAmount: 0 }],
    ['negative amount', { proofAmount: -1 }],
    ['invalid URL', { proofUrl: 'https://example.test/proof.png' }],
    ['forged timestamp', { proofSubmittedAt: Timestamp.fromDate(new Date('2000-01-01T00:00:00Z')) }],
    ['wrong payment method', { paymentMethod: 'Cash' }],
    ['attempt to mark bill paid', { status: 'paid' }],
  ];
  const proofFields = {
    hasProof: true,
    proofUrl: 'https://res.cloudinary.com/dormease-test/image/upload/synthetic.png',
    proofAmount: 300,
    paymentMethod: 'GCash',
    proofSubmittedAt: Timestamp.now(),
    rejectionReason: null,
  };
  for (const [label, override] of invalidAttempts) {
    const attemptedFields = {
      ...proofFields,
      ...override,
    };
    const result = label === 'forged timestamp'
      ? await directFirestore(`bills/${billId}`, 'PATCH', tenantToken, attemptedFields, true)
      : await directFirestoreProofWithServerTimestamp(
          `bills/${billId}`, tenantToken, attemptedFields,
        );
    assert.equal(result.status, 403, `Rules reject ${label}`);
  }

  const wrongTenantBillId = `${(await auth.verifyIdToken(otherTenantToken)).uid}-wrong-owner-${suffix}`;
  await db.doc(`bills/${wrongTenantBillId}`).set({
    tenantId: (await auth.verifyIdToken(otherTenantToken)).uid,
    amount: 1000, lateFee: 0, status: 'pending', hasProof: false,
  });
  const wrongOwnerProof = await directFirestoreProofWithServerTimestamp(
    `bills/${wrongTenantBillId}`, tenantToken, proofFields,
  );
  assert.equal(wrongOwnerProof.status, 403, 'Rules reject another Tenant writing this bill');

  const tenantProfileRef = db.doc(`users/${tenantUid}`);
  await tenantProfileRef.update({ tenantAccessDisabled: true });
  try {
    const disabledTenantProof = await directFirestoreProofWithServerTimestamp(
      `bills/${billId}`, tenantToken, proofFields,
    );
    assert.equal(disabledTenantProof.status, 403, 'Rules reject a disabled Tenant');
  } finally {
    await tenantProfileRef.update({ tenantAccessDisabled: false });
  }

  const alreadyProofBillId = `${tenantUid}-proof-existing-${suffix}`;
  await db.doc(`bills/${alreadyProofBillId}`).set({
    tenantId: tenantUid, amount: 1000, lateFee: 0, status: 'pending', hasProof: true,
  });
  const duplicateProof = await directFirestoreProofWithServerTimestamp(
    `bills/${alreadyProofBillId}`, tenantToken, proofFields,
  );
  assert.equal(duplicateProof.status, 403, 'Rules reject replacing a pending proof');

  const protectedUpdates = [
    { status: 'paid' },
    { amount: 1 },
    { rentPaid: 1000 },
    { lateFee: 500 },
    { receiptNo: 999 },
  ];
  for (const protectedFields of protectedUpdates) {
    const result = await directFirestore(
      `bills/${billId}`, 'PATCH', tenantToken, protectedFields,
    );
    assert.equal(result.status, 403,
      `Rules reject protected bill fields: ${Object.keys(protectedFields).join(', ')}`);
  }

  const proof = await directFirestoreProofWithServerTimestamp(`bills/${billId}`, tenantToken, {
    hasProof: true,
    proofUrl: 'https://res.cloudinary.com/dormease-test/image/upload/synthetic.png',
    proofAmount: 300,
    paymentMethod: 'GCash',
    proofSubmittedAt: null,
    rejectionReason: null,
  });
  assert.equal(proof.status, 200, 'owner can submit a positive partial amount within the bill balance');
  const verified = await callFunction('verifyBillPayment', { billId }, adminToken);
  assert.equal(verified.response.ok, true, JSON.stringify(verified.body));
  const saved = (await billRef.get()).data();
  assert.equal(saved.status, 'partially_paid');
  assert.equal(saved.amount, 1000);
  assert.equal(saved.rentPaid, 300);
  assert.equal(saved.lateFeePaid, 0);
  assert.equal(saved.proofAmount, undefined);
  assert.equal((await billRef.collection('payments').get()).size, 1);
});

test('tenant payment proof callable accepts an overdue balance and is owner-scoped/idempotent', async () => {
  const billId = `${tenantUid}-overdue-proof-${suffix}`;
  const billRef = db.doc(`bills/${billId}`);
  await billRef.set({
    tenantId: tenantUid,
    tenantName: 'Synthetic Tenant',
    roomNumber: 'QA-1',
    month: '2026-10',
    amount: 1500,
    rentPaid: 0,
    lateFee: 150,
    lateFeePaid: 0,
    overdueDays: 28,
    dueDate: Timestamp.fromDate(new Date('2026-10-31T00:00:00+08:00')),
    status: 'pending',
    hasProof: false,
  });
  const proofUrl = 'https://res.cloudinary.com/dormease-test/image/upload/overdue-proof.png';

  const overBalance = await callFunction(
    'submitTenantPaymentProof', { billId, amount: 1651 }, tenantToken,
  );
  expectCallableError(overBalance, 'FAILED_PRECONDITION');

  const preflight = await callFunction(
    'submitTenantPaymentProof', { billId, amount: 1650 }, tenantToken,
  );
  assert.equal(preflight.response.ok, true, JSON.stringify(preflight.body));
  assert.equal(preflight.body.result.eligible, true);
  assert.equal(preflight.body.result.balance, 1650);

  const submitted = await callFunction(
    'submitTenantPaymentProof', { billId, amount: 1650, proofUrl }, tenantToken,
  );
  assert.equal(submitted.response.ok, true, JSON.stringify(submitted.body));
  assert.equal(submitted.body.result.submitted, true);
  const saved = (await billRef.get()).data();
  assert.equal(saved.hasProof, true);
  assert.equal(saved.proofAmount, 1650);
  assert.equal(saved.status, 'pending', 'proof does not mark a bill paid');
  assert.equal(saved.rentPaid, 0);

  const retry = await callFunction(
    'submitTenantPaymentProof', { billId, amount: 1650, proofUrl }, tenantToken,
  );
  assert.equal(retry.response.ok, true, JSON.stringify(retry.body));
  assert.equal(retry.body.result.alreadySubmitted, true);

  const wrongOwner = await callFunction(
    'submitTenantPaymentProof', { billId, amount: 1650, proofUrl }, otherTenantToken,
  );
  expectCallableError(wrongOwner, 'NOT_FOUND');

});

test('billing generation is deterministic and skips a previously created tenant-month bill', async () => {
  await db.doc(`tenants/${tenantUid}`).update({
    roomId: roomA, roomNumber: `R-${suffix}-1`, status: 'active',
    moveInDate: Timestamp.fromDate(new Date('2097-12-15T00:00:00+08:00')),
  });
  await db.doc(`roomBedAssignments/${roomA}_a`).set({
    tenantId: tenantUid, roomId: roomA, bedNumber: 'A',
  });
  const args = { tenantId: tenantUid, year: 2098, month: 1, dueDate: '2098-01-07' };
  const noMoveInRoom = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-no-move-in`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(noMoveInRoom.response.ok, true, JSON.stringify(noMoveInRoom.body));
  const noOfficialMoveIn = await auth.verifyIdToken(otherTenantToken);
  await db.doc(`tenants/${noOfficialMoveIn.uid}`).update({
    roomId: noMoveInRoom.body.result.roomId,
    roomNumber: `R-${suffix}-no-move-in`,
    bedNumber: 'A',
  });
  const missingMoveIn = await callFunction('generateBilling', {
    tenantId: noOfficialMoveIn.uid, year: 2098, month: 1, dueDate: '2098-01-07',
  }, adminToken);
  assert.equal(missingMoveIn.response.ok, true, JSON.stringify(missingMoveIn.body));
  assert.equal(missingMoveIn.body.result.created, 0);
  assert.equal(missingMoveIn.body.result.skipped, 1);
  assert.equal((await db.doc(`bills/${noOfficialMoveIn.uid}_2098-01`).get()).exists, false);

  const first = await callFunction('generateBilling', args, adminToken);
  assert.equal(first.response.ok, true, JSON.stringify(first.body));
  const second = await callFunction('generateBilling', args, adminToken);
  assert.equal(second.response.ok, true, JSON.stringify(second.body));
  assert.equal(first.body.result.created, 1);
  assert.equal(second.body.result.created, 0);
  const bill = await db.doc(`bills/${tenantUid}_2098-01`).get();
  assert.equal(bill.exists, true);
  assert.equal(bill.data().lateFee, 0);
});

test('selected-month billing preview, cancellation, and future periods are safe and idempotent', async () => {
  const createdTenant = await signUp(`cycle-${suffix}@example.test`);
  const uid = createdTenant.localId;
  const cycleRoomResult = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-cycle`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(cycleRoomResult.response.ok, true, JSON.stringify(cycleRoomResult.body));
  const cycleRoom = cycleRoomResult.body.result.roomId;
  await db.doc(`users/${uid}`).set({ role: 'tenant', username: createdTenant.email });
  await db.doc(`tenants/${uid}`).set({
    fullName: 'Cycle Synthetic Tenant', username: createdTenant.email,
    status: 'active', roomId: cycleRoom, roomNumber: `R-${suffix}-cycle`,
    bedNumber: 'A',
    moveInDate: Timestamp.fromDate(new Date('2026-01-05T00:00:00+08:00')),
  });
  await db.doc(`roomBedAssignments/${cycleRoom}_a`).set({
    tenantId: uid, roomId: cycleRoom, bedNumber: 'A',
  });

  const targetMonth = manilaMonth();
  const denied = await callFunction('previewTenantBillingCycles', { targetMonth }, tenantToken);
  expectCallableError(denied, 'PERMISSION_DENIED');
  const preview = await callFunction('previewTenantBillingCycles', {
    tenantId: uid, targetMonth,
  }, adminToken);
  assert.equal(preview.response.ok, true, JSON.stringify(preview.body));
  assert.equal(preview.body.result.eligible.length, 1);
  assert.equal(preview.body.result.eligible[0].amount, 1500);
  assert.equal(preview.body.result.eligible[0].periodStart, `${targetMonth}-05`);
  const request = {
    tenantId: uid,
    targetMonth,
    previewFingerprint: preview.body.result.fingerprint,
  };
  const [first, concurrent] = await Promise.all([
    callFunction('generateTenantBillingCycles', request, adminToken),
    callFunction('generateTenantBillingCycles', request, adminToken),
  ]);
  assert.equal(first.response.ok, true, JSON.stringify(first.body));
  assert.equal(concurrent.response.ok, true, JSON.stringify(concurrent.body));
  const cycleStart = `${targetMonth}-05`;
  const billRef = db.doc(`bills/${uid}_cycle_${cycleStart}`);
  const bill = await billRef.get();
  assert.equal(bill.exists, true);
  assert.equal(bill.data().billingCycleId, `cycle_${cycleStart}`);
  assert.equal(bill.data().billingAnchorDay, 5);
  assert.equal(bill.data().periodStart, cycleStart);
  assert.equal(bill.data().status, 'pending');
  assert.equal(bill.data().amount, 1500);

  const cancellation = await callFunction('cancelBill', {
    billId: billRef.id, reason: 'Synthetic period cancellation test',
  }, adminToken);
  assert.equal(cancellation.response.ok, true, JSON.stringify(cancellation.body));
  const sameMonthPreview = await callFunction(
    'previewTenantBillingCycles', { tenantId: uid, targetMonth }, adminToken,
  );
  assert.equal(sameMonthPreview.body.result.eligible.length, 0);
  assert.equal(sameMonthPreview.body.result.cancelled.length, 1);
  const sameMonthRetry = await callFunction('generateTenantBillingCycles', {
    targetMonth, tenantId: uid,
    previewFingerprint: sameMonthPreview.body.result.fingerprint,
  }, adminToken);
  assert.equal(sameMonthRetry.response.ok, true, JSON.stringify(sameMonthRetry.body));
  assert.equal(sameMonthRetry.body.result.created, 0);
  assert.equal((await billRef.get()).data().status, 'cancelled');

  const followingMonth = nextMonth(targetMonth);
  const nextPreview = await callFunction(
    'previewTenantBillingCycles',
    { tenantId: uid, targetMonth: followingMonth }, adminToken,
  );
  assert.equal(nextPreview.response.ok, true, JSON.stringify(nextPreview.body));
  assert.equal(nextPreview.body.result.eligible.length, 1);
  const nextGeneration = await callFunction('generateTenantBillingCycles', {
    tenantId: uid,
    targetMonth: followingMonth,
    previewFingerprint: nextPreview.body.result.fingerprint,
  }, adminToken);
  assert.equal(nextGeneration.response.ok, true, JSON.stringify(nextGeneration.body));
  assert.equal(nextGeneration.body.result.created, 1);
  const followingCycle = db.doc(`bills/${uid}_cycle_${followingMonth}-05`);
  assert.equal((await followingCycle.get()).exists, true,
    'cancelling one period must not stop the following period');
  assert.equal((await followingCycle.get()).data().lateFee, 0,
    'a future billing period starts without a premature late fee');
});

test('room callable validates create, duplicate, update, capacity, deletion and maintenance rules', async () => {
  let result = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-1`, capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  expectCallableError(result, 'ALREADY_EXISTS');

  result = await callFunction('manageRoom', {
    action: 'create', roomNumber: `invalid-${suffix}`, capacity: 0, monthlyRate: 1, status: 'available',
  }, adminToken);
  expectCallableError(result, 'INVALID_ARGUMENT');
  result = await callFunction('manageRoom', {
    action: 'create', roomNumber: `odd-${suffix}`, capacity: 7, monthlyRate: 1500, status: 'available',
  }, adminToken);
  expectCallableError(result, 'INVALID_ARGUMENT');
  const legacyOddRoomId = `legacy-odd-${suffix}`;
  await db.doc(`rooms/${legacyOddRoomId}`).set({
    roomNumber: `Legacy Odd ${suffix}`, capacity: 3, monthlyRate: 1500,
    status: 'available', assignmentVersion: 0,
  });
  result = await callFunction('initializeRoomBedspaces', { roomId: legacyOddRoomId }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.equal((await db.collection('bedspaces').where('roomId', '==', legacyOddRoomId).get()).size, 0);
  result = await callFunction('manageRoom', {
    action: 'update', roomId: legacyOddRoomId,
    roomNumber: `Legacy Odd ${suffix}`, capacity: 3, monthlyRate: 1600, status: 'available',
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`rooms/${legacyOddRoomId}`).get()).data().monthlyRate, 1500);
  assert.equal((await db.collection('bedspaces').where('roomId', '==', legacyOddRoomId).get()).size, 0);

  result = await callFunction('manageTenant', {
    action: 'create', fullName: 'Pending Test', loginId: `pending-${suffix}@example.test`,
    contactNumber: '', roomId: roomA, bedNumber: 'B',
    status: 'pending', moveInDate: null,
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  tenantA = result.body.result.tenantId;
  createdAuthUids.add(tenantA);
  const tenantEmail = `pending-${suffix}@example.test`;
  const createdAuth = await auth.getUser(tenantA);
  assert.equal(createdAuth.email, tenantEmail);
  assert.equal(createdAuth.displayName, 'Pending Test');
  assert.equal(createdAuth.providerData.some((provider) => provider.providerId === 'password'), false);
  const initialUserProfile = (await db.doc(`users/${tenantA}`).get()).data();
  const initialTenantProfile = (await db.doc(`tenants/${tenantA}`).get()).data();
  assert.equal(initialUserProfile.mustChangePassword, false);
  assert.equal(initialUserProfile.onboardingStatus, 'pending');
  assert.equal(initialTenantProfile.onboardingStatus, 'pending');

  await auth.updateUser(tenantA, { displayName: null });
  let onboarding = await callFunction('requestTenantOnboardingEmail', { tenantId: tenantA }, adminToken);
  assert.equal(onboarding.response.ok, true, JSON.stringify(onboarding.body));
  assert.equal((await auth.getUser(tenantA)).displayName, 'Pending Test');
  const firstRequestId = onboarding.body.result.requestId;
  assert.ok(firstRequestId);
  assert.equal((await db.doc(`tenants/${tenantA}`).get()).data().status, 'pending');
  let recorded = await callFunction('recordTenantOnboardingEmail', {
    tenantId: tenantA, requestId: firstRequestId, outcome: 'failed', errorMessage: 'Synthetic emulator failure',
  }, adminToken);
  assert.equal(recorded.response.ok, true, JSON.stringify(recorded.body));
  assert.equal((await db.doc(`users/${tenantA}`).get()).data().onboardingStatus, 'email_failed');

  onboarding = await callFunction('requestTenantOnboardingEmail', { tenantId: tenantA }, adminToken);
  assert.equal(onboarding.response.ok, true, JSON.stringify(onboarding.body));
  assert.notEqual(onboarding.body.result.requestId, firstRequestId);
  const oob = await setPasswordFromEmulatorEmail(tenantEmail);
  recorded = await callFunction('recordTenantOnboardingEmail', {
    tenantId: tenantA, requestId: onboarding.body.result.requestId, outcome: 'sent',
  }, adminToken);
  assert.equal(recorded.response.ok, true, JSON.stringify(recorded.body));
  assert.equal((await db.doc(`users/${tenantA}`).get()).data().onboardingStatus, 'email_sent');

  onboarding = await callFunction('requestTenantOnboardingEmail', { tenantId: tenantA }, adminToken);
  assert.equal(onboarding.response.ok, true, JSON.stringify(onboarding.body));
  assert.equal(onboarding.body.result.status, 'complete');
  assert.equal((await db.doc(`users/${tenantA}`).get()).data().onboardingStatus, 'complete');
  tenantAToken = oob.idToken;

  const originalRoomNumber = `R-${suffix}-1`;
  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomA, roomNumber: `${originalRoomNumber}-renamed`,
    capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await db.doc(`tenants/${tenantA}`).get()).data().roomNumber,
    `${originalRoomNumber}-renamed`);
  assert.equal((await db.doc(`tenants/${tenantUid}`).get()).data().roomNumber,
    `${originalRoomNumber}-renamed`);
  assert.equal((await db.doc(`roomBedAssignments/${roomA}_a`).get()).data().tenantId, tenantUid);
  assert.equal((await db.doc(`roomBedAssignments/${roomA}_b`).get()).data().tenantId, tenantA);
  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomA, roomNumber: originalRoomNumber,
    capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  const historicalBillRef = db.doc(`bills/${tenantUid}_2098-01`);
  const historicalBill = (await historicalBillRef.get()).data();
  assert.ok(historicalBill, 'historical billing fixture should exist before room-rate editing');

  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomA, roomNumber: `R-${suffix}-1`,
    capacity: 1, monthlyRate: 1500, status: 'available',
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');

  result = await callFunction('manageRoom', {
    action: 'delete', roomId: roomA,
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');

  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomA, roomNumber: `R-${suffix}-1`,
    capacity: 2, monthlyRate: 1600, status: 'maintenance',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.deepEqual((await historicalBillRef.get()).data(), historicalBill,
    'room rate editing must not rewrite existing bills');

  result = await callFunction('manageTenant', {
    action: 'create', fullName: 'Maintenance Test', loginId: `maintenance-${suffix}@example.test`,
    contactNumber: '', roomId: roomA, bedNumber: 'A',
    status: 'active', moveInDate: '2026-11-23T00:00:00+08:00',
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');

  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomA, roomNumber: `R-${suffix}-1`,
    capacity: 2, monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));

  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomC, roomNumber: `R-${suffix}-3-updated`,
    capacity: 3, monthlyRate: 1750, status: 'available',
  }, adminToken);
  expectCallableError(result, 'INVALID_ARGUMENT');
  assert.equal((await db.doc(`rooms/${roomC}`).get()).data().capacity, 2);
  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomC, roomNumber: `R-${suffix}-3-updated`,
    capacity: 2, monthlyRate: 1750, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));

  result = await callFunction('initializeRoomBedspaces', { roomId: roomC }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await db.collection('bedspaces').where('roomId', '==', roomC).get()).size, 2);
  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomC, roomNumber: `R-${suffix}-3-updated`,
    capacity: 4, monthlyRate: 1750, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  const capacityIncreaseInventory = await db.collection('bedspaces').where('roomId', '==', roomC).get();
  assert.equal(capacityIncreaseInventory.size, 4);
  assert.deepEqual(capacityIncreaseInventory.docs
    .filter((doc) => doc.data().bunkNumber === 2)
    .map((doc) => doc.data().position).sort(), ['lower', 'upper']);
  const versionAfterIncrease = (await db.doc(`rooms/${roomC}`).get()).data().assignmentVersion;
  result = await callFunction('manageRoom', {
    action: 'update', roomId: roomC, roomNumber: `R-${suffix}-3-updated`,
    capacity: 4, monthlyRate: 1750, status: 'available',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await db.doc(`rooms/${roomC}`).get()).data().assignmentVersion, versionAfterIncrease,
    'no-op room saves must not increment assignmentVersion');

  await db.doc(`roomBedAssignments/${roomC}_a`).set({
    tenantId: 'orphan-test-owner', roomId: roomC, bedNumber: 'A',
  });
  result = await callFunction('manageRoom', { action: 'delete', roomId: roomC }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  result = await callFunction('manageTenant', {
    action: 'create', fullName: 'Orphan Bed Test', loginId: `orphan-${suffix}@example.test`,
    contactNumber: '', roomId: roomC, bedNumber: 'A',
    status: 'active', moveInDate: '2026-11-23T00:00:00+08:00',
  }, adminToken);
  expectCallableError(result, 'ALREADY_EXISTS');
  await db.doc(`roomBedAssignments/${roomC}_a`).delete();
  result = await callFunction('manageRoom', { action: 'delete', roomId: roomC }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
});

test('Guest Application conversion provisions once and shares retryable email onboarding', async () => {
  const guestEmail = `guest-onboard-${suffix}@example.test`;
  const room = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-guest`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(room.response.ok, true, JSON.stringify(room.body));
  const guestRoomId = room.body.result.roomId;
  const applicationPayload = {
    submissionId: `guest-submission-${suffix}`,
    firstName: 'Guest', middleName: 'Sample', lastName: 'Onboarding',
    gender: 'prefer_not_to_say', dateOfBirth: '2000-04-12',
    email: guestEmail, contactNumber: '09171234567',
    province: 'Pangasinan', city: 'Umingan', barangay: 'Luna Weste',
    street: 'Zone 3', emergencyName: 'Guardian Sample',
    emergencyRelationship: 'Guardian', emergencyNumber: '09181234567',
    preferredRoomId: guestRoomId, preferredPosition: 'upper',
    acceptedRules: true, acceptedRulesVersion: 'dormease_rules_current_v1',
  };

  const submitted = await callFunction('submitGuestApplication', applicationPayload);
  assert.equal(submitted.response.ok, true, JSON.stringify(submitted.body));
  const repeatedSubmission = await callFunction('submitGuestApplication', applicationPayload);
  assert.equal(repeatedSubmission.response.ok, true, JSON.stringify(repeatedSubmission.body));
  assert.equal(repeatedSubmission.body.result.alreadySubmitted, true);

  const conflictingSubmission = await callFunction('submitGuestApplication', {
    ...applicationPayload, firstName: 'Different',
  });
  expectCallableError(conflictingSubmission, 'ALREADY_EXISTS');

  const invalidGuest = await callFunction('submitGuestApplication', {
    ...applicationPayload,
    submissionId: `guest-invalid-phone-${suffix}`,
    email: `invalid-${suffix}@example.test`,
    contactNumber: '0912345678',
  });
  expectCallableError(invalidGuest, 'INVALID_ARGUMENT');
  const incompleteEmergency = await callFunction('submitGuestApplication', {
    ...applicationPayload,
    submissionId: `guest-incomplete-emergency-${suffix}`,
    email: `incomplete-${suffix}@example.test`,
    emergencyRelationship: '',
  });
  expectCallableError(incompleteEmergency, 'INVALID_ARGUMENT');
  const unacceptedRules = await callFunction('submitGuestApplication', {
    ...applicationPayload,
    submissionId: `guest-unaccepted-rules-${suffix}`,
    email: `unaccepted-${suffix}@example.test`,
    acceptedRules: false,
  });
  expectCallableError(unacceptedRules, 'FAILED_PRECONDITION');
  const futureBirthDate = await callFunction('submitGuestApplication', {
    ...applicationPayload,
    submissionId: `guest-future-dob-${suffix}`,
    email: `future-dob-${suffix}@example.test`,
    dateOfBirth: '2999-01-01',
  });
  expectCallableError(futureBirthDate, 'INVALID_ARGUMENT');
  const applicationQuery = await db.collection('guestApplications')
    .where('email', '==', guestEmail).get();
  assert.equal(applicationQuery.size, 1);
  const applicationId = applicationQuery.docs[0].id;
  const pendingApplication = (await db.doc(`guestApplications/${applicationId}`).get()).data();
  assert.equal(pendingApplication.status, 'pending');
  assert.equal(pendingApplication.conversionState, 'not_started');
  assert.equal(pendingApplication.fullName, 'Guest Sample Onboarding');
  assert.equal(pendingApplication.address, 'Zone 3, Luna Weste, Umingan, Pangasinan');
  assert.equal(pendingApplication.preferredRoomId, guestRoomId);
  assert.equal(pendingApplication.preferredPosition, 'upper');
  assert.equal(pendingApplication.acceptedRules, true);
  assert.equal(pendingApplication.acceptedRulesVersion, 'dormease_rules_current_v1');
  assert.ok(pendingApplication.acceptedRulesAt instanceof Timestamp);
  assert.equal((await db.collection('tenants').where('applicationId', '==', applicationId).get()).size, 0);
  assert.equal((await db.collection('roomBedAssignments').where('roomId', '==', guestRoomId).get()).size, 0);
  await assert.rejects(
    auth.getUserByEmail(guestEmail),
    (error) => error.code === 'auth/user-not-found',
  );

  const conversionArgs = {
    applicationId, roomId: guestRoomId, bedNumber: 'A', email: guestEmail,
    moveInDate: '2027-01-01T12:00:00.000Z',
  };
  expectCallableError(await callFunction('convertGuestApplication', {
    ...conversionArgs, moveInDate: '2041-01-02T00:00:00.000Z',
  }, adminToken), 'INVALID_ARGUMENT');
  expectCallableError(await callFunction('convertGuestApplication', {
    ...conversionArgs, moveInDate: '2019-12-31T00:00:00.000Z',
  }, adminToken), 'INVALID_ARGUMENT');

  const beforeApprovalConversion = await callFunction('convertGuestApplication', conversionArgs, adminToken);
  expectCallableError(beforeApprovalConversion, 'FAILED_PRECONDITION');
  const bedspaceId = `${guestRoomId}__bunk_1_upper`;
  const intendedMoveInDate = manilaCalendarDate(Date.now());
  const applicantChosenMoveInDate = addCalendarDays(intendedMoveInDate, 2);
  const invalidWindowDate = addCalendarDays(intendedMoveInDate, 8);
  expectCallableError(await callFunction('approveGuestApplication', {
    applicationId, roomId: guestRoomId, bedspaceId,
    intendedMoveInDate: invalidWindowDate,
  }, adminToken), 'INVALID_ARGUMENT');
  assert.equal((await db.doc(`bedspaces/${bedspaceId}`).get()).data().status, 'available');
  const approval = await callFunction('approveGuestApplication', {
    applicationId, roomId: guestRoomId, bedspaceId, intendedMoveInDate,
  }, adminToken);
  assert.equal(approval.response.ok, true, JSON.stringify(approval.body));
  assert.equal(approval.body.result.confirmationEmailStatus, 'not_configured');
  assert.equal(approval.body.result.confirmationToken, undefined);
  assert.equal(approval.body.result.confirmationDeadlineMillis -
    (await db.doc(`guestApplications/${applicationId}`).get()).data().approvedAt.toMillis(), 7 * 24 * 60 * 60 * 1000);
  const hashBeforeCopy = (await db.doc(`guestApplications/${applicationId}`).get())
    .data().confirmationTokenHash;
  const fallbackLink = await callFunction('createGuestApplicationConfirmationLink', {
    applicationId,
  }, adminToken);
  assert.equal(fallbackLink.response.ok, true, JSON.stringify(fallbackLink.body));
  assert.equal(fallbackLink.body.result.confirmationDeadlineMillis,
    approval.body.result.confirmationDeadlineMillis);
  const confirmationToken = fallbackLink.body.result.confirmationToken;
  const approvedApplicationRef = db.doc(`guestApplications/${applicationId}`);
  let approvedApplication = (await approvedApplicationRef.get()).data();
  assert.equal(typeof approvedApplication.confirmationTokenHash, 'string');
  assert.equal(typeof confirmationToken, 'string');
  if (fallbackLink.body.result.reusedExistingLink) {
    assert.equal(approvedApplication.confirmationTokenHash, hashBeforeCopy);
  } else {
    assert.notEqual(approvedApplication.confirmationTokenHash, hashBeforeCopy);
  }
  assert.equal(fallbackLink.body.result.replacedExistingToken,
    !fallbackLink.body.result.reusedExistingLink);
  assert.equal(approvedApplication.confirmationEmailStatus, 'not_configured');
  const statusBeforeCopy = approvedApplication.confirmationEmailStatus;
  const tokenHashBeforeSentCopy = approvedApplication.confirmationTokenHash;

  // A previously sent link must never be invalidated just to copy a fallback.
  const fakeSentAt = Timestamp.fromMillis(Date.now());
  await approvedApplicationRef.update({
    confirmationEmailStatus: 'sent',
    confirmationEmailSentAt: fakeSentAt,
  });
  const copyAfterSent = await callFunction('createGuestApplicationConfirmationLink', {
    applicationId,
  }, adminToken);
  approvedApplication = (await approvedApplicationRef.get()).data();
  assert.equal(approvedApplication.confirmationEmailStatus, 'sent');
  assert.equal(approvedApplication.confirmationEmailSentAt.toMillis(), fakeSentAt.toMillis());
  if (copyAfterSent.response.ok) {
    assert.equal(copyAfterSent.body.result.reusedExistingLink, true);
    assert.equal(copyAfterSent.body.result.confirmationToken, confirmationToken);
    const previousEmailLink = await callFunction('getGuestApplicationConfirmation', {
      applicationId, token: confirmationToken,
    });
    assert.equal(previousEmailLink.response.ok, true, JSON.stringify(previousEmailLink.body));
  } else {
    expectCallableError(copyAfterSent, 'FAILED_PRECONDITION');
    assert.equal(approvedApplication.confirmationTokenHash,
      tokenHashBeforeSentCopy);
  }
  // Restore the emulator's non-delivery state before checking retry behavior.
  await approvedApplicationRef.update({
    confirmationEmailStatus: statusBeforeCopy,
    confirmationEmailSentAt: FieldValue.delete(),
  });
  approvedApplication = (await approvedApplicationRef.get()).data();
  const unauthorizedEmailRetry = await callFunction(
    'retryGuestApplicationConfirmationEmail', { applicationId }, tenantToken);
  expectCallableError(unauthorizedEmailRetry, 'PERMISSION_DENIED');
  const emailRetry = await callFunction(
    'retryGuestApplicationConfirmationEmail', { applicationId }, adminToken);
  assert.equal(emailRetry.response.ok, true, JSON.stringify(emailRetry.body));
  assert.equal(emailRetry.body.result.status, 'not_configured');
  const afterEmailRetry = (await approvedApplicationRef.get()).data();
  assert.equal(afterEmailRetry.confirmationDeadlineAt.toMillis(),
    approvedApplication.confirmationDeadlineAt.toMillis());
  assert.equal(afterEmailRetry.confirmationTokenHash,
    approvedApplication.confirmationTokenHash);
  const legacyDeadline = approvedApplication.approvedAt.toMillis() + 24 * 60 * 60 * 1000;
  await Promise.all([
    approvedApplicationRef.update({ confirmationDeadlineAt: Timestamp.fromMillis(legacyDeadline) }),
    db.doc(`bedspaces/${bedspaceId}`).update({ claimExpiresAt: Timestamp.fromMillis(legacyDeadline) }),
  ]);
  expectCallableError(await callFunction('getGuestApplicationConfirmation', {
    applicationId, token: originalConfirmationToken,
  }), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('approveGuestApplication', {
    applicationId, roomId: guestRoomId, bedspaceId, intendedMoveInDate,
  }, adminToken), 'FAILED_PRECONDITION');
  const claim = (await db.doc(`bedspaces/${bedspaceId}`).get()).data();
  assert.equal(claim.status, 'pending_application');
  assert.equal(claim.applicationId, applicationId);
  assert.equal((await db.doc(`guestApplications/${applicationId}`).get()).data().intendedMoveInDate, intendedMoveInDate);
  const publicStatus = await callFunction('getGuestApplicationConfirmation', {
    applicationId, token: confirmationToken,
  });
  assert.equal(publicStatus.response.ok, true, JSON.stringify(publicStatus.body));
  assert.equal(publicStatus.body.result.confirmationDeadlineMillis,
    approvedApplication.approvedAt.toMillis() + 7 * 24 * 60 * 60 * 1000);
  assert.equal((await db.doc(`bedspaces/${bedspaceId}`).get()).data().claimExpiresAt.toMillis(),
    publicStatus.body.result.confirmationDeadlineMillis);
  assert.equal(publicStatus.body.result.roomNumber, `R-${suffix}-guest`);
  assert.equal(publicStatus.body.result.intendedMoveInDate, intendedMoveInDate);
  assert.equal(publicStatus.body.result.email, undefined);
  assert.equal(publicStatus.body.result.fullName, undefined);
  expectCallableError(await callFunction('confirmGuestApplication', {
    applicationId, token: 'invalid-token', intendedMoveInDate,
  }), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('confirmGuestApplication', {
    applicationId, token: confirmationToken, intendedMoveInDate: invalidWindowDate,
  }), 'INVALID_ARGUMENT');
  const confirmed = await callFunction('confirmGuestApplication', {
    applicationId, token: confirmationToken, intendedMoveInDate: applicantChosenMoveInDate,
  });
  assert.equal(confirmed.response.ok, true, JSON.stringify(confirmed.body));
  assert.equal((await db.doc(`bedspaces/${bedspaceId}`).get()).data().status, 'reserved');
  assert.equal((await db.doc(`guestApplications/${applicationId}`).get()).data().confirmedMoveInDate, applicantChosenMoveInDate);
  expectCallableError(await callFunction('createGuestApplicationConfirmationLink', {
    applicationId,
  }, adminToken), 'FAILED_PRECONDITION');
  const repeatedConfirmation = await callFunction('confirmGuestApplication', {
    applicationId, token: confirmationToken, intendedMoveInDate: applicantChosenMoveInDate,
  });
  assert.equal(repeatedConfirmation.response.ok, true, JSON.stringify(repeatedConfirmation.body));
  assert.equal(repeatedConfirmation.body.result.alreadyConfirmed, true);
  expectCallableError(await callFunction('confirmGuestApplication', {
    applicationId,
    token: confirmationToken,
    intendedMoveInDate,
  }), 'FAILED_PRECONDITION');
  assert.equal((await db.collection('tenants').where('applicationId', '==', applicationId).get()).size, 0);
  assert.equal((await db.doc(`roomBedAssignments/${guestRoomId}_a`).get()).exists, false);

  const expiringSubmission = await callFunction('submitGuestApplication', {
    ...applicationPayload,
    submissionId: `guest-expire-${suffix}`,
    preferredPosition: 'lower',
  });
  assert.equal(expiringSubmission.response.ok, true, JSON.stringify(expiringSubmission.body));
  const expiringApplicationId = guestApplicationDocumentId(`guest-expire-${suffix}`);
  const expiringBedspaceId = `${guestRoomId}__bunk_1_lower`;
  const expiringApproval = await callFunction('approveGuestApplication', {
    applicationId: expiringApplicationId, roomId: guestRoomId, bedspaceId: expiringBedspaceId,
    intendedMoveInDate: manilaCalendarDate(Date.now()),
  }, adminToken);
  assert.equal(expiringApproval.response.ok, true, JSON.stringify(expiringApproval.body));
  const expiringLink = await callFunction('createGuestApplicationConfirmationLink', {
    applicationId: expiringApplicationId,
  }, adminToken);
  assert.equal(expiringLink.response.ok, true, JSON.stringify(expiringLink.body));
  const expiringToken = expiringLink.body.result.confirmationToken;
  await db.doc(`guestApplications/${expiringApplicationId}`).update({
    confirmationDeadlineAt: Timestamp.fromMillis(Date.now() - 1),
  });
  expectCallableError(await callFunction('createGuestApplicationConfirmationLink', {
    applicationId: expiringApplicationId,
  }, adminToken), 'FAILED_PRECONDITION');
  expectCallableError(await callFunction('getGuestApplicationConfirmation', {
    applicationId: expiringApplicationId, token: 'invalid-token',
  }), 'PERMISSION_DENIED');
  assert.equal((await db.doc(`guestApplications/${expiringApplicationId}`).get()).data().status,
    'approved_awaiting_confirmation');
  assert.equal((await db.doc(`bedspaces/${expiringBedspaceId}`).get()).data().status,
    'pending_application');
  const expiryJobResult = await require('./index').expireGuestApplications.run();
  assert.ok(expiryJobResult.expired >= 1);
  assert.equal((await db.doc(`guestApplications/${expiringApplicationId}`).get()).data().status,
    'expired');
  const expiredStatus = await callFunction('getGuestApplicationConfirmation', {
    applicationId: expiringApplicationId, token: expiringToken,
  });
  assert.equal(expiredStatus.response.ok, true, JSON.stringify(expiredStatus.body));
  assert.equal(expiredStatus.body.result.status, 'expired');
  assert.equal((await db.doc(`guestApplications/${expiringApplicationId}`).get()).data().expiredAt instanceof Timestamp, true);
  assert.equal((await db.doc(`bedspaces/${expiringBedspaceId}`).get()).data().status, 'available');

  const reservedUid = `guest_${applicationId}`;
  await auth.createUser({
    uid: reservedUid,
    email: guestEmail,
    displayName: 'Guest Onboarding',
    disabled: true,
  });
  createdAuthUids.add(reservedUid);
  const disabledConversion = await callFunction(
    'convertGuestApplication', conversionArgs, adminToken,
  );
  expectCallableError(disabledConversion, 'FAILED_PRECONDITION');
  assert.equal((await auth.getUser(reservedUid)).disabled, true);
  assert.equal((await db.doc(`users/${reservedUid}`).get()).exists, false);
  assert.equal((await db.doc(`tenants/${reservedUid}`).get()).exists, false);
  assert.equal((await db.doc(`roomBedAssignments/${guestRoomId}_a`).get()).exists, false);
  assert.equal((await db.doc(`guestApplications/${applicationId}`).get()).data().conversionState, 'failed');

  await auth.updateUser(reservedUid, { disabled: false });
  const conversion = await callFunction('convertGuestApplication', conversionArgs, adminToken);
  assert.equal(conversion.response.ok, true, JSON.stringify(conversion.body));
  const uid = conversion.body.result.tenantId;
  createdAuthUids.add(uid);
  assert.equal(conversion.body.result.password, undefined);
  assert.equal((await auth.getUser(uid)).providerData.some((provider) => provider.providerId === 'password'), false);
  assert.equal((await db.doc(`users/${uid}`).get()).data().onboardingStatus, 'pending');
  assert.equal((await db.doc(`tenants/${uid}`).get()).data().onboardingStatus, 'pending');
  assert.equal((await db.doc(`tenants/${uid}`).get()).data().scheduledMoveInDate.toMillis(),
    Timestamp.fromDate(manilaDateStart(applicantChosenMoveInDate)).toMillis());
  assert.equal((await db.doc(`roomBedAssignments/${guestRoomId}_a`).get()).data().tenantId, uid);

  const repeated = await callFunction('convertGuestApplication', conversionArgs, adminToken);
  assert.equal(repeated.response.ok, true, JSON.stringify(repeated.body));
  assert.equal(repeated.body.result.alreadyConverted, true);
  assert.equal((await db.collection('tenants').where('applicationId', '==', applicationId).get()).size, 1);

  let request = await callFunction('requestTenantOnboardingEmail', { tenantId: uid }, adminToken);
  assert.equal(request.response.ok, true, JSON.stringify(request.body));
  const failedRequestId = request.body.result.requestId;
  let recorded = await callFunction('recordTenantOnboardingEmail', {
    tenantId: uid, requestId: request.body.result.requestId, outcome: 'failed',
    errorMessage: 'Synthetic guest onboarding email failure',
  }, adminToken);
  assert.equal(recorded.response.ok, true, JSON.stringify(recorded.body));
  assert.equal((await db.doc(`users/${uid}`).get()).data().onboardingStatus, 'email_failed');
  assert.equal((await db.doc(`guestApplications/${applicationId}`).get()).data().status, 'converted');
  assert.equal((await db.collection('tenants').where('applicationId', '==', applicationId).get()).size, 1);
  assert.equal((await db.doc(`roomBedAssignments/${guestRoomId}_a`).get()).data().tenantId, uid);

  request = await callFunction('requestTenantOnboardingEmail', { tenantId: uid }, adminToken);
  assert.equal(request.response.ok, true, JSON.stringify(request.body));
  assert.notEqual(request.body.result.requestId, failedRequestId);
  const reset = await setPasswordFromEmulatorEmail(guestEmail);
  recorded = await callFunction('recordTenantOnboardingEmail', {
    tenantId: uid, requestId: request.body.result.requestId, outcome: 'sent',
  }, adminToken);
  assert.equal(recorded.response.ok, true, JSON.stringify(recorded.body));
  assert.equal((await db.collection('tenants').where('applicationId', '==', applicationId).get()).size, 1);
  assert.equal((await db.collection('roomBedAssignments').where('tenantId', '==', uid).get()).size, 1);

  request = await callFunction('requestTenantOnboardingEmail', { tenantId: uid }, adminToken);
  assert.equal(request.response.ok, true, JSON.stringify(request.body));
  assert.equal(request.body.result.status, 'complete');

  const completed = await callFunction('completeTenantOnboarding', {}, reset.idToken);
  assert.equal(completed.response.ok, true, JSON.stringify(completed.body));
  const appAfter = (await db.doc(`guestApplications/${applicationId}`).get()).data();
  assert.equal(appAfter.onboardingStatus, 'complete');
  assert.equal((await db.doc(`roomBedAssignments/${guestRoomId}_a`).get()).exists, true);
});

test('Staff profile setup creates or safely links Auth accounts and is idempotent', async () => {
  const invalid = await callFunction('createStaffProfile', {
    fullName: 'Synthetic Invalid Staff', position: 'Caretaker',
    phone: '0912345678', hiredDate: new Date().toISOString(),
  }, adminToken);
  expectCallableError(invalid, 'INVALID_ARGUMENT');
  expectCallableError(await callFunction('createStaffProfile', {
    fullName: 'Synthetic Unauthorized', position: 'Caretaker',
    phone: '09171234567', hiredDate: new Date().toISOString(),
  }, tenantToken), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('createStaffProfile', {
    fullName: 'Synthetic Unauthenticated', position: 'Caretaker',
    phone: '09171234567', hiredDate: new Date().toISOString(),
  }), 'UNAUTHENTICATED');

  const created = await callFunction('createStaffProfile', {
    fullName: 'Synthetic Provision Staff', position: 'Caretaker',
    phone: '(0917) 123-4567', hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(created.response.ok, true, JSON.stringify(created.body));
  const staffIdCreated = created.body.result.staffId;
  createdStaffIds.add(staffIdCreated);
  assert.equal((await db.doc(`staff/${staffIdCreated}`).get()).data().phone, '+639171234567');
  const directCreate = await directFirestore('staff', 'POST', adminToken, {
    fullName: 'Synthetic Direct Write Attempt', status: 'active',
  });
  assert.equal(directCreate.status, 403);
  assert.equal((await directFirestore(`staff/${staffIdCreated}`, 'PATCH', adminToken, {
    status: 'inactive',
  }, true)).status, 403);

  const email = `staff-provision-${suffix}@example.test`;
  expectCallableError(await callFunction('provisionStaffAccount', {
    staffId: staffIdCreated, email,
  }, tenantToken), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('provisionStaffAccount', {
    staffId: staffIdCreated, email,
  }), 'UNAUTHENTICATED');
  const provision = await callFunction('provisionStaffAccount', {
    staffId: staffIdCreated, email: ` ${email.toUpperCase()} `,
  }, adminToken);
  assert.equal(provision.response.ok, true, JSON.stringify(provision.body));
  const uid = provision.body.result.uid;
  assert.equal(provision.body.result.accountCreated, true);
  createdAuthUids.add(uid);
  assert.equal(provision.body.result.email, email);
  assert.equal(Object.hasOwn(provision.body.result, 'password'), false);
  const account = await auth.getUser(uid);
  assert.equal(account.email, email);
  assert.equal(account.displayName, 'Synthetic Provision Staff');
  assert.equal(account.providerData.some((provider) => provider.providerId === 'password'), true);
  assert.deepEqual((await db.doc(`users/${uid}`).get()).data(), {
    username: email, fullName: 'Synthetic Provision Staff', role: 'staff',
    staffId: staffIdCreated, mustChangePassword: false, onboardingStatus: 'complete',
  });
  assert.equal((await db.doc(`staff/${staffIdCreated}`).get()).data().authUid, uid);
  const repeatedSetup = await callFunction('provisionStaffAccount', {
    staffId: staffIdCreated, email,
  }, adminToken);
  assert.equal(repeatedSetup.response.ok, true, JSON.stringify(repeatedSetup.body));
  assert.equal(repeatedSetup.body.result.uid, uid);
  assert.equal(repeatedSetup.body.result.alreadyLinked, true);
  assert.equal(repeatedSetup.body.result.accountCreated, false);
  const duplicateTenant = await callFunction('manageTenant', {
    action: 'create', fullName: 'Must Not Duplicate Staff', loginId: email,
    contactNumber: '', roomId: roomA, bedNumber: 'A', status: 'pending', moveInDate: null,
  }, adminToken);
  expectCallableError(duplicateTenant, 'ALREADY_EXISTS');
  assert.equal(duplicateTenant.body.error?.details, 'email-already-registered');
  assert.equal((await db.collection('tenants').where('username', '==', email).get()).size, 0);
  const matchingUserProfiles = await db.collection('users')
    .where('username', '==', email).get();
  assert.equal(matchingUserProfiles.size, 1);
  assert.equal(matchingUserProfiles.docs[0].id, uid);
  assert.equal(matchingUserProfiles.docs[0].data().role, 'staff');

  const duplicateProvisionProfile = await callFunction('createStaffProfile', {
    fullName: 'Must Not Reuse Existing Account', position: 'Caretaker',
    phone: '09174445555', hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(duplicateProvisionProfile.response.ok, true,
    JSON.stringify(duplicateProvisionProfile.body));
  const duplicateProvisionStaffId = duplicateProvisionProfile.body.result.staffId;
  createdStaffIds.add(duplicateProvisionStaffId);
  const duplicateProvision = await callFunction('provisionStaffAccount', {
    staffId: duplicateProvisionStaffId, email: `tenant-${suffix}@example.test`,
  }, adminToken);
  expectCallableError(duplicateProvision, 'ALREADY_EXISTS');
  assert.equal(duplicateProvision.body.error?.details, 'email-already-registered');
  assert.equal((await db.doc(`staff/${duplicateProvisionStaffId}`).get()).data().authUid,
    undefined);

  const repeatedProvision = await callFunction('provisionStaffAccount', {
    staffId: staffIdCreated, email,
  }, adminToken);
  assert.equal(repeatedProvision.response.ok, true, JSON.stringify(repeatedProvision.body));
  assert.equal(repeatedProvision.body.result.uid, uid);
  expectCallableError(await callFunction('provisionStaffAccount', {
    staffId: staffIdCreated, email: `different-${suffix}@example.test`,
  }, adminToken), 'ALREADY_EXISTS');

  const passwordSetup = await setPasswordFromEmulatorEmail(email, 'StaffSetup-12345');
  assert.equal((await auth.verifyIdToken(passwordSetup.idToken)).uid, uid);
  assert.equal((await db.doc(`users/${uid}`).get()).data().role, 'staff');
  const selfProfile = await callFunction('verifyStaffPortalAccess', {
    staffId: otherStaffId,
  }, passwordSetup.idToken);
  assert.equal(selfProfile.response.ok, true, JSON.stringify(selfProfile.body));
  assert.equal(selfProfile.body.result.authorized, true);
  assert.equal(selfProfile.body.result.staff.staffId, staffIdCreated);
  assert.equal(selfProfile.body.result.staff.fullName, 'Synthetic Provision Staff');
  assert.equal(selfProfile.body.result.staff.email, email);
  const jobId = `staff-provision-job-${suffix}`;
  createdMaintenanceIds.add(jobId);
  await db.doc(`maintenance/${jobId}`).set({
    tenantId: tenantUid, status: 'assigned', assignedTo: staffIdCreated,
    assignedName: 'Synthetic Provision Staff', description: 'Synthetic Staff login test',
    createdAt: Timestamp.now(),
  });
  const otherJobId = `staff-provision-other-job-${suffix}`;
  createdMaintenanceIds.add(otherJobId);
  await db.doc(`maintenance/${otherJobId}`).set({
    tenantId: tenantUid, status: 'assigned', assignedTo: otherStaffId,
    description: 'Must not appear in another Staff member list',
    createdAt: Timestamp.now(),
  });
  expectCallableError(await callFunction('getMyAssignedMaintenance', {}), 'UNAUTHENTICATED');
  expectCallableError(await callFunction('getMyAssignedMaintenance', {
    staffId: otherStaffId,
  }, passwordSetup.idToken), 'INVALID_ARGUMENT');
  const assigned = await callFunction('getMyAssignedMaintenance', {}, passwordSetup.idToken);
  assert.equal(assigned.response.ok, true, JSON.stringify(assigned.body));
  assert.equal(assigned.body.result.jobs.some((job) => job.id === jobId), true);
  assert.equal(assigned.body.result.jobs.some((job) => job.id === otherJobId), false);
  const started = await callFunction('startAssignedMaintenance', { jobId }, passwordSetup.idToken);
  assert.equal(started.response.ok, true, JSON.stringify(started.body));
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().status, 'in_progress');

  const existingAuth = await signUp(`staff-link-${suffix}@example.test`);
  const linkProfile = await callFunction('createStaffProfile', {
    fullName: 'Synthetic Link Staff', position: 'Maintenance Staff',
    phone: '09173334444', hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(linkProfile.response.ok, true, JSON.stringify(linkProfile.body));
  createdStaffIds.add(linkProfile.body.result.staffId);
  const linked = await callFunction('provisionStaffAccount', {
    staffId: linkProfile.body.result.staffId, email: existingAuth.email,
  }, adminToken);
  assert.equal(linked.response.ok, true, JSON.stringify(linked.body));
  assert.equal((await auth.getUser(existingAuth.localId)).displayName, 'Synthetic Link Staff');
  assert.equal((await db.doc(`users/${existingAuth.localId}`).get()).data().role, 'staff');
  assert.equal((await db.doc(`staff/${linkProfile.body.result.staffId}`).get()).data().authUid,
    existingAuth.localId);
  await auth.updateUser(existingAuth.localId, { displayName: 'Stale Auth Name' });
  const refreshLinkedName = await callFunction('linkStaffAccount', {
    staffId: linkProfile.body.result.staffId, email: existingAuth.email,
  }, adminToken);
  assert.equal(refreshLinkedName.response.ok, true, JSON.stringify(refreshLinkedName.body));
  assert.equal((await auth.getUser(existingAuth.localId)).displayName,
    'Synthetic Link Staff');
  // Mirrors the client order: the trusted profile name is synchronized before
  // the Auth emulator generates the password-reset action email.
  const linkedPasswordReset = await setPasswordFromEmulatorEmail(existingAuth.email);
  assert.equal((await auth.verifyIdToken(linkedPasswordReset.idToken)).uid,
    existingAuth.localId);
  const existingSetup = await callFunction('provisionStaffAccount', {
    staffId: linkProfile.body.result.staffId, email: existingAuth.email,
  }, adminToken);
  assert.equal(existingSetup.response.ok, true, JSON.stringify(existingSetup.body));
  assert.equal(existingSetup.body.result.uid, existingAuth.localId);
  assert.equal(existingSetup.body.result.accountCreated, false);
  const reusedAuthProfile = await callFunction('createStaffProfile', {
    fullName: 'Must Not Reuse Staff Auth', position: 'Caretaker',
    phone: '09173334445', hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(reusedAuthProfile.response.ok, true,
    JSON.stringify(reusedAuthProfile.body));
  const reusedAuthStaffId = reusedAuthProfile.body.result.staffId;
  createdStaffIds.add(reusedAuthStaffId);
  const reusedAuth = await callFunction('provisionStaffAccount', {
    staffId: reusedAuthStaffId, email: existingAuth.email,
  }, adminToken);
  expectCallableError(reusedAuth, 'ALREADY_EXISTS');

  const tenantEmail = (await auth.getUser(tenantUid)).email;
  const tenantRoleLinkProfile = await callFunction('createStaffProfile', {
    fullName: 'Must Not Link Tenant', position: 'Caretaker',
    phone: '09174446666', hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(tenantRoleLinkProfile.response.ok, true,
    JSON.stringify(tenantRoleLinkProfile.body));
  const tenantRoleLinkStaffId = tenantRoleLinkProfile.body.result.staffId;
  createdStaffIds.add(tenantRoleLinkStaffId);
  const tenantRoleLink = await callFunction('linkStaffAccount', {
    staffId: tenantRoleLinkStaffId, email: tenantEmail,
  }, adminToken);
  expectCallableError(tenantRoleLink, 'ALREADY_EXISTS');
  assert.equal(tenantRoleLink.body.error?.details, 'email-role-conflict');
  assert.equal((await db.doc(`users/${tenantUid}`).get()).data().role, 'tenant');
  assert.equal((await db.doc(`tenants/${tenantUid}`).get()).exists, true);
  assert.equal((await db.doc(`staff/${tenantRoleLinkStaffId}`).get()).data().authUid,
    undefined);
  const tenantSetup = await callFunction('provisionStaffAccount', {
    staffId: tenantRoleLinkStaffId, email: tenantEmail,
  }, adminToken);
  expectCallableError(tenantSetup, 'ALREADY_EXISTS');
  assert.equal(tenantSetup.body.error?.details, 'email-role-conflict');
  const adminEmail = (await auth.getUser((await auth.verifyIdToken(adminToken)).uid)).email;
  const adminSetup = await callFunction('provisionStaffAccount', {
    staffId: tenantRoleLinkStaffId, email: adminEmail,
  }, adminToken);
  expectCallableError(adminSetup, 'ALREADY_EXISTS');
  assert.equal(adminSetup.body.error?.details, 'email-role-conflict');

  const disabledAuth = await signUp(`staff-disabled-${suffix}@example.test`);
  await auth.updateUser(disabledAuth.localId, { disabled: true });
  const disabledStaff = await callFunction('createStaffProfile', {
    fullName: 'Synthetic Disabled Link Staff', position: 'Caretaker',
    phone: '09173335555', hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(disabledStaff.response.ok, true, JSON.stringify(disabledStaff.body));
  const disabledStaffId = disabledStaff.body.result.staffId;
  createdStaffIds.add(disabledStaffId);
  const disabledLink = await callFunction('linkStaffAccount', {
    staffId: disabledStaffId, email: disabledAuth.email,
  }, adminToken);
  expectCallableError(disabledLink, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`users/${disabledAuth.localId}`).get()).exists, false);
  assert.equal((await db.doc(`staff/${disabledStaffId}`).get()).data().authUid, undefined);
  const disabledSetup = await callFunction('provisionStaffAccount', {
    staffId: disabledStaffId, email: disabledAuth.email,
  }, adminToken);
  expectCallableError(disabledSetup, 'FAILED_PRECONDITION');
});

test('Staff profile updates preserve a missing legacy hire date when omitted', async () => {
  const legacyStaffId = `legacy-date-${suffix}`;
  createdStaffIds.add(legacyStaffId);
  const staffRef = db.doc(`staff/${legacyStaffId}`);
  await staffRef.set({
    fullName: 'Legacy Staff Without Hire Date',
    position: 'Caretaker',
    phone: '+639171234567',
    status: 'active',
  });

  const result = await callFunction('updateStaffProfile', {
    staffId: legacyStaffId,
    fullName: 'Legacy Staff Without Hire Date',
    position: 'Caretaker',
    phone: '+639171234567',
    status: 'inactive',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal(Object.hasOwn((await staffRef.get()).data(), 'hiredDate'), false);
});

test('tenant callable rejects duplicate claims and safely reassigns owned reservations', async () => {
  expectCallableError(await callFunction('manageTenant', {
    action: 'create', fullName: 'Invalid Phone Tenant',
    loginId: `invalid-phone-${suffix}@example.test`, contactNumber: '1234567890',
    roomId: roomA, bedNumber: 'A', status: 'pending', moveInDate: null,
  }, adminToken), 'INVALID_ARGUMENT');
  expectCallableError(await callFunction('manageTenant', {
    action: 'update', tenantId: tenantA, fullName: 'Invalid Edit Phone',
    contactNumber: '+6391712345', roomId: roomA, bedNumber: 'A',
    status: 'active', moveInDate: null,
  }, adminToken), 'INVALID_ARGUMENT');

  let result = await callFunction('manageTenant', {
    action: 'create', fullName: 'Missing Move-In Date',
    loginId: `missing-move-in-${suffix}@example.test`, contactNumber: '',
    roomId: roomA, bedNumber: 'A', status: 'active', moveInDate: null,
  }, adminToken);
  expectCallableError(result, 'INVALID_ARGUMENT');
  await assert.rejects(
    auth.getUserByEmail(`missing-move-in-${suffix}@example.test`),
    (error) => error.code === 'auth/user-not-found',
  );

  result = await callFunction('manageTenant', {
    action: 'create', fullName: 'Missing Room Test', loginId: `missing-room-${suffix}@example.test`,
    contactNumber: '', roomId: 'missing-room', bedNumber: 'A',
    status: 'active', moveInDate: '2026-11-23T00:00:00+08:00',
  }, adminToken);
  expectCallableError(result, 'NOT_FOUND');
  await assert.rejects(
    auth.getUserByEmail(`missing-room-${suffix}@example.test`),
    (error) => error.code === 'auth/user-not-found',
  );

  result = await callFunction('manageTenant', {
    action: 'create', fullName: 'Conflict Test', loginId: `conflict-${suffix}@example.test`,
    contactNumber: '', roomId: roomA, bedNumber: 'B',
    status: 'active', moveInDate: '2026-11-23T00:00:00+08:00',
  }, adminToken);
  expectCallableError(result, 'ALREADY_EXISTS');

  result = await callFunction('manageTenant', {
    action: 'update', tenantId: tenantA, fullName: 'Pending Test Updated',
    contactNumber: '', roomId: roomB, bedNumber: 'A', status: 'pending', moveInDate: null,
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await db.doc(`roomBedAssignments/${roomA}_b`).get()).exists, false);
  assert.equal((await db.doc(`roomBedAssignments/${roomB}_a`).get()).data().tenantId, tenantA);

  result = await callFunction('manageTenant', {
    action: 'update', tenantId: tenantA, fullName: 'Lifecycle Bypass Attempt',
    contactNumber: '', roomId: roomB, bedNumber: 'A', status: 'moved_out', moveInDate: null,
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`tenants/${tenantA}`).get()).data().status, 'pending');

  result = await callFunction('manageTenant', {
    action: 'update', tenantId: tenantA, fullName: 'Pending Test Updated',
    contactNumber: '', roomId: roomA, bedNumber: 'Z', status: 'active',
    moveInDate: '2026-11-23T00:00:00+08:00',
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`roomBedAssignments/${roomB}_a`).get()).data().tenantId, tenantA);
});

test('phase2inactiveassignmentintegrity', async () => {
  const roomResult = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-integrity`, capacity: 4,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(roomResult.response.ok, true, JSON.stringify(roomResult.body));
  const integrityRoomId = roomResult.body.result.roomId;

  const reservedRoomResult = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-reserved`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(reservedRoomResult.response.ok, true, JSON.stringify(reservedRoomResult.body));
  const reservedRoomId = reservedRoomResult.body.result.roomId;
  await db.doc(`bedspaces/${reservedRoomId}__bunk_1_upper`).set({
    roomId: reservedRoomId, roomNumber: `R-${suffix}-reserved`,
    bunkNumber: 1, position: 'upper', legacyBedNumber: 'A',
    status: 'reserved', applicationId: `synthetic-claim-${suffix}`,
  });
  const reservedBedAttempt = await callFunction('manageTenant', {
    action: 'create', fullName: 'Reserved Bed Conflict',
    loginId: `reserved-conflict-${suffix}@example.test`, contactNumber: '',
    roomId: reservedRoomId, bedNumber: 'A', status: 'pending', moveInDate: null,
  }, adminToken);
  expectCallableError(reservedBedAttempt, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`roomBedAssignments/${reservedRoomId}_a`).get()).exists, false);
  assert.equal((await db.doc(`bedspaces/${reservedRoomId}__bunk_1_upper`).get()).data().status,
    'reserved');

  const inactive = await signUp(`inactive-integrity-${suffix}@example.test`);
  await db.doc(`users/${inactive.localId}`).set({ role: 'tenant' });
  await db.doc(`tenants/${inactive.localId}`).set({
    fullName: 'Synthetic Inactive Tenant', username: inactive.email,
    status: 'inactive', roomId: integrityRoomId,
    roomNumber: `R-${suffix}-integrity`, bedNumber: 'A',
    emergencyRelationship: 'Guardian',
  });
  const inactiveReservation = db.doc(`roomBedAssignments/${integrityRoomId}_a`);
  await inactiveReservation.set({
    tenantId: inactive.localId, roomId: integrityRoomId, bedNumber: 'A',
  });

  const inactiveEdit = await callFunction('manageTenant', {
    action: 'update', tenantId: inactive.localId,
    fullName: 'Synthetic Inactive Tenant Edited', contactNumber: '',
    roomId: integrityRoomId, bedNumber: 'A', status: 'inactive',
    emergencyName: 'Synthetic Guardian', emergencyRelationship: 'Guardian',
    emergencyNumber: '09181234567',
  }, adminToken);
  assert.equal(inactiveEdit.response.ok, true, JSON.stringify(inactiveEdit.body));
  assert.equal((await inactiveReservation.get()).data().tenantId, inactive.localId);
  assert.equal((await db.doc(`tenants/${inactive.localId}`).get()).data().status, 'inactive');

  const duplicate = await signUp(`duplicate-integrity-${suffix}@example.test`);
  await db.doc(`users/${duplicate.localId}`).set({ role: 'tenant' });
  await db.doc(`tenants/${duplicate.localId}`).set({
    fullName: 'Synthetic Duplicate Tenant', username: duplicate.email,
    status: 'pending', roomId: integrityRoomId,
    roomNumber: `R-${suffix}-integrity`, bedNumber: 'B',
    emergencyRelationship: 'Guardian',
  });
  const canonicalReservation = db.doc(`roomBedAssignments/${integrityRoomId}_b`);
  await canonicalReservation.set({
    tenantId: duplicate.localId, roomId: integrityRoomId, bedNumber: 'B',
  });
  const duplicateReservation = db.doc(`roomBedAssignments/duplicate-${suffix}`);
  await duplicateReservation.set({
    tenantId: duplicate.localId, roomId: integrityRoomId, bedNumber: 'C',
  });

  const duplicateMove = await callFunction('manageTenant', {
    action: 'update', tenantId: duplicate.localId,
    fullName: 'Synthetic Duplicate Tenant', contactNumber: '',
    roomId: integrityRoomId, bedNumber: 'D', status: 'pending',
    emergencyName: 'Synthetic Guardian', emergencyRelationship: 'Guardian',
    emergencyNumber: '09181234567',
  }, adminToken);
  expectCallableError(duplicateMove, 'FAILED_PRECONDITION');
  assert.equal((await canonicalReservation.get()).data().tenantId, duplicate.localId);
  assert.equal((await duplicateReservation.get()).exists, true);
  assert.equal((await db.doc(`tenants/${duplicate.localId}`).get()).data().bedNumber, 'B');

  const legacy = await signUp(`legacy-integrity-${suffix}@example.test`);
  await db.doc(`users/${legacy.localId}`).set({ role: 'tenant' });
  await db.doc(`tenants/${legacy.localId}`).set({
    fullName: 'Synthetic Legacy Tenant', username: legacy.email,
    status: 'pending', roomId: integrityRoomId,
    roomNumber: `R-${suffix}-integrity`, bedNumber: 'C',
    emergencyRelationship: 'Guardian',
  });
  const legacyMove = await callFunction('manageTenant', {
    action: 'update', tenantId: legacy.localId,
    fullName: 'Synthetic Legacy Tenant', contactNumber: '',
    roomId: integrityRoomId, bedNumber: 'D', status: 'pending',
    emergencyName: 'Synthetic Guardian', emergencyRelationship: 'Guardian',
    emergencyNumber: '09181234567',
  }, adminToken);
  assert.equal(legacyMove.response.ok, true, JSON.stringify(legacyMove.body));
  assert.equal((await db.doc(`roomBedAssignments/${integrityRoomId}_d`).get()).data().tenantId,
    legacy.localId);
});

test('concurrent tenant creates cannot claim the same bed', async () => {
  const attempts = await Promise.all([
    callFunction('manageTenant', {
      action: 'create', fullName: 'Race One', loginId: `race-one-${suffix}@example.test`,
      contactNumber: '', roomId: roomB, bedNumber: 'B', status: 'active',
      moveInDate: '2026-11-23T00:00:00+08:00',
    }, adminToken),
    callFunction('manageTenant', {
      action: 'create', fullName: 'Race Two', loginId: `race-two-${suffix}@example.test`,
      contactNumber: '', roomId: roomB, bedNumber: 'B', status: 'active',
      moveInDate: '2026-11-23T00:00:00+08:00',
    }, adminToken),
  ]);
  assert.equal(attempts.filter((result) => result.response.ok).length, 1,
    JSON.stringify(attempts.map((result) => result.body)));
  for (const result of attempts) {
    if (result.response.ok) createdAuthUids.add(result.body.result.tenantId);
  }
  assert.equal((await db.doc(`roomBedAssignments/${roomB}_b`).get()).exists, true);

  const capacityRoom = (await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-capacity-race`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken)).body.result.roomId;
  const capacityRace = await Promise.all([
    callFunction('manageTenant', {
      action: 'create', fullName: 'Capacity Race', loginId: `capacity-race-${suffix}@example.test`,
      contactNumber: '', roomId: capacityRoom,
      bedNumber: 'B', status: 'active', moveInDate: '2026-11-23T00:00:00+08:00',
    }, adminToken),
    callFunction('manageRoom', {
      action: 'update', roomId: capacityRoom, roomNumber: `R-${suffix}-capacity-race`,
      capacity: 1, monthlyRate: 1500, status: 'available',
    }, adminToken),
  ]);
  assert.equal(capacityRace.filter((result) => result.response.ok).length, 1,
    JSON.stringify(capacityRace.map((result) => result.body)));
  for (const result of capacityRace) {
    if (result.response.ok) createdAuthUids.add(result.body.result.tenantId);
  }
  const finalCapacity = (await db.doc(`rooms/${capacityRoom}`).get()).data().capacity;
  const bedB = await db.doc(`roomBedAssignments/${capacityRoom}_b`).get();
  if (finalCapacity === 1) assert.equal(bedB.exists, false);
  else assert.equal(bedB.exists, true);
});

test('lifecycle callable preserves and releases the owned reservation and preserves billing', async () => {
  const lifecycleRoomResult = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-lifecycle`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(lifecycleRoomResult.response.ok, true, JSON.stringify(lifecycleRoomResult.body));
  const lifecycleRoom = lifecycleRoomResult.body.result.roomId;
  const created = await callFunction('manageTenant', {
    action: 'create', fullName: 'Lifecycle Test Tenant',
    loginId: `lifecycle-${suffix}@example.test`, contactNumber: '',
    roomId: lifecycleRoom, bedNumber: 'A', status: 'pending', moveInDate: null,
  }, adminToken);
  assert.equal(created.response.ok, true, JSON.stringify(created.body));
  const lifecycleTenantId = created.body.result.tenantId;
  createdAuthUids.add(lifecycleTenantId);
  const reservation = db.doc(`roomBedAssignments/${lifecycleRoom}_a`);
  const billRef = db.doc(`bills/${lifecycleTenantId}-phase2`);
  await billRef.set({ tenantId: lifecycleTenantId, status: 'pending', amount: 1500 });

  let result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'activate',
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`tenants/${lifecycleTenantId}`).get()).data().status, 'pending');
  const scheduledDate = addCalendarDays(manilaCalendarDate(Date.now()), 5);
  await db.doc(`tenants/${lifecycleTenantId}`).update({
    moveInDate: Timestamp.fromDate(manilaDateStart(scheduledDate)),
  });

  const validReservation = (await reservation.get()).data();
  await reservation.update({ tenantId: 'another-tenant' });
  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'activate',
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.equal((await reservation.get()).data().tenantId, 'another-tenant');
  await reservation.set(validReservation);

  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'activate',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  const activatedTenant = (await db.doc(`tenants/${lifecycleTenantId}`).get()).data();
  assert.equal(activatedTenant.status, 'active');
  assert.equal(manilaCalendarDate(activatedTenant.moveInDate.toDate().getTime()),
    manilaCalendarDate(Date.now()));
  assert.equal(manilaCalendarDate(activatedTenant.scheduledMoveInDate.toDate().getTime()), scheduledDate);
  assert.equal(activatedTenant.activationSource, 'admin_early_move_in');
  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'activate',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal(result.body.result.alreadyApplied, true);
  assert.equal((await reservation.get()).data().tenantId, lifecycleTenantId);

  result = await callFunction('manageTenant', {
    action: 'update', tenantId: lifecycleTenantId, fullName: 'Lifecycle Test Tenant',
    contactNumber: '', roomId: roomB, bedNumber: 'A', status: 'active',
    moveInDate: null,
  }, adminToken);
  expectCallableError(result, 'FAILED_PRECONDITION');
  assert.ok((await db.doc(`tenants/${lifecycleTenantId}`).get()).data().moveInDate);

  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'temporary_away',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await reservation.get()).data().tenantId, lifecycleTenantId);

  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'return_to_active',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await reservation.get()).data().tenantId, lifecycleTenantId);

  // Legacy duplicate claims must not keep an unoccupied bed blocked after move-out.
  const staleRoomResult = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-lifecycle-stale`, capacity: 2,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(staleRoomResult.response.ok, true, JSON.stringify(staleRoomResult.body));
  const staleRoom = staleRoomResult.body.result.roomId;
  const staleReservation = db.doc(`roomBedAssignments/${staleRoom}_a`);
  await staleReservation.set({
    tenantId: lifecycleTenantId, roomId: staleRoom, bedNumber: 'A',
  });
  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'move_out',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await reservation.get()).exists, false);
  assert.equal((await staleReservation.get()).exists, false);
  const tenantDoc = (await db.doc(`tenants/${lifecycleTenantId}`).get()).data();
  assert.equal(tenantDoc.status, 'moved_out');
  assert.ok(tenantDoc.movedOutAt);
  assert.ok(tenantDoc.lifecycleEvents.some((event) => event.type === 'move_out'));
  assert.equal((await billRef.get()).exists, true);
  assert.equal((await billRef.get()).data().amount, 1500);

  result = await callFunction('transitionTenantLifecycle', {
    tenantId: lifecycleTenantId, action: 'move_out',
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
});

test('Firestore rules deny client writes to protected collections and retain allowed reads', async () => {
  await db.doc(`announcements/test-${suffix}`).set({
    title: 'Local announcement', message: 'Emulator-only test', audience: 'tenants',
  });
  const roomWrite = await directFirestore(`rooms/${roomA}`, 'PATCH', adminToken, { roomNumber: 'client-write' });
  assert.equal(roomWrite.status, 403);
  const tenantWrite = await directFirestore(`tenants/${tenantA}`, 'PATCH', adminToken, { status: 'active' });
  assert.equal(tenantWrite.status, 403);
  const adminOnboardingWrite = await directFirestore(`users/${tenantA}`, 'PATCH', adminToken, {
    onboardingStatus: 'complete',
  });
  assert.equal(adminOnboardingWrite.status, 403);
  const tenantOnboardingWrite = await directFirestore(`users/${tenantA}`, 'PATCH', tenantAToken, {
    onboardingStatus: 'complete',
  });
  assert.equal(tenantOnboardingWrite.status, 403);
  const reservationWrite = await directFirestore(`roomBedAssignments/${roomA}_a`, 'PATCH', adminToken, {
    tenantId: tenantA, roomId: roomA, bedNumber: 'A',
  });
  assert.equal(reservationWrite.status, 403);

  const billingRuleBill = db.doc(`bills/${tenantUid}-billing-rules-${suffix}`);
  await billingRuleBill.set({
    tenantId: tenantUid, amount: 1000, lateFee: 0, overdueDays: 0,
    dueDate: Timestamp.fromDate(new Date('2098-01-07T00:00:00+08:00')),
    status: 'pending', hasProof: false,
  });
  const feeWrite = await directFirestore(billingRuleBill.path, 'PATCH', adminToken, { lateFee: 500 });
  assert.equal(feeWrite.status, 403);
  const rentPaidWrite = await directFirestore(billingRuleBill.path, 'PATCH', adminToken, { rentPaid: 1000 });
  assert.equal(rentPaidWrite.status, 403);
  const amountPaidWrite = await directFirestore(billingRuleBill.path, 'PATCH', adminToken, { amountPaid: 1000 });
  assert.equal(amountPaidWrite.status, 403);
  const statusWrite = await directFirestore(billingRuleBill.path, 'PATCH', adminToken, { status: 'paid' });
  assert.equal(statusWrite.status, 403);
  const reminderWrite = await directFirestore(billingRuleBill.path, 'PATCH', adminToken, {
    reminderMessage: 'Synthetic reminder', reminderSentAt: Timestamp.now(),
  }, true);
  assert.equal(reminderWrite.ok, true);
  const dueDateWrite = await directFirestore(billingRuleBill.path, 'PATCH', adminToken, { dueDate: 'forged' });
  assert.equal(dueDateWrite.status, 403);
  const tenantFeeWrite = await directFirestore(billingRuleBill.path, 'PATCH', tenantToken, { lateFee: 500 });
  assert.equal(tenantFeeWrite.status, 403);
  const adminBillDelete = await directFirestore(billingRuleBill.path, 'DELETE', adminToken);
  assert.equal(adminBillDelete.status, 403);

  const roomRead = await directFirestore(`rooms/${roomA}`, 'GET', tenantToken);
  assert.equal(roomRead.status, 200);
  const roomWithPrivateField = db.doc(`rooms/private-field-${suffix}`);
  await roomWithPrivateField.set({
    roomNumber: 'Synthetic Room', capacity: 2, monthlyRate: 1200,
    status: 'available', assignmentVersion: 0,
    tenantEmail: 'private@example.test', internalNote: 'Admin-only note',
  });
  try {
    assert.equal((await directFirestore(
      roomWithPrivateField.path, 'GET', tenantToken,
    )).status, 403, 'Non-Admin room reads must fail closed on unexpected fields');
    assert.equal((await directFirestore(
      roomWithPrivateField.path, 'GET', adminToken,
    )).status, 200, 'Admin room reads retain access to operational room records');
    assert.equal((await directFirestore(
      roomWithPrivateField.path, 'GET', null,
    )).status, 403, 'Anonymous clients cannot read room documents directly');
  } finally {
    await roomWithPrivateField.delete();
  }
  const announcementRead = await directFirestore(`announcements/test-${suffix}`, 'GET', tenantToken);
  assert.equal(announcementRead.status, 200);
  const movedOutRead = await directFirestore(`bills/${tenantA}-phase1d`, 'GET', tenantAToken);
  assert.equal(movedOutRead.status, 403);
  const unrelatedStaffWrite = await directFirestore(`staff/test-${suffix}`, 'PATCH', adminToken, {
    fullName: 'Local Staff', status: 'active',
  });
  assert.equal(unrelatedStaffWrite.status, 403);
});

test('Admin collection streams can read required data while non-Admin access stays scoped', async () => {
  const reservationRef = db.doc(`roomBedAssignments/read-access-${suffix}`);
  const guestApplicationRef = db.doc(`guestApplications/read-access-${suffix}`);
  await Promise.all([
    reservationRef.set({ tenantId: tenantUid, roomId: roomA, bedNumber: 'A' }),
    guestApplicationRef.set({ email: `read-access-${suffix}@example.test` }),
  ]);

  const collectionQuery = (collectionId, token, orderBy) => directFirestoreQuery({
    from: [{ collectionId }],
    ...(orderBy ? {
      orderBy: [{
        field: { fieldPath: orderBy },
        direction: 'DESCENDING',
      }],
    } : {}),
  }, token);

  try {
    for (const [collectionId, orderBy] of [
      ['rooms', undefined],
      ['tenants', undefined],
      ['roomBedAssignments', undefined],
      ['guestApplications', 'submittedAt'],
    ]) {
      const adminRead = await collectionQuery(collectionId, adminToken, orderBy);
      assert.equal(adminRead.response.status, 200,
        `Admin query denied for ${collectionId}: ${JSON.stringify(adminRead.body)}`);
    }

    // Existing room access is intentionally available to signed-in tenants;
    // private tenant, reservation, and guest-application collections are not.
    assert.equal((await collectionQuery('rooms', tenantToken)).response.status, 200);
    for (const collectionId of ['tenants', 'roomBedAssignments', 'guestApplications']) {
      assert.equal((await collectionQuery(collectionId, tenantToken)).response.status, 403,
        `Tenant query unexpectedly allowed for ${collectionId}`);
      assert.equal((await collectionQuery(collectionId, null)).response.status, 403,
        `Anonymous query unexpectedly allowed for ${collectionId}`);
    }

    assert.equal((await directFirestore(
      `tenants/${tenantUid}`, 'GET', tenantToken,
    )).status, 200, 'Tenant must retain access to their own tenant record');
    assert.equal((await directFirestore(
      `bills/${tenantUid}-phase1d`, 'GET', tenantToken,
    )).status, 403, 'Sensitive bill access remains denied when not owned by this tenant');
  } finally {
    await Promise.all([reservationRef.delete(), guestApplicationRef.delete()]);
  }
});

test('maintenance rules allow valid Admin work orders and tenant-owned pending requests only', async () => {
  const createdAt = Timestamp.fromDate(new Date());
  const adminInternalId = `admin-internal-${suffix}`;
  const adminAssignedId = `admin-assigned-${suffix}`;
  const tenantRequestId = `tenant-request-${suffix}`;
  const adminInternal = {
    tenantId: (await auth.verifyIdToken(adminToken)).uid,
    tenantName: 'Synthetic Admin', internal: true,
    roomNumber: `R-${suffix}-1`, category: 'Plumbing', priority: 'routine',
    aiSuggested: null, description: 'Synthetic internal inspection', photoUrl: null,
    status: 'pending', assignedTo: null, assignedName: null, createdAt,
  };
  const internalResult = await directFirestore(
    `maintenance/${adminInternalId}`, 'PATCH', adminToken, adminInternal,
  );
  assert.equal(internalResult.status, 200, await internalResult.text());
  createdMaintenanceIds.add(adminInternalId);

  const assignedResult = await directFirestore(
    `maintenance/${adminAssignedId}`, 'PATCH', adminToken, {
      ...adminInternal,
      priority: 'urgent', status: 'assigned',
      assignedTo: otherStaffId, assignedName: 'Other Synthetic Staff',
    },
  );
  assert.equal(assignedResult.status, 403);
  const assignedByCallable = await callFunction('createAdminWorkOrder', {
    roomId: roomA, category: 'Plumbing', priority: 'urgent',
    description: 'Synthetic assigned Admin work order', photoUrl: null,
    staffId: otherStaffId,
  }, adminToken);
  assert.equal(assignedByCallable.response.ok, true, JSON.stringify(assignedByCallable.body));
  assert.equal(assignedByCallable.body.result.status, 'assigned');
  createdMaintenanceIds.add(assignedByCallable.body.result.jobId);
  createdMaintenanceIds.add(adminAssignedId);

  const reassignedId = `admin-reassign-${suffix}`;
  const unassignedResult = await directFirestore(
    `maintenance/${reassignedId}`, 'PATCH', adminToken, adminInternal,
  );
  assert.equal(unassignedResult.status, 200, await unassignedResult.text());
  createdMaintenanceIds.add(reassignedId);
  const assignmentUpdate = await directFirestore(
    `maintenance/${reassignedId}`, 'PATCH', adminToken, {
      assignedTo: otherStaffId,
      assignedName: 'Other Synthetic Staff',
      status: 'assigned',
    }, true,
  );
  assert.equal(assignmentUpdate.status, 403);
  const reassigned = await callFunction('assignMaintenance', {
    jobId: reassignedId, staffId: otherStaffId,
  }, adminToken);
  assert.equal(reassigned.response.ok, true, JSON.stringify(reassigned.body));

  const unlinkedStaffId = `staff-unlinked-rules-${suffix}`;
  createdStaffIds.add(unlinkedStaffId);
  await db.doc(`staff/${unlinkedStaffId}`).set({
    fullName: 'Synthetic Unlinked Staff', status: 'active',
  });
  const unlinkedCreate = await directFirestore(
    `maintenance/unlinked-assignee-${suffix}`, 'PATCH', adminToken, {
      ...adminInternal,
      status: 'assigned', assignedTo: unlinkedStaffId,
      assignedName: 'Synthetic Unlinked Staff',
    },
  );
  assert.equal(unlinkedCreate.status, 403);

  const maintenanceTenant = (await db.doc(`tenants/${tenantUid}`).get()).data();
  const tenantRequest = await directFirestore(
    `maintenance/${tenantRequestId}`, 'PATCH', tenantToken, {
      tenantId: tenantUid,
      tenantName: maintenanceTenant.fullName,
      roomNumber: maintenanceTenant.roomNumber,
      category: 'Electrical',
      aiSuggested: null,
      description: 'Synthetic tenant maintenance request',
      photoUrl: 'https://res.cloudinary.com/dormease/image/upload/test.jpg',
      status: 'pending',
      createdAt,
    },
  );
  assert.equal(tenantRequest.status, 200, await tenantRequest.text());
  createdMaintenanceIds.add(tenantRequestId);

  const forgedTenantWorkOrder = await directFirestore(
    `maintenance/forged-${suffix}`, 'PATCH', tenantToken, {
      ...adminInternal,
      tenantId: tenantUid,
      tenantName: 'Synthetic Tenant',
      internal: true,
      priority: 'urgent',
      status: 'in_progress',
      assignedTo: `test-${suffix}`,
      assignedName: 'Synthetic Active Staff',
    },
  );
  assert.equal(forgedTenantWorkOrder.status, 403);

  const otherTenantUid = (await auth.verifyIdToken(otherTenantToken)).uid;
  const unauthorizedInternal = await directFirestore(
    `maintenance/unauthorized-${suffix}`, 'PATCH', otherTenantToken, {
      ...adminInternal,
      tenantId: otherTenantUid,
    },
  );
  assert.equal(unauthorizedInternal.status, 403);
  const anonymousWorkOrder = await directFirestore(
    `maintenance/anonymous-${suffix}`, 'PATCH', null, adminInternal,
  );
  assert.ok(anonymousWorkOrder.status >= 400,
    'Anonymous maintenance create was unexpectedly allowed: ' + await anonymousWorkOrder.text());

  const invalidWorkOrder = await directFirestore(
    `maintenance/invalid-${suffix}`, 'PATCH', adminToken, {
      ...adminInternal, category: 'Unlisted category',
    },
  );
  assert.equal(invalidWorkOrder.status, 403);
});

test('Staff maintenance is assignment-scoped and requires Admin review to resolve', async () => {
  await db.doc(`users/${staffUid}`).set({
    role: 'staff', staffId, mustChangePassword: true,
    username: `staff-${suffix}@example.test`,
  });
  expectCallableError(await callFunction('linkStaffAccount', {
    staffId, email: `staff-${suffix}@example.test`,
  }, tenantToken), 'PERMISSION_DENIED');
  const linked = await callFunction('linkStaffAccount', {
    staffId, email: `staff-${suffix}@example.test`,
  }, adminToken);
  assert.equal(linked.response.ok, true, JSON.stringify(linked.body));
  assert.equal(linked.body.result.uid, staffUid);
  assert.equal((await db.doc(`users/${staffUid}`).get()).data().role, 'staff');
  assert.equal((await db.doc(`users/${staffUid}`).get()).data().mustChangePassword, true);
  const signedInStaffToken = await tokenFor(`staff-${suffix}@example.test`);

  const assignmentJobId = `staff-assignment-callable-${suffix}`;
  createdMaintenanceIds.add(assignmentJobId);
  await db.doc(`maintenance/${assignmentJobId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', roomNumber: 'S-0',
    description: 'Synthetic assignment callable test', status: 'pending',
    assignedTo: null, assignedName: null,
  });
  const assignment = await callFunction('assignMaintenance', {
    jobId: assignmentJobId, staffId,
  }, adminToken);
  assert.equal(assignment.response.ok, true, JSON.stringify(assignment.body));
  assert.equal((await db.doc(`maintenance/${assignmentJobId}`).get()).data().assignedTo, staffId);
  const repeatedAssignment = await callFunction('assignMaintenance', {
    jobId: assignmentJobId, staffId,
  }, adminToken);
  assert.equal(repeatedAssignment.response.ok, true, JSON.stringify(repeatedAssignment.body));
  assert.equal(repeatedAssignment.body.result.alreadyAssigned, true);

  const disabledAssignmentJobId = `staff-disabled-assignment-${suffix}`;
  createdMaintenanceIds.add(disabledAssignmentJobId);
  await db.doc(`maintenance/${disabledAssignmentJobId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', roomNumber: 'S-0',
    description: 'Synthetic disabled account assignment test', status: 'pending',
    assignedTo: null, assignedName: null,
  });
  await auth.updateUser(staffUid, { disabled: true });
  const disabledStart = await callFunction('startAssignedMaintenance', {
    jobId: assignmentJobId,
  }, signedInStaffToken);
  assert.ok(
    ['UNAUTHENTICATED', 'PERMISSION_DENIED'].includes(disabledStart.body.error?.status),
    JSON.stringify(disabledStart.body),
  );
  const disabledAssignment = await callFunction('assignMaintenance', {
    jobId: disabledAssignmentJobId, staffId,
  }, adminToken);
  expectCallableError(disabledAssignment, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`maintenance/${disabledAssignmentJobId}`).get()).data().status, 'pending');
  const disabledWorkOrder = await callFunction('createAdminWorkOrder', {
    roomId: roomA, category: 'Plumbing', priority: 'routine',
    description: 'Synthetic disabled staff creation test', photoUrl: null,
    staffId,
  }, adminToken);
  expectCallableError(disabledWorkOrder, 'FAILED_PRECONDITION');
  await auth.updateUser(staffUid, { disabled: false });

  const jobId = `staff-work-${suffix}`;
  createdMaintenanceIds.add(jobId);
  await db.doc(`maintenance/${jobId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', roomNumber: 'S-0',
    category: 'Plumbing', description: 'Synthetic leaking sink',
    photoUrl: 'https://res.cloudinary.com/test/original.jpg',
    status: 'assigned', assignedTo: staffId, assignedName: 'Synthetic Active Staff',
    priority: 'routine', createdAt: Timestamp.now(),
  });

  const incompleteReviewId = `staff-incomplete-review-${suffix}`;
  createdMaintenanceIds.add(incompleteReviewId);
  await db.doc(`maintenance/${incompleteReviewId}`).set({
    tenantId: tenantUid, status: 'pending_admin_verification',
    assignedTo: staffId, completionNotes: '', completionPhotoUrl: null,
  });
  expectCallableError(await callFunction('reviewMaintenanceCompletion', {
    jobId: incompleteReviewId, decision: 'approve',
  }, adminToken), 'FAILED_PRECONDITION');

  const ownRead = await directFirestore(`maintenance/${jobId}`, 'GET', signedInStaffToken);
  assert.equal(ownRead.status, 200, await ownRead.text());
  const assignedList = await directFirestoreQuery({
    from: [{ collectionId: 'maintenance' }],
    where: {
      fieldFilter: {
        field: { fieldPath: 'assignedTo' },
        op: 'EQUAL',
        value: { stringValue: staffId },
      },
    },
  }, signedInStaffToken);
  assert.equal(assignedList.response.status, 200, JSON.stringify(assignedList.body));
  assert.ok(assignedList.body.some((item) => item.document?.name?.endsWith(`/maintenance/${jobId}`)));
  const otherRead = await directFirestore(`maintenance/${jobId}`, 'GET', otherStaffToken);
  assert.equal(otherRead.status, 403);
  const directResolve = await directFirestore(`maintenance/${jobId}`, 'PATCH', signedInStaffToken, {
    status: 'resolved',
  }, true);
  assert.equal(directResolve.status, 403);
  expectCallableError(await callFunction('startAssignedMaintenance', { jobId }, otherStaffToken), 'PERMISSION_DENIED');

  const started = await callFunction('startAssignedMaintenance', { jobId }, signedInStaffToken);
  assert.equal(started.response.ok, true, JSON.stringify(started.body));
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().status, 'in_progress');
  expectCallableError(await callFunction('submitMaintenanceCompletion', {
    jobId, notes: 'Attempted by another Staff account.',
    photoUrl: 'https://res.cloudinary.com/test/unauthorized-proof.jpg',
  }, otherStaffToken), 'PERMISSION_DENIED');

  expectCallableError(await callFunction('submitMaintenanceCompletion', {
    jobId, notes: 'Fixed sink', photoUrl: 'https://example.test/proof.jpg',
  }, signedInStaffToken), 'INVALID_ARGUMENT');
  const submitted = await callFunction('submitMaintenanceCompletion', {
    jobId, notes: 'Replaced the worn washer and tested for leaks.',
    photoUrl: 'https://res.cloudinary.com/test/completion.jpg',
  }, signedInStaffToken);
  assert.equal(submitted.response.ok, true, JSON.stringify(submitted.body));
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().status, 'pending_admin_verification');
  expectCallableError(await callFunction('reviewMaintenanceCompletion', {
    jobId, decision: 'approve',
  }, signedInStaffToken), 'PERMISSION_DENIED');

  const correction = await callFunction('reviewMaintenanceCompletion', {
    jobId, decision: 'request_correction', feedback: 'Please attach a clearer after photo.',
  }, adminToken);
  assert.equal(correction.response.ok, true, JSON.stringify(correction.body));
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().adminFeedback,
    'Please attach a clearer after photo.');
  assert.equal((await callFunction('startAssignedMaintenance', { jobId }, signedInStaffToken)).response.ok, true);
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().adminFeedback,
    'Please attach a clearer after photo.',
  'Correction instructions remain visible after Staff starts the repair.');
  assert.equal((await callFunction('submitMaintenanceCompletion', {
    jobId, notes: 'Rechecked the repair and attached a clear photo.',
    photoUrl: 'https://res.cloudinary.com/test/completion-retry.jpg',
  }, signedInStaffToken)).response.ok, true);
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().adminFeedback, undefined,
    'Correction feedback clears after Staff resubmits.');
  const approved = await callFunction('reviewMaintenanceCompletion', {
    jobId, decision: 'approve',
  }, adminToken);
  assert.equal(approved.response.ok, true, JSON.stringify(approved.body));
  const resolved = (await db.doc(`maintenance/${jobId}`).get()).data();
  assert.equal(resolved.status, 'resolved');
  assert.equal(resolved.description, 'Synthetic leaking sink');
  assert.equal(resolved.photoUrl, 'https://res.cloudinary.com/test/original.jpg');
  assert.equal(resolved.completionNotes, 'Rechecked the repair and attached a clear photo.');
  assert.equal(resolved.completionPhotoUrl, 'https://res.cloudinary.com/test/completion-retry.jpg');
  assert.equal(resolved.verifiedBy, (await auth.getUserByEmail(`admin-${suffix}@example.test`)).uid);
  const tenantView = await directFirestore(`maintenance/${jobId}`, 'GET', tenantToken);
  const tenantViewBody = await tenantView.json();
  assert.equal(tenantView.status, 200, JSON.stringify(tenantViewBody));
  assert.equal(tenantViewBody.fields.status.stringValue, 'resolved');
  assert.equal(tenantViewBody.fields.photoUrl.stringValue,
    'https://res.cloudinary.com/test/original.jpg');
});

test('Staff account deletion is Admin-only and preserves open work until reassigned', async () => {
  const staffIdToDelete = `delete-staff-${suffix}`;
  const staffAuth = await signUp(`delete-staff-${suffix}@example.test`);
  createdStaffIds.add(staffIdToDelete);
  await db.doc(`staff/${staffIdToDelete}`).set({
    fullName: 'Synthetic Staff for deletion', status: 'active',
    authUid: staffAuth.localId, accountEmail: staffAuth.email,
  });
  await db.doc(`users/${staffAuth.localId}`).set({
    role: 'staff', staffId: staffIdToDelete, username: staffAuth.email,
  });

  expectCallableError(await callFunction('deleteStaffAccount', {
    staffId: staffIdToDelete,
  }), 'UNAUTHENTICATED');
  expectCallableError(await callFunction('deleteStaffAccount', {
    staffId: staffIdToDelete,
  }, tenantToken), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('deleteStaffAccount', {
    staffId: staffIdToDelete,
  }, staffToken), 'PERMISSION_DENIED');
  assert.equal((await directFirestore(`staff/${staffIdToDelete}`, 'DELETE', adminToken)).status, 403);

  const jobId = `staff-open-before-delete-${suffix}`;
  createdMaintenanceIds.add(jobId);
  await db.doc(`maintenance/${jobId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', roomNumber: 'S-0',
    category: 'Plumbing', description: 'Synthetic open task', status: 'assigned',
    assignedTo: staffIdToDelete, assignedName: 'Synthetic Staff for deletion',
    priority: 'routine', createdAt: Timestamp.now(),
  });
  const blocked = await callFunction('deleteStaffAccount', {
    staffId: staffIdToDelete,
  }, adminToken);
  expectCallableError(blocked, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`staff/${staffIdToDelete}`).get()).exists, true);
  assert.equal((await directFirestore(`staff/${staffIdToDelete}`, 'PATCH', adminToken, {
    status: 'inactive',
  }, true)).status, 403);
  assert.equal((await auth.getUser(staffAuth.localId)).uid, staffAuth.localId);
  assert.equal((await db.doc(`users/${staffAuth.localId}`).get()).exists, true);

  await db.doc(`maintenance/${jobId}`).update({ status: 'resolved' });
  const deleted = await callFunction('deleteStaffAccount', {
    staffId: staffIdToDelete,
  }, adminToken);
  assert.equal(deleted.response.ok, true, JSON.stringify(deleted.body));
  assert.equal(deleted.body.result.deleted, true);
  assert.equal((await db.doc(`staff/${staffIdToDelete}`).get()).exists, false);
  assert.equal((await db.doc(`users/${staffAuth.localId}`).get()).exists, false);
  assert.equal((await db.doc(`maintenance/${jobId}`).get()).data().status, 'resolved');
  const repeated = await callFunction('deleteStaffAccount', {
    staffId: staffIdToDelete,
  }, adminToken);
  assert.equal(repeated.response.ok, true, JSON.stringify(repeated.body));
  assert.equal(repeated.body.result.alreadyDeleted, true);
  await assert.rejects(
    auth.getUser(staffAuth.localId),
    (error) => error.code === 'auth/user-not-found',
  );
});

test('Staff profile lifecycle is Admin-only and deactivation checks unresolved assignments', async () => {
  const selfStaffId = `staff-lifecycle-self-${suffix}`;
  const selfAuth = await signUp(`staff-lifecycle-self-${suffix}@example.test`);
  createdStaffIds.add(selfStaffId);
  await db.doc(`staff/${selfStaffId}`).set({
    fullName: 'Synthetic Self Staff', position: 'Caretaker',
    phone: '09154444444', status: 'active', hiredDate: Timestamp.now(),
    authUid: selfAuth.localId,
  });
  await db.doc(`users/${selfAuth.localId}`).set({
    role: 'staff', staffId: selfStaffId, username: selfAuth.email,
  });
  const selfToken = await tokenFor(selfAuth.email);
  const selfUpdate = await callFunction('updateStaffProfile', {
    staffId: selfStaffId, fullName: 'Synthetic Self Staff',
    position: 'Caretaker', phone: '09154444444', status: 'inactive',
    hiredDate: new Date().toISOString(),
  }, selfToken);
  expectCallableError(selfUpdate, 'PERMISSION_DENIED');
  assert.equal((await directFirestore(`staff/${selfStaffId}`, 'PATCH', selfToken, {
    status: 'inactive',
  }, true)).status, 403);

  const emptyStaffId = `staff-lifecycle-empty-${suffix}`;
  createdStaffIds.add(emptyStaffId);
  await db.doc(`staff/${emptyStaffId}`).set({
    fullName: 'Synthetic Empty Staff', position: 'Caretaker',
    phone: '09153333333', status: 'active', hiredDate: Timestamp.now(),
  });
  const emptyResult = await callFunction('updateStaffProfile', {
    staffId: emptyStaffId, fullName: 'Synthetic Empty Staff',
    position: 'Caretaker', phone: '09153333333', status: 'inactive',
    hiredDate: new Date().toISOString(),
  }, adminToken);
  assert.equal(emptyResult.response.ok, true, JSON.stringify(emptyResult.body));
  assert.equal((await db.doc(`staff/${emptyStaffId}`).get()).data().status, 'inactive');

  const assignmentGuardJobId = `staff-inactive-assignment-${suffix}`;
  createdMaintenanceIds.add(assignmentGuardJobId);
  await db.doc(`maintenance/${assignmentGuardJobId}`).set({
    tenantId: tenantUid, tenantName: 'Synthetic Tenant', roomNumber: 'S-0',
    category: 'Plumbing', internal: true, priority: 'routine', aiSuggested: null,
    description: 'Synthetic assignment guard test', photoUrl: null,
    status: 'pending', assignedTo: null, assignedName: null,
    createdAt: Timestamp.now(),
  });
  assert.equal((await directFirestore(`maintenance/${assignmentGuardJobId}`, 'PATCH', adminToken, {
    assignedTo: emptyStaffId, assignedName: 'Synthetic Empty Staff', status: 'assigned',
  }, true)).status, 403);
  const activeAssigneeId = `staff-active-assignee-${suffix}`;
  createdStaffIds.add(activeAssigneeId);
  await db.doc(`staff/${activeAssigneeId}`).set({
    fullName: 'Synthetic Active Assignee', status: 'active',
  });
  expectCallableError(await callFunction('assignMaintenance', {
    jobId: assignmentGuardJobId, staffId: activeAssigneeId,
  }, adminToken), 'FAILED_PRECONDITION');
  assert.equal((await directFirestore(`maintenance/${assignmentGuardJobId}`, 'PATCH', adminToken, {
    assignedTo: activeAssigneeId, assignedName: 'Synthetic Active Assignee', status: 'assigned',
  }, true)).status, 403);
  assert.equal((await directFirestore(`maintenance/${assignmentGuardJobId}`, 'PATCH', adminToken, {
    assignedTo: otherStaffId, assignedName: 'Other Synthetic Staff', status: 'assigned',
  }, true)).status, 403);
  const linkedAssignment = await callFunction('assignMaintenance', {
    jobId: assignmentGuardJobId, staffId: otherStaffId,
  }, adminToken);
  assert.equal(linkedAssignment.response.ok, true, JSON.stringify(linkedAssignment.body));
  assert.equal((await db.doc(`maintenance/${assignmentGuardJobId}`).get()).data().assignedTo,
    otherStaffId);
  const pendingAssigneeId = `staff-pending-assignee-${suffix}`;
  createdStaffIds.add(pendingAssigneeId);
  await db.doc(`staff/${pendingAssigneeId}`).set({
    fullName: 'Synthetic Pending Assignee', status: 'active',
    deletionState: 'pending',
  });
  assert.equal((await directFirestore(`maintenance/${assignmentGuardJobId}`, 'PATCH', adminToken, {
    assignedTo: pendingAssigneeId, assignedName: 'Synthetic Pending Assignee',
  }, true)).status, 403);

  const lifecycleStaffId = `staff-lifecycle-${suffix}`;
  createdStaffIds.add(lifecycleStaffId);
  await db.doc(`staff/${lifecycleStaffId}`).set({
    fullName: 'Synthetic Lifecycle Staff', position: 'Caretaker',
    phone: '09150000000', status: 'active', hiredDate: Timestamp.now(),
  });
  const input = {
    staffId: lifecycleStaffId,
    fullName: 'Synthetic Lifecycle Staff Updated',
    position: 'Maintenance Staff', phone: '09151111111', status: 'inactive',
    hiredDate: new Date().toISOString(),
  };

  expectCallableError(await callFunction('updateStaffProfile', {
    ...input, phone: '0912345678',
  }, adminToken), 'INVALID_ARGUMENT');

  expectCallableError(await callFunction('updateStaffProfile', input), 'UNAUTHENTICATED');
  expectCallableError(await callFunction('updateStaffProfile', input, tenantToken), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('updateStaffProfile', input, staffToken), 'PERMISSION_DENIED');
  assert.equal((await directFirestore(`staff/${lifecycleStaffId}`, 'PATCH', adminToken, {
    status: 'inactive',
  }, true)).status, 403);

  const resolvedJobId = `staff-lifecycle-resolved-${suffix}`;
  createdMaintenanceIds.add(resolvedJobId);
  await db.doc(`maintenance/${resolvedJobId}`).set({
    status: 'resolved', assignedTo: lifecycleStaffId,
    assignedName: 'Synthetic Lifecycle Staff', tenantId: tenantUid,
  });
  const deactivated = await callFunction('updateStaffProfile', input, adminToken);
  assert.equal(deactivated.response.ok, true, JSON.stringify(deactivated.body));
  const updated = (await db.doc(`staff/${lifecycleStaffId}`).get()).data();
  assert.equal(updated.status, 'inactive');
  assert.equal(updated.position, 'Maintenance Staff');
  assert.equal((await db.doc(`maintenance/${resolvedJobId}`).get()).data().assignedName,
    'Synthetic Lifecycle Staff Updated');

  const activeStaffId = `staff-lifecycle-open-${suffix}`;
  createdStaffIds.add(activeStaffId);
  await db.doc(`staff/${activeStaffId}`).set({
    fullName: 'Synthetic Open Job Staff', position: 'Caretaker',
    phone: '09152222222', status: 'active', hiredDate: Timestamp.now(),
  });
  const openJobId = `staff-lifecycle-open-job-${suffix}`;
  createdMaintenanceIds.add(openJobId);
  await db.doc(`maintenance/${openJobId}`).set({
    status: 'in_progress', assignedTo: activeStaffId,
    assignedName: 'Synthetic Open Job Staff', tenantId: tenantUid,
  });
  const blocked = await callFunction('updateStaffProfile', {
    ...input, staffId: activeStaffId, status: 'inactive',
  }, adminToken);
  expectCallableError(blocked, 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`staff/${activeStaffId}`).get()).data().status, 'active');
});

test('Staff deletion retry completes after Auth was already removed and preserves unrelated users', async () => {
  const retryStaffId = `staff-delete-retry-${suffix}`;
  const retryAuth = await signUp(`staff-delete-retry-${suffix}@example.test`);
  createdStaffIds.add(retryStaffId);
  await db.doc(`staff/${retryStaffId}`).set({
    fullName: 'Synthetic Retry Staff', status: 'inactive',
    authUid: retryAuth.localId, deletionState: 'pending',
    deletionAuthUid: retryAuth.localId,
  });
  await db.doc(`users/${retryAuth.localId}`).set({
    role: 'staff', staffId: retryStaffId, username: retryAuth.email,
  });
  await auth.deleteUser(retryAuth.localId);

  expectCallableError(await callFunction('updateStaffProfile', {
    staffId: retryStaffId, fullName: 'Synthetic Retry Staff',
    position: 'Caretaker', phone: '09150000000', status: 'active',
    hiredDate: new Date().toISOString(),
  }, adminToken), 'FAILED_PRECONDITION');

  const result = await callFunction('deleteStaffAccount', {
    staffId: retryStaffId,
  }, adminToken);
  assert.equal(result.response.ok, true, JSON.stringify(result.body));
  assert.equal((await db.doc(`staff/${retryStaffId}`).get()).exists, false);
  assert.equal((await db.doc(`users/${retryAuth.localId}`).get()).exists, false);
  assert.equal((await db.doc(`users/${tenantUid}`).get()).exists, true);
});

test('client profile updates cannot change roles but permitted updates still work', async () => {
  const otherUid = (await auth.verifyIdToken(otherTenantToken)).uid;

  const adminProfileEdit = await directFirestore(`users/${tenantUid}`, 'PATCH', adminToken, {
    fullName: 'Synthetic Profile Updated',
  }, true);
  assert.equal(adminProfileEdit.status, 200);

  const selfPromotion = await directFirestore(`users/${tenantUid}`, 'PATCH', tenantToken, {
    role: 'admin',
  }, true);
  assert.equal(selfPromotion.status, 403);

  const crossUserPromotion = await directFirestore(`users/${otherUid}`, 'PATCH', tenantToken, {
    role: 'admin',
  }, true);
  assert.equal(crossUserPromotion.status, 403);

  const adminRoleEdit = await directFirestore(`users/${otherUid}`, 'PATCH', adminToken, {
    role: 'admin',
  }, true);
  assert.equal(adminRoleEdit.status, 403);

  await db.doc(`users/${tenantUid}`).update({ mustChangePassword: true });
  const tenantPasswordGateUpdate = await directFirestore(`users/${tenantUid}`, 'PATCH', tenantToken, {
    mustChangePassword: false,
  }, true);
  assert.equal(tenantPasswordGateUpdate.status, 200);
  assert.equal((await db.doc(`users/${tenantUid}`).get()).data().role, 'tenant');
});

test('public room callables expose sanitized room and bedspace availability only', async () => {
  expectCallableError(await callFunction('getPublicRoomDetails', { roomId: '' }), 'INVALID_ARGUMENT');
  expectCallableError(await callFunction('getPublicRoomDetails', { roomId: 'nested/path' }), 'INVALID_ARGUMENT');
  expectCallableError(await callFunction('getPublicRoomDetails', { roomId: `missing-${suffix}` }), 'NOT_FOUND');

  const publicRoom = await callFunction('getPublicRoomDetails', { roomId: roomA });
  assert.equal(publicRoom.response.ok, true, JSON.stringify(publicRoom.body));
  assert.deepEqual(Object.keys(publicRoom.body.result).sort(), [
    'activeTenantCount', 'amenities', 'availabilityReliable', 'bedspaces',
    'capacity', 'coverImageUrl', 'description', 'galleryImageUrls',
    'inventoryInitialized', 'monthlyRate', 'roomId', 'roomNumber', 'status',
  ]);
  assert.equal(publicRoom.body.result.roomNumber, `R-${suffix}-1`);
  assert.equal(publicRoom.body.result.inventoryInitialized, true);
  assert.equal(publicRoom.body.result.bedspaces.length, 2);
  assert.equal(publicRoom.body.result.bedspaces.some((space) =>
    space.status === 'available'), true,
  'available bedspaces must be represented in the public response');
  assert.equal(publicRoom.body.result.bedspaces.every((space) =>
    ['available', 'reserved', 'occupied', 'unavailable'].includes(space.status)), true);

  const currentRoom = (await db.doc(`rooms/${roomA}`).get()).data();
  const versionBeforePresentationEdit = currentRoom.assignmentVersion;
  const savedPresentation = await callFunction('manageRoom', {
    action: 'update', roomId: roomA,
    roomNumber: currentRoom.roomNumber,
    capacity: currentRoom.capacity,
    monthlyRate: currentRoom.monthlyRate,
    status: currentRoom.status,
    description: 'Quiet shared room near the courtyard.',
    amenities: ['Wi-Fi', 'Study desk'],
    coverImageUrl: 'https://res.cloudinary.com/dhhyy5czz/image/upload/rooms/cover.jpg',
    galleryImageUrls: ['https://res.cloudinary.com/dhhyy5czz/image/upload/rooms/cover.jpg'],
  }, adminToken);
  assert.equal(savedPresentation.response.ok, true, JSON.stringify(savedPresentation.body));
  const presentationRoom = await callFunction('getPublicRoomDetails', { roomId: roomA });
  assert.equal(presentationRoom.body.result.description, 'Quiet shared room near the courtyard.');
  assert.deepEqual(presentationRoom.body.result.amenities, ['Wi-Fi', 'Study desk']);
  assert.equal(presentationRoom.body.result.coverImageUrl,
    'https://res.cloudinary.com/dhhyy5czz/image/upload/rooms/cover.jpg');
  assert.equal(presentationRoom.body.result.galleryImageUrls.length, 1);
  assert.equal((await db.doc(`rooms/${roomA}`).get()).data().assignmentVersion,
    versionBeforePresentationEdit,
    'presentation-only edits do not increment assignmentVersion');
  const invalidImage = await callFunction('manageRoom', {
    action: 'update', roomId: roomA,
    roomNumber: currentRoom.roomNumber,
    capacity: currentRoom.capacity,
    monthlyRate: currentRoom.monthlyRate,
    status: currentRoom.status,
    description: 'Should be rejected', amenities: [],
    coverImageUrl: 'https://attacker.example/image.jpg', galleryImageUrls: [],
  }, adminToken);
  expectCallableError(invalidImage, 'INVALID_ARGUMENT');

  const directRoomRead = await directFirestore(`rooms/${roomA}`, 'GET', null);
  assert.equal(directRoomRead.status, 403);
  assert.equal((await directRoomRead.json()).error.status, 'PERMISSION_DENIED');
  const publicRoomList = await directFirestore('rooms', 'GET', null);
  assert.equal(publicRoomList.status, 403);
  assert.equal((await publicRoomList.json()).error.status, 'PERMISSION_DENIED');

  const roomWithPrivateField = `private-field-${suffix}`;
  await db.doc(`rooms/${roomWithPrivateField}`).set({
    roomNumber: 'Synthetic Room', capacity: 2, monthlyRate: 1200,
    status: 'available', assignmentVersion: 37,
    tenantName: 'Private Synthetic Tenant', tenantEmail: 'private@example.test',
    outstandingBalance: 9900, internalNote: 'not for public clients',
  });
  const sanitized = await callFunction('getPublicRoomDetails', { roomId: roomWithPrivateField });
  assert.equal(sanitized.response.ok, true, JSON.stringify(sanitized.body));
  assert.equal(sanitized.body.result.monthlyRate, 1200);
  assert.equal(sanitized.body.result.inventoryInitialized, false);
  assert.deepEqual(sanitized.body.result.bedspaces, []);
  assert.equal(JSON.stringify(sanitized.body.result).includes('Private Synthetic Tenant'), false);
  assert.equal(JSON.stringify(sanitized.body.result).includes('private@example.test'), false);

  const tenantId = `public-room-occupant-${suffix}`;
  await Promise.all([
    db.doc(`bedspaces/${roomWithPrivateField}__bunk_1_upper`).set({
      roomId: roomWithPrivateField, roomNumber: 'Synthetic Room', bunkNumber: 1,
      position: 'upper', legacyBedNumber: 'A', status: 'available',
    }),
    db.doc(`bedspaces/${roomWithPrivateField}__bunk_1_lower`).set({
      roomId: roomWithPrivateField, roomNumber: 'Synthetic Room', bunkNumber: 1,
      position: 'lower', legacyBedNumber: 'B', status: 'unavailable',
    }),
    db.doc(`tenants/${tenantId}`).set({
      fullName: 'Private Synthetic Tenant', email: 'private@example.test',
      roomId: roomWithPrivateField, bedNumber: 'A', status: 'active',
    }),
    db.doc(`roomBedAssignments/${roomWithPrivateField}_a`).set({
      roomId: roomWithPrivateField, bedNumber: 'A', tenantId,
    }),
  ]);
  const withInventory = await callFunction('getPublicRoomDetails', { roomId: roomWithPrivateField });
  assert.equal(withInventory.response.ok, true, JSON.stringify(withInventory.body));
  assert.equal(withInventory.body.result.inventoryInitialized, true);
  assert.deepEqual(withInventory.body.result.bedspaces, [
    { bunkNumber: 1, position: 'upper', status: 'occupied' },
    { bunkNumber: 1, position: 'lower', status: 'unavailable' },
  ]);
  assert.equal(JSON.stringify(withInventory.body.result).includes(tenantId), false);
  assert.equal(JSON.stringify(withInventory.body.result).includes('Private Synthetic Tenant'), false);

  const listing = await callFunction('listPublicRooms', {});
  assert.equal(listing.response.ok, true, JSON.stringify(listing.body));
  assert.ok(listing.body.result.some((item) => item.roomId === roomWithPrivateField));
});

test('scheduled guest expiration releases only unreferenced missed move-in claims', async () => {
  const scheduler = require('./index').expireGuestApplications;
  assert.equal(typeof scheduler.run, 'function');
  const today = manilaCalendarDate(Date.now());
  const yesterday = addCalendarDays(today, -1);
  const room = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-guest-expiry`, capacity: 6,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(room.response.ok, true, JSON.stringify(room.body));
  const roomId = room.body.result.roomId;
  const applicationFields = {
    firstName: 'Synthetic', middleName: '', lastName: 'Expiry',
    gender: 'prefer_not_to_say', dateOfBirth: '2000-04-12',
    contactNumber: '09171234567', province: 'Pangasinan', city: 'Umingan',
    barangay: 'Luna Weste', street: 'Zone 3', emergencyName: 'QA Contact',
    emergencyRelationship: 'Other', emergencyNumber: '09171234568',
    preferredRoomId: roomId, preferredPosition: 'upper', acceptedRules: true,
    acceptedRulesVersion: 'dormease_rules_current_v1',
  };
  const basePayload = {
    ...applicationFields,
    submissionId: `guest-expiry-safe-${suffix}`,
    email: `guest-expiry-safe-${suffix}@example.test`,
  };
  const safeSubmit = await callFunction('submitGuestApplication', basePayload);
  assert.equal(safeSubmit.response.ok, true, JSON.stringify(safeSubmit.body));
  const safeApplicationId = guestApplicationDocumentId(basePayload.submissionId);
  const safeBedspaceId = `${roomId}__bunk_1_upper`;
  const safeApproval = await callFunction('approveGuestApplication', {
    applicationId: safeApplicationId, roomId, bedspaceId: safeBedspaceId,
    intendedMoveInDate: today,
  }, adminToken);
  assert.equal(safeApproval.response.ok, true, JSON.stringify(safeApproval.body));
  const safeLink = await callFunction('createGuestApplicationConfirmationLink', {
    applicationId: safeApplicationId,
  }, adminToken);
  assert.equal(safeLink.response.ok, true, JSON.stringify(safeLink.body));
  const safeToken = safeLink.body.result.confirmationToken;
  const safeConfirmed = await callFunction('confirmGuestApplication', {
    applicationId: safeApplicationId, token: safeToken, intendedMoveInDate: today,
  });
  assert.equal(safeConfirmed.response.ok, true, JSON.stringify(safeConfirmed.body));
  await db.doc(`guestApplications/${safeApplicationId}`).update({ confirmedMoveInDate: yesterday });

  const heldPayload = {
    ...applicationFields,
    submissionId: `guest-expiry-held-${suffix}`,
    email: `guest-expiry-held-${suffix}@example.test`,
    preferredPosition: 'lower',
  };
  const heldSubmit = await callFunction('submitGuestApplication', heldPayload);
  assert.equal(heldSubmit.response.ok, true, JSON.stringify(heldSubmit.body));
  const heldApplicationId = guestApplicationDocumentId(heldPayload.submissionId);
  const heldBedspaceId = `${roomId}__bunk_1_lower`;
  const heldApproval = await callFunction('approveGuestApplication', {
    applicationId: heldApplicationId, roomId, bedspaceId: heldBedspaceId,
    intendedMoveInDate: today,
  }, adminToken);
  assert.equal(heldApproval.response.ok, true, JSON.stringify(heldApproval.body));
  const heldLink = await callFunction('createGuestApplicationConfirmationLink', {
    applicationId: heldApplicationId,
  }, adminToken);
  assert.equal(heldLink.response.ok, true, JSON.stringify(heldLink.body));
  const heldConfirmed = await callFunction('confirmGuestApplication', {
    applicationId: heldApplicationId,
    token: heldLink.body.result.confirmationToken,
    intendedMoveInDate: today,
  });
  assert.equal(heldConfirmed.response.ok, true, JSON.stringify(heldConfirmed.body));
  await db.doc(`guestApplications/${heldApplicationId}`).update({ confirmedMoveInDate: yesterday });
  await db.doc(`roomBedAssignments/${roomId}_b`).set({
    roomId, bedNumber: 'B', tenantId: `synthetic-reference-${suffix}`,
  });

  const occupiedPayload = {
    ...applicationFields,
    submissionId: `guest-expiry-occupied-${suffix}`,
    email: `guest-expiry-occupied-${suffix}@example.test`,
    preferredPosition: 'upper',
  };
  const occupiedSubmit = await callFunction('submitGuestApplication', occupiedPayload);
  assert.equal(occupiedSubmit.response.ok, true, JSON.stringify(occupiedSubmit.body));
  const occupiedApplicationId = guestApplicationDocumentId(occupiedPayload.submissionId);
  const occupiedBedspaceId = `${roomId}__bunk_2_upper`;
  const occupiedApproval = await callFunction('approveGuestApplication', {
    applicationId: occupiedApplicationId, roomId, bedspaceId: occupiedBedspaceId,
    intendedMoveInDate: today,
  }, adminToken);
  assert.equal(occupiedApproval.response.ok, true, JSON.stringify(occupiedApproval.body));
  const occupiedLink = await callFunction('createGuestApplicationConfirmationLink', {
    applicationId: occupiedApplicationId,
  }, adminToken);
  assert.equal(occupiedLink.response.ok, true, JSON.stringify(occupiedLink.body));
  const occupiedConfirmed = await callFunction('confirmGuestApplication', {
    applicationId: occupiedApplicationId,
    token: occupiedLink.body.result.confirmationToken,
    intendedMoveInDate: today,
  });
  assert.equal(occupiedConfirmed.response.ok, true, JSON.stringify(occupiedConfirmed.body));
  await db.doc(`guestApplications/${occupiedApplicationId}`).update({ confirmedMoveInDate: yesterday });
  await db.doc(`tenants/synthetic-occupant-${suffix}`).set({
    roomId, bedNumber: 'C', status: 'active',
  });
  await db.doc(`roomBedAssignments/${roomId}_c`).set({
    roomId, bedNumber: 'C', tenantId: `synthetic-occupant-${suffix}`,
  });

  const result = await scheduler.run();
  assert.ok(result.expired >= 3);
  assert.equal((await db.doc(`guestApplications/${safeApplicationId}`).get()).data().status, 'expired');
  assert.equal((await db.doc(`bedspaces/${safeBedspaceId}`).get()).data().status, 'available');
  expectCallableError(await callFunction('convertGuestApplication', {
    applicationId: safeApplicationId,
    roomId,
    bedNumber: 'A',
    email: basePayload.email,
    moveInDate: new Date().toISOString(),
  }, adminToken), 'FAILED_PRECONDITION');
  assert.equal((await db.doc(`guestApplications/${heldApplicationId}`).get()).data().expirationReviewRequired, true);
  assert.equal((await db.doc(`bedspaces/${heldBedspaceId}`).get()).data().status, 'reserved');
  assert.equal((await db.doc(`guestApplications/${occupiedApplicationId}`).get()).data().expirationReviewRequired, true);
  assert.equal((await db.doc(`bedspaces/${occupiedBedspaceId}`).get()).data().status, 'reserved');
});

test('announcement audience rules distinguish guests, tenants, public, and Admin access', async () => {
  const ids = {
    public: `public-${suffix}`,
    guests: `guests-${suffix}`,
    tenants: `tenants-${suffix}`,
    admin: `admin-${suffix}`,
    missing: `missing-audience-${suffix}`,
    staff: `staff-audience-${suffix}`,
    invalid: `invalid-audience-${suffix}`,
  };
  await Promise.all(Object.entries(ids).map(([audience, id]) => db.doc(`announcements/${id}`).set({
    title: `Synthetic ${audience}`, message: 'Emulator-only', audience,
  })));
  await db.doc(`announcements/${ids.missing}`).set({
    title: 'Legacy announcement', message: 'No audience field.',
  });
  await db.doc(`announcements/${ids.invalid}`).set({
    title: 'Invalid audience announcement', message: 'Invalid audience.', audience: 'unknown',
  });

  const publicRead = await directFirestore(`announcements/${ids.public}`, 'GET', null);
  assert.equal(publicRead.status, 200);
  const guestRead = await directFirestore(`announcements/${ids.guests}`, 'GET', null);
  assert.equal(guestRead.status, 200);
  const tenantRead = await directFirestore(`announcements/${ids.tenants}`, 'GET', null);
  assert.equal(tenantRead.status, 403);
  const adminRead = await directFirestore(`announcements/${ids.admin}`, 'GET', null);
  assert.equal(adminRead.status, 403);
  assert.equal((await directFirestore(`announcements/${ids.missing}`, 'GET', null)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.staff}`, 'GET', null)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.invalid}`, 'GET', null)).status, 403);

  assert.equal((await directFirestore(`announcements/${ids.public}`, 'GET', tenantToken)).status, 200);
  assert.equal((await directFirestore(`announcements/${ids.tenants}`, 'GET', tenantToken)).status, 200);
  assert.equal((await directFirestore(`announcements/${ids.guests}`, 'GET', tenantToken)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.admin}`, 'GET', tenantToken)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.missing}`, 'GET', tenantToken)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.staff}`, 'GET', tenantToken)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.invalid}`, 'GET', tenantToken)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.public}`, 'GET', staffToken)).status, 200);
  assert.equal((await directFirestore(`announcements/${ids.tenants}`, 'GET', staffToken)).status, 403);
  assert.equal((await directFirestore(`announcements/${ids.guests}`, 'GET', staffToken)).status, 403);
  for (const id of Object.values(ids)) {
    assert.equal((await directFirestore(`announcements/${id}`, 'GET', adminToken)).status, 200);
  }

  const allowedQuery = await directFirestoreQuery({
    from: [{ collectionId: 'announcements' }],
    where: {
      fieldFilter: {
        field: { fieldPath: 'audience' }, op: 'IN',
        value: { arrayValue: { values: [{ stringValue: 'public' }, { stringValue: 'guests' }] } },
      },
    },
  });
  assert.equal(allowedQuery.response.status, 200, JSON.stringify(allowedQuery.body));
  const returnedIds = allowedQuery.body.map((row) => row.document?.name?.split('/').pop()).filter(Boolean);
  assert.ok(returnedIds.includes(ids.public));
  assert.ok(returnedIds.includes(ids.guests));
  assert.equal(returnedIds.includes(ids.tenants), false);
  assert.equal(returnedIds.includes(ids.admin), false);

  const unfilteredQuery = await directFirestoreQuery({ from: [{ collectionId: 'announcements' }] });
  assert.equal(unfilteredQuery.response.status, 403);

  const tenantQuery = await directFirestoreQuery({
    from: [{ collectionId: 'announcements' }],
    where: {
      fieldFilter: {
        field: { fieldPath: 'audience' }, op: 'IN',
        value: { arrayValue: { values: [{ stringValue: 'public' }, { stringValue: 'tenants' }] } },
      },
    },
  }, tenantToken);
  assert.equal(tenantQuery.response.status, 200, JSON.stringify(tenantQuery.body));
  const tenantIds = tenantQuery.body.map((row) => row.document?.name?.split('/').pop()).filter(Boolean);
  assert.ok(tenantIds.includes(ids.public));
  assert.ok(tenantIds.includes(ids.tenants));
  assert.equal(tenantIds.includes(ids.guests), false);

  const adminQuery = await directFirestoreQuery({ from: [{ collectionId: 'announcements' }] }, adminToken);
  assert.equal(adminQuery.response.status, 200, JSON.stringify(adminQuery.body));
});

test('announcement writes validate content and allow only Admin creation and editing', async () => {
  const withoutImageId = `announcement-no-image-${suffix}`;
  const withImageId = `announcement-with-image-${suffix}`;
  const baseFields = {
    title: 'Synthetic announcement',
    message: 'Emulator-only announcement content.',
    audience: 'tenants',
    postedAt: Timestamp.now(),
  };

  const noImageCreate = await directFirestore(
    `announcements/${withoutImageId}`, 'PATCH', adminToken, baseFields,
  );
  assert.equal(noImageCreate.status, 200, await noImageCreate.text());
  const noImageDoc = (await db.doc(`announcements/${withoutImageId}`).get()).data();
  assert.equal(noImageDoc.audience, 'tenants');
  assert.equal('imageUrl' in noImageDoc, false);

  const imageUrl = 'https://res.cloudinary.com/dormease/image/upload/demo.png';
  const imageCreate = await directFirestore(
    `announcements/${withImageId}`, 'PATCH', adminToken,
    { ...baseFields, audience: 'guests', imageUrl },
  );
  assert.equal(imageCreate.status, 200, await imageCreate.text());
  const imageDoc = (await db.doc(`announcements/${withImageId}`).get()).data();
  assert.equal(imageDoc.audience, 'guests');
  assert.equal(imageDoc.imageUrl, imageUrl);

  const edit = await directFirestore(
    `announcements/${withImageId}`, 'PATCH', adminToken,
    { ...baseFields, title: 'Updated synthetic announcement', audience: 'public', imageUrl },
  );
  assert.equal(edit.status, 200, await edit.text());
  assert.equal((await db.doc(`announcements/${withImageId}`).get()).data().audience, 'public');

  const tenantWrite = await directFirestore(
    `announcements/tenant-write-${suffix}`, 'PATCH', tenantToken, baseFields,
  );
  assert.equal(tenantWrite.status, 403);
  const anonymousWrite = await directFirestore(
    `announcements/anonymous-write-${suffix}`, 'PATCH', null, baseFields,
  );
  assert.equal(anonymousWrite.status, 403);

  const invalidAudience = await directFirestore(
    `announcements/invalid-audience-${suffix}`, 'PATCH', adminToken,
    { ...baseFields, audience: 'admins' },
  );
  assert.equal(invalidAudience.status, 403);
  const invalidImage = await directFirestore(
    `announcements/invalid-image-${suffix}`, 'PATCH', adminToken,
    { ...baseFields, imageUrl: 'https://example.test/not-cloudinary.png' },
  );
  assert.equal(invalidImage.status, 403);
  const oversizedTitle = await directFirestore(
    `announcements/oversized-title-${suffix}`, 'PATCH', adminToken,
    { ...baseFields, title: 'T'.repeat(121) },
  );
  assert.equal(oversizedTitle.status, 403);
  const oversizedMessage = await directFirestore(
    `announcements/oversized-message-${suffix}`, 'PATCH', adminToken,
    { ...baseFields, message: 'M'.repeat(10001) },
  );
  assert.equal(oversizedMessage.status, 403);

  const blankTitle = await directFirestore(
    `announcements/blank-title-${suffix}`, 'PATCH', adminToken,
    { ...baseFields, title: '   ' },
  );
  assert.equal(blankTitle.status, 403);
  const blankMessage = await directFirestore(
    `announcements/blank-message-${suffix}`, 'PATCH', adminToken,
    { ...baseFields, message: '\t\r\n' },
  );
  assert.equal(blankMessage.status, 403);
});

test('receipt allocation is Admin-only, atomic, unique, and idempotent', async () => {
  const billOne = db.doc(`bills/${tenantUid}-receipt-one-${suffix}`);
  const billTwo = db.doc(`bills/${tenantUid}-receipt-two-${suffix}`);
  const billThree = db.doc(`bills/${tenantUid}-receipt-three-${suffix}`);
  const legacyBill = db.doc(`bills/${tenantUid}-receipt-legacy-${suffix}`);
  const counterRef = db.doc('counters/receipt');
  await Promise.all([billOne, billTwo, billThree].map((ref) => ref.set({
    tenantId: tenantUid, amount: 1000, lateFee: 0, status: 'paid',
  })));

  expectCallableError(await callFunction('allocateReceiptNumber', { billId: billOne.id }), 'UNAUTHENTICATED');
  expectCallableError(await callFunction('allocateReceiptNumber', { billId: billOne.id }, tenantToken), 'PERMISSION_DENIED');
  expectCallableError(await callFunction('allocateReceiptNumber', { billId: 'missing-receipt-bill' }, adminToken), 'NOT_FOUND');

  const directCounterWrite = await directFirestore('counters/receipt', 'PATCH', adminToken, { last: 9000 });
  assert.equal(directCounterWrite.status, 403);
  const directReceiptWrite = await directFirestore(billOne.path, 'PATCH', adminToken, { receiptNo: 9000 }, true);
  assert.equal(directReceiptWrite.status, 403);

  const savedCounter = await counterRef.get();
  if (savedCounter.exists) await counterRef.delete();
  const missingCounter = await callFunction(
    'allocateReceiptNumber', { billId: billOne.id }, adminToken,
  );
  expectCallableError(missingCounter, 'FAILED_PRECONDITION');
  assert.equal((await counterRef.get()).exists, false);
  if (savedCounter.exists) await counterRef.set(savedCounter.data());

  const counterStart = 1_000_000_000_000 + Date.now();
  await counterRef.set({ last: counterStart });
  await legacyBill.set({
    tenantId: tenantUid, amount: 1000, lateFee: 0, status: 'paid',
    receiptNo: counterStart + 1,
  });
  const staleCounter = await callFunction(
    'allocateReceiptNumber', { billId: billThree.id }, adminToken,
  );
  expectCallableError(staleCounter, 'FAILED_PRECONDITION');
  assert.equal((await billThree.get()).data().receiptNo, undefined);
  await counterRef.set({ last: counterStart + 1 });

  const [firstAttempt, retryAttempt] = await Promise.all([
    callFunction('allocateReceiptNumber', { billId: billOne.id }, adminToken),
    callFunction('allocateReceiptNumber', { billId: billOne.id }, adminToken),
  ]);
  assert.equal(firstAttempt.response.ok, true, JSON.stringify(firstAttempt.body));
  assert.equal(retryAttempt.response.ok, true, JSON.stringify(retryAttempt.body));
  assert.equal(firstAttempt.body.result.receiptNo, retryAttempt.body.result.receiptNo);

  const [second, third] = await Promise.all([
    callFunction('allocateReceiptNumber', { billId: billTwo.id }, adminToken),
    callFunction('allocateReceiptNumber', { billId: billThree.id }, adminToken),
  ]);
  assert.equal(second.response.ok, true, JSON.stringify(second.body));
  assert.equal(third.response.ok, true, JSON.stringify(third.body));
  assert.equal(new Set([
    firstAttempt.body.result.receiptNo,
    second.body.result.receiptNo,
    third.body.result.receiptNo,
  ]).size, 3);
  assert.deepEqual([
    firstAttempt.body.result.receiptNo,
    second.body.result.receiptNo,
    third.body.result.receiptNo,
  ].sort((a, b) => a - b), [counterStart + 2, counterStart + 3, counterStart + 4]);

  const [savedOne, savedTwo, savedThree] = await Promise.all([
    billOne.get(), billTwo.get(), billThree.get(),
  ]);
  assert.equal(savedOne.data().receiptNo, firstAttempt.body.result.receiptNo);
  assert.equal(savedTwo.data().receiptNo, second.body.result.receiptNo);
  assert.equal(savedThree.data().receiptNo, third.body.result.receiptNo);
  for (const saved of [savedOne, savedTwo, savedThree]) {
    assert.equal(saved.data().tenantId, tenantUid);
    assert.equal(saved.data().amount, 1000);
    assert.equal(saved.data().lateFee, 0);
    assert.equal(saved.data().status, 'paid');
  }
  const persistedCounter = (await counterRef.get()).data().last;
  assert.equal(persistedCounter, Math.max(
    counterStart + 1,
    savedOne.data().receiptNo,
    savedTwo.data().receiptNo,
    savedThree.data().receiptNo,
  ));
});

test('scheduled tenant activation respects Manila dates, validates assignments, and is idempotent', async () => {
  const scheduledJob = require('./index').activateScheduledPendingTenants;
  assert.equal(typeof scheduledJob.run, 'function');
  const today = manilaCalendarDate(Date.now());
  const tomorrow = addCalendarDays(today, 1);
  const roomResult = await callFunction('manageRoom', {
    action: 'create', roomNumber: `R-${suffix}-schedule`, capacity: 4,
    monthlyRate: 1500, status: 'available',
  }, adminToken);
  assert.equal(roomResult.response.ok, true, JSON.stringify(roomResult.body));
  const roomId = roomResult.body.result.roomId;
  const due = await callFunction('manageTenant', {
    action: 'create', fullName: 'Scheduled Activation Due',
    loginId: `scheduled-due-${suffix}@example.test`, contactNumber: '',
    roomId, bedNumber: 'A', status: 'pending',
    moveInDate: manilaDateStart(today).toISOString(),
  }, adminToken);
  assert.equal(due.response.ok, true, JSON.stringify(due.body));
  createdAuthUids.add(due.body.result.tenantId);
  const future = await callFunction('manageTenant', {
    action: 'create', fullName: 'Scheduled Activation Future',
    loginId: `scheduled-future-${suffix}@example.test`, contactNumber: '',
    roomId, bedNumber: 'B', status: 'pending',
    moveInDate: manilaDateStart(tomorrow).toISOString(),
  }, adminToken);
  assert.equal(future.response.ok, true, JSON.stringify(future.body));
  createdAuthUids.add(future.body.result.tenantId);
  const invalid = await callFunction('manageTenant', {
    action: 'create', fullName: 'Scheduled Activation Invalid Assignment',
    loginId: `scheduled-invalid-${suffix}@example.test`, contactNumber: '',
    roomId, bedNumber: 'C', status: 'pending',
    moveInDate: manilaDateStart(today).toISOString(),
  }, adminToken);
  assert.equal(invalid.response.ok, true, JSON.stringify(invalid.body));
  createdAuthUids.add(invalid.body.result.tenantId);
  await db.doc(`roomBedAssignments/${roomId}_c`).delete();

  const firstRun = await scheduledJob.run();
  const dueTenant = (await db.doc(`tenants/${due.body.result.tenantId}`).get()).data();
  assert.equal(dueTenant.status, 'active');
  assert.equal(manilaCalendarDate(dueTenant.moveInDate.toDate().getTime()), today);
  assert.equal(manilaCalendarDate(dueTenant.scheduledMoveInDate.toDate().getTime()), today);
  assert.equal(dueTenant.activationSource, 'scheduled_move_in');
  assert.equal((await db.doc(`roomBedAssignments/${roomId}_a`).get()).data().tenantId,
    due.body.result.tenantId);
  assert.equal((await db.doc(`tenants/${future.body.result.tenantId}`).get()).data().status, 'pending');
  assert.equal((await db.doc(`tenants/${invalid.body.result.tenantId}`).get()).data().status, 'pending');
  assert.ok(firstRun.activated >= 1);
  assert.ok(firstRun.failed >= 1);

  const secondRun = await scheduledJob.run();
  const retryTenant = (await db.doc(`tenants/${due.body.result.tenantId}`).get()).data();
  assert.equal(retryTenant.lifecycleEvents.filter((event) => event.type === 'scheduled_activation').length, 1);
  assert.equal(secondRun.activated, 0);
});
