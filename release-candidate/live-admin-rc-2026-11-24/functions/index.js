const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const crypto = require('crypto');
const { isAdminProfile, isEnabledAuthAccount } = require('./authorization');
const {
  resolveTenantLifecycleTransition,
  resolveLegacyTenantStatusRepair,
  hasOfficialMoveInDate,
} = require('./tenant_lifecycle');
const {
  bedLabels,
  canonicalBedLabel,
  hasConflictingBedAssignment,
  reservationConflicts,
  reservationMatchesAssignment,
  reservedBedLabels,
  validateCapacityCoversBeds,
  hasProtectedRoomAssignments,
  hasValidRoomInput,
  reservingTenantStatuses,
  allowedTenantStatuses,
  roomAssignmentStatusError,
} = require('./room_bed_integrity');
const { ensureTenantAuthAccount, hasPassword } = require('./tenant_onboarding');
const {
  billLateFeePaid,
  billRentPaid,
  calculateLateFee,
  outstandingBalance,
  paymentAllocation,
} = require('./billing');
const { billingCycleForDate, isEligibleForCalendarBill } = require('./billing_cycle');
const { nextReceiptNumber } = require('./receipt_counter');
const { isAssignableMaintenanceStatus } = require('./maintenance_status');
const {
  normalizeEmail,
  normalizePhilippineMobile,
  isAllowedGuestMoveInDate,
  guestApplicationDocumentId,
  isKnownOrUnchangedLegacyValue,
} = require('./input_validation');

initializeApp();

/**
 * Called by the admin website (Db.resetTenantPassword).
 * Input:  { tenantId }  (the tenant's Firebase Auth uid)
 * Output: { password }  (a new temporary password)
 * Only a signed-in admin may call it. The tenant must change the password at next sign-in.
 */
exports.resetTenantPassword = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Please sign in first.');
  }
  const db = getFirestore();

  // Only an admin may reset a password.
  const me = await db.doc(`users/${request.auth.uid}`).get();
  if (!me.exists || me.data().role !== 'admin') {
    throw new HttpsError('permission-denied', 'Only the admin can reset passwords.');
  }

  const tenantId = request.data && request.data.tenantId;
  if (typeof tenantId !== 'string' || tenantId.length === 0) {
    throw new HttpsError('invalid-argument', 'tenantId is required.');
  }

  // Only tenant accounts can be reset here (never another admin).
  const target = await db.doc(`users/${tenantId}`).get();
  if (!target.exists || target.data().role !== 'tenant') {
    throw new HttpsError('not-found', 'Tenant not found.');
  }

  // Temporary password, e.g. "Dorm-k7m2xq" (no confusing characters like 0/O or 1/l).
  const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
  let password = 'Dorm-';
  for (const byte of crypto.randomBytes(6)) {
    password += chars[byte % chars.length];
  }

  await getAuth().updateUser(tenantId, { password });
  await target.ref.update({ mustChangePassword: true });

  return { password };
});

/** Admin checks eligibility and creates a retry token before using Firebase Auth's email sender. */
exports.requestTenantOnboardingEmail = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const tenantId = text(request.data?.tenantId, 'Tenant', 150, true);
  const userRef = db.doc(`users/${tenantId}`);
  const tenantRef = db.doc(`tenants/${tenantId}`);
  const [userSnap, tenantSnap] = await Promise.all([userRef.get(), tenantRef.get()]);
  if (!userSnap.exists || userSnap.data().role !== 'tenant' || !tenantSnap.exists) {
    throw new HttpsError('not-found', 'Tenant account was not found.');
  }
  const profile = userSnap.data();
  const tenant = tenantSnap.data();
  if (profile.tenantAccessDisabled === true || tenant.status === 'moved_out') {
    throw new HttpsError('failed-precondition', 'Moved-out tenant accounts cannot be onboarded.');
  }
  const email = String(profile.username || tenant.username || '').trim().toLowerCase();
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email) || email.endsWith('@dormease.app')) {
    throw new HttpsError('failed-precondition', 'This tenant does not have a deliverable email address.');
  }
  if (profile.onboardingStatus === 'complete') return { email, status: 'complete' };

  let authUser;
  try {
    authUser = await getAuth().getUser(tenantId);
  } catch (error) {
    if (error.code === 'auth/user-not-found') {
      throw new HttpsError('failed-precondition', 'The tenant sign-in account is missing.');
    }
    throw new HttpsError('internal', 'Could not verify the tenant sign-in account.');
  }
  if ((authUser.email || '').toLowerCase() !== email) {
    throw new HttpsError('failed-precondition', 'The tenant account email does not match its profile.');
  }
  if (hasPassword(authUser)) {
    const appRef = tenant.applicationId
      ? db.doc(`guestApplications/${tenant.applicationId}`) : null;
    await db.runTransaction(async (tx) => {
      const [currentUser, currentTenant, appSnap] = await Promise.all([
        tx.get(userRef), tx.get(tenantRef), ...(appRef ? [tx.get(appRef)] : []),
      ]);
      if (!currentUser.exists || !currentTenant.exists) {
        throw new HttpsError('not-found', 'Tenant account was not found.');
      }
      if (currentUser.data().tenantAccessDisabled === true ||
          currentTenant.data().status === 'moved_out') {
        throw new HttpsError('failed-precondition', 'Moved-out tenant accounts cannot be onboarded.');
      }
      if (currentUser.data().onboardingStatus === 'complete') return;
      const update = {
        onboardingStatus: 'complete',
        onboardingCompletedAt: FieldValue.serverTimestamp(),
      };
      tx.update(userRef, update);
      tx.update(tenantRef, update);
      if (appRef && appSnap?.exists) tx.update(appRef, update);
    });
    return { email, status: 'complete' };
  }

  const requestId = crypto.randomUUID();
  const appRef = tenant.applicationId
    ? db.doc(`guestApplications/${tenant.applicationId}`) : null;
  const alreadyCompleted = await db.runTransaction(async (tx) => {
    const [currentUser, currentTenant, appSnap] = await Promise.all([
      tx.get(userRef), tx.get(tenantRef), ...(appRef ? [tx.get(appRef)] : []),
    ]);
    if (!currentUser.exists || !currentTenant.exists) {
      throw new HttpsError('not-found', 'Tenant account was not found.');
    }
    if (currentUser.data().tenantAccessDisabled === true ||
        currentTenant.data().status === 'moved_out') {
      throw new HttpsError('failed-precondition', 'Moved-out tenant accounts cannot be onboarded.');
    }
    if (currentUser.data().onboardingStatus === 'complete') return true;
    const update = { onboardingStatus: 'email_requested', onboardingRequestId: requestId };
    tx.update(userRef, update);
    tx.update(tenantRef, update);
    if (appRef && appSnap?.exists) tx.update(appRef, update);
    return false;
  });
  if (alreadyCompleted) return { email, status: 'complete' };
  return { email, requestId, status: 'email_requested' };
});

/** Records only the outcome of the built-in Auth email request; it never provisions an account. */
exports.recordTenantOnboardingEmail = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const tenantId = text(request.data?.tenantId, 'Tenant', 150, true);
  const requestId = text(request.data?.requestId, 'Onboarding request', 80, true);
  const outcome = request.data?.outcome;
  if (!['sent', 'failed'].includes(outcome)) {
    throw new HttpsError('invalid-argument', 'Invalid onboarding email outcome.');
  }
  const userRef = db.doc(`users/${tenantId}`);
  const tenantRef = db.doc(`tenants/${tenantId}`);
  let applicationRef;
  await runAdminTransaction(db, async (tx) => {
    const tenantSnap = await tx.get(tenantRef);
    applicationRef = tenantSnap.exists && tenantSnap.data().applicationId
      ? db.doc(`guestApplications/${tenantSnap.data().applicationId}`) : null;
    const [userSnap, appSnap] = await Promise.all([
      tx.get(userRef), ...(applicationRef ? [tx.get(applicationRef)] : []),
    ]);
    if (!userSnap.exists || userSnap.data().role !== 'tenant' || !tenantSnap.exists) {
      throw new HttpsError('not-found', 'Tenant account was not found.');
    }
    const user = userSnap.data();
    if (user.tenantAccessDisabled === true || tenantSnap.data().status === 'moved_out') {
      throw new HttpsError('failed-precondition', 'Moved-out tenant accounts cannot be onboarded.');
    }
    if (user.onboardingStatus === 'complete') return;
    if (user.onboardingRequestId !== requestId) {
      throw new HttpsError('aborted', 'A newer onboarding email request exists. Refresh and retry.');
    }
    const status = outcome === 'sent' ? 'email_sent' : 'email_failed';
    const update = outcome === 'sent'
      ? { onboardingStatus: status, onboardingEmailSentAt: FieldValue.serverTimestamp() }
      : { onboardingStatus: status };
    tx.update(userRef, update);
    tx.update(tenantRef, update);
    if (applicationRef && appSnap?.exists) tx.update(applicationRef, update);
  }, 'Could not save the onboarding email status. Please retry.');
  return { status: outcome === 'sent' ? 'email_sent' : 'email_failed' };
});

/** Called after a tenant successfully signs in; client writes cannot mark setup complete. */
exports.completeTenantOnboarding = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = getFirestore();
  const uid = request.auth.uid;
  const userRef = db.doc(`users/${uid}`);
  const tenantRef = db.doc(`tenants/${uid}`);
  await runAdminTransaction(db, async (tx) => {
    const tenantSnap = await tx.get(tenantRef);
    const applicationRef = tenantSnap.exists && tenantSnap.data().applicationId
      ? db.doc(`guestApplications/${tenantSnap.data().applicationId}`) : null;
    const [userSnap, appSnap] = await Promise.all([
      tx.get(userRef), ...(applicationRef ? [tx.get(applicationRef)] : []),
    ]);
    if (!userSnap.exists || userSnap.data().role !== 'tenant' || !tenantSnap.exists) {
      throw new HttpsError('permission-denied', 'A tenant account is required.');
    }
    if (userSnap.data().tenantAccessDisabled === true || tenantSnap.data().status === 'moved_out') {
      throw new HttpsError('permission-denied', 'This tenant account is no longer active.');
    }
    if (userSnap.data().onboardingStatus === 'complete') return;
    const update = {
      onboardingStatus: 'complete',
      onboardingCompletedAt: FieldValue.serverTimestamp(),
    };
    tx.update(userRef, update);
    tx.update(tenantRef, update);
    if (applicationRef && appSnap?.exists) tx.update(applicationRef, update);
  }, 'Could not complete tenant onboarding. Please try again.');
  return { status: 'complete' };
});

/** Admin-only tenant lifecycle transitions. Bed and lifecycle writes are atomic. */
exports.transitionTenantLifecycle = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Please sign in first.');
  }
  const db = await requireAdmin(request.auth.uid);
  const tenantId = request.data && request.data.tenantId;
  const action = request.data && request.data.action;
  if (typeof tenantId !== 'string' || !tenantId.trim()) {
    throw new HttpsError('invalid-argument', 'tenantId is required.');
  }
  if (!['activate', 'temporary_away', 'return_to_active', 'move_out'].includes(action)) {
    throw new HttpsError('invalid-argument', 'Unsupported tenant lifecycle action.');
  }

  const tenantRef = db.doc(`tenants/${tenantId}`);
  const userRef = db.doc(`users/${tenantId}`);
  return runAdminTransaction(db, async (tx) => {
    const [tenantSnap, userSnap] = await Promise.all([
      tx.get(tenantRef),
      tx.get(userRef),
    ]);
    if (!tenantSnap.exists || !userSnap.exists || userSnap.data().role !== 'tenant') {
      throw new HttpsError('not-found', 'Tenant account was not found.');
    }
    const tenant = tenantSnap.data();
    let lifecycleTransition;
    try {
      lifecycleTransition = resolveTenantLifecycleTransition(tenant.status, action);
    } catch (error) {
      const code = /Unsupported/.test(error.message) ? 'invalid-argument' : 'failed-precondition';
      throw new HttpsError(code, error.message);
    }
    if (lifecycleTransition.idempotent) {
      return { status: lifecycleTransition.status };
    }
    if (lifecycleTransition.status === 'active' &&
        !hasOfficialMoveInDate(tenant.moveInDate)) {
      throw new HttpsError(
        'failed-precondition',
        'Record the official move-in date before making this tenant Active.',
      );
    }

    const roomId = tenant.roomId;
    const bedNumber = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim() : '';
    if (!roomId || !bedNumber) {
      throw new HttpsError('failed-precondition', 'Tenant has no valid room and bed assignment.');
    }
    const roomRef = db.doc(`rooms/${roomId}`);
    const bedRef = db.doc(`roomBedAssignments/${roomId}_${bedNumber.toLowerCase()}`);
    const [roomSnap, bedSnap, assignedTenants] = await Promise.all([
      tx.get(roomRef),
      tx.get(bedRef),
      tx.get(db.collection('tenants').where('roomId', '==', roomId)),
    ]);
    if (!roomSnap.exists) {
      throw new HttpsError('failed-precondition', 'The assigned room no longer exists.');
    }
    const room = roomSnap.data();
    const validBed = bedLabels(Number.isInteger(room.capacity) ? room.capacity : 0)
      .some((label) => label.toLowerCase() === bedNumber.toLowerCase());
    if ((room.status !== 'available' && room.status !== 'maintenance') ||
        !validBed || tenant.roomNumber !== room.roomNumber) {
      throw new HttpsError('failed-precondition', 'Tenant room/bed assignment is inconsistent.');
    }
    if (!reservationMatchesAssignment(bedSnap.exists ? bedSnap.data() : null, {
      tenantId,
      roomId,
      bedNumber,
    })) {
      throw new HttpsError(
        'failed-precondition',
        'The tenant reservation is missing or belongs to another tenant. Resolve it before continuing.',
      );
    }
    if (hasConflictingBedAssignment({
      tenants: assignedTenants.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
      roomId,
      bedNumber,
      tenantId,
    })) {
      throw new HttpsError(
        'failed-precondition',
        'Another tenant record claims this bed. Resolve the assignment conflict before continuing.',
      );
    }

    const nextStatus = lifecycleTransition.status;
    const event = { type: action, occurredAt: Timestamp.now() };
    const tenantUpdate = {
      status: nextStatus,
      lifecycleEvents: FieldValue.arrayUnion(event),
    };
    if (action === 'move_out') {
      const reservationsSnap = await tx.get(
        db.collection('roomBedAssignments').where('tenantId', '==', tenantId),
      );
      const reservationDocs = reservationsSnap.docs;
      const additionalRoomIds = [...new Set(reservationDocs
        .map((doc) => doc.data().roomId)
        .filter((id) => typeof id === 'string' && id && id !== roomId))];
      if (reservationDocs.length + additionalRoomIds.length + 3 > 500) {
        throw new HttpsError(
          'resource-exhausted',
          'This tenant has too many bed reservations for a safe move-out. Contact an administrator.',
        );
      }
      const additionalRoomRefs = additionalRoomIds.map((id) => db.doc(`rooms/${id}`));
      const additionalRoomSnaps = await Promise.all(
        additionalRoomRefs.map((ref) => tx.get(ref)),
      );
      tenantUpdate.movedOutAt = FieldValue.serverTimestamp();
      tenantUpdate.movedOutBy = request.auth.uid;
      for (const reservation of reservationDocs) tx.delete(reservation.ref);
      tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
      for (let i = 0; i < additionalRoomRefs.length; i++) {
        if (additionalRoomSnaps[i].exists) {
          tx.update(additionalRoomRefs[i], {
            assignmentVersion: FieldValue.increment(1),
          });
        }
      }
    }
    tx.update(tenantRef, tenantUpdate);
    tx.update(userRef, { tenantAccessDisabled: action === 'move_out' });
    return { status: nextStatus };
  }, 'Could not update the tenant lifecycle. Please retry.');
});

/** Admin-only, explicit repair for malformed legacy lifecycle values. */
exports.repairLegacyTenantStatus = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['tenantId', 'targetStatus'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Tenant status repair data is invalid.');
  }
  const tenantId = text(data.tenantId, 'Tenant', 150, true);
  const targetStatus = data.targetStatus;
  if (!['pending', 'active'].includes(targetStatus)) {
    throw new HttpsError('invalid-argument', 'Choose Pending or Active explicitly.');
  }
  const tenantRef = db.doc(`tenants/${tenantId}`);
  const userRef = db.doc(`users/${tenantId}`);
  return runAdminTransaction(db, async (tx) => {
    const [tenantSnap, userSnap] = await Promise.all([tx.get(tenantRef), tx.get(userRef)]);
    if (!tenantSnap.exists || !userSnap.exists || userSnap.data().role !== 'tenant') {
      throw new HttpsError('not-found', 'Tenant account was not found.');
    }
    const tenant = tenantSnap.data();
    let repairedStatus;
    try {
      repairedStatus = resolveLegacyTenantStatusRepair(tenant.status, targetStatus);
    } catch (error) {
      throw new HttpsError('failed-precondition', error.message);
    }
    if (repairedStatus === 'active' && !hasOfficialMoveInDate(tenant.moveInDate)) {
      throw new HttpsError('failed-precondition', 'An official move-in date is required to mark this tenant Active.');
    }
    if (userSnap.data().tenantAccessDisabled === true) {
      throw new HttpsError('failed-precondition', 'This tenant account is disabled. Resolve its access state before repairing the lifecycle status.');
    }
    const roomId = typeof tenant.roomId === 'string' ? tenant.roomId : '';
    const bedNumber = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim() : '';
    if (!roomId || !bedNumber) {
      throw new HttpsError('failed-precondition', 'A valid room and bed assignment is required before repairing this status.');
    }
    const roomRef = db.doc(`rooms/${roomId}`);
    const roomSnap = await tx.get(roomRef);
    if (!roomSnap.exists) throw new HttpsError('failed-precondition', 'The assigned room no longer exists.');
    const room = roomSnap.data();
    const canonicalBed = canonicalBedLabel(room.capacity, bedNumber);
    if (!canonicalBed || tenant.roomNumber !== room.roomNumber ||
        roomAssignmentStatusError(room.status, true)) {
      throw new HttpsError('failed-precondition', 'Tenant room/bed assignment needs review before status repair.');
    }
    const bedRef = bedAssignmentRef(db, roomId, canonicalBed);
    const [bedSnap, occupants] = await Promise.all([
      tx.get(bedRef),
      tx.get(db.collection('tenants').where('roomId', '==', roomId)),
    ]);
    if (!reservationMatchesAssignment(bedSnap.exists ? bedSnap.data() : null, {
      tenantId, roomId, bedNumber: canonicalBed,
    })) {
      throw new HttpsError('failed-precondition', 'The assigned bed reservation is missing or belongs to another tenant.');
    }
    if (hasConflictingBedAssignment({
      tenants: occupants.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
      roomId, bedNumber: canonicalBed, tenantId,
    })) {
      throw new HttpsError('failed-precondition', 'Another tenant claims this bed. Resolve the assignment conflict first.');
    }
    if (tenant.lifecycleEvents != null && !Array.isArray(tenant.lifecycleEvents)) {
      throw new HttpsError('failed-precondition', 'The tenant lifecycle history needs review before status repair.');
    }
    tx.update(tenantRef, {
      status: repairedStatus,
      lifecycleEvents: FieldValue.arrayUnion({
        type: 'admin_status_repair',
        fromStatus: typeof tenant.status === 'string' ? tenant.status : null,
        toStatus: repairedStatus,
        occurredAt: Timestamp.now(),
        actorUid: request.auth.uid,
      }),
    });
    return { status: repairedStatus };
  }, 'Could not repair tenant status. Please retry.');
});

const guestApplicationFields = new Set([
  'fullName',
  'email',
  'contactNumber',
  'address',
  'emergencyName',
  'emergencyRelationship',
  'emergencyNumber',
]);
const relationships = new Set([
  '', 'Mother', 'Father', 'Guardian', 'Sibling', 'Spouse', 'Relative', 'Friend', 'Other',
]);

function text(value, field, max, required = false) {
  if (value === undefined || value === null) {
    if (required) throw new HttpsError('invalid-argument', `${field} is required.`);
    return '';
  }
  if (typeof value !== 'string') {
    throw new HttpsError('invalid-argument', `${field} must be text.`);
  }
  const result = value.trim();
  if (required && result.length === 0) {
    throw new HttpsError('invalid-argument', `${field} is required.`);
  }
  if (result.length > max) {
    throw new HttpsError('invalid-argument', `${field} is too long.`);
  }
  return result;
}

function applicationPayload(data) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new HttpsError('invalid-argument', 'Application data is required.');
  }
  for (const key of Object.keys(data)) {
    if (!guestApplicationFields.has(key)) {
      throw new HttpsError('invalid-argument', 'Unexpected application field.');
    }
  }
  const fullName = text(data.fullName, 'Full name', 120, true);
  if (fullName.length < 2) {
    throw new HttpsError('invalid-argument', 'Enter a valid full name.');
  }
  const email = normalizeEmail(text(data.email, 'Email', 254, true));
  if (!email) {
    throw new HttpsError('invalid-argument', 'Enter a valid email address.');
  }
  const contactNumber = normalizePhilippineMobile(text(data.contactNumber, 'Contact number', 32, true));
  if (!contactNumber) throw new HttpsError('invalid-argument', 'Enter a valid Philippine mobile number.');
  const address = text(data.address, 'Address', 500);
  const emergencyName = text(data.emergencyName, 'Emergency contact name', 120);
  const emergencyRelationship = text(data.emergencyRelationship, 'Emergency relationship', 32);
  const emergencyNumber = text(data.emergencyNumber, 'Emergency contact number', 32);
  if (!relationships.has(emergencyRelationship)) {
    throw new HttpsError('invalid-argument', 'Choose a valid emergency relationship.');
  }
  const hasEmergencyDetails = emergencyName || emergencyRelationship || emergencyNumber;
  if (hasEmergencyDetails && (!emergencyName || !emergencyRelationship || !emergencyNumber)) {
    throw new HttpsError('invalid-argument', 'Complete the emergency contact name, relationship, and number.');
  }
  const normalizedEmergencyNumber = emergencyNumber ? normalizePhilippineMobile(emergencyNumber) : '';
  if (emergencyNumber && !normalizedEmergencyNumber) {
    throw new HttpsError('invalid-argument', 'Enter a valid Philippine emergency contact number.');
  }
  return {
    fullName,
    email,
    contactNumber,
    address,
    emergencyName,
    emergencyRelationship,
    emergencyNumber: normalizedEmergencyNumber,
  };
}

async function requireAdmin(uid) {
  const db = getFirestore();
  const profile = await db.doc(`users/${uid}`).get();
  if (!profile.exists || !isAdminProfile(profile.data())) {
    throw new HttpsError('permission-denied', 'Only an administrator may do this.');
  }
  return db;
}

async function requireActiveStaff(uid) {
  const db = getFirestore();
  const profileSnap = await db.doc(`users/${uid}`).get();
  const profile = profileSnap.data();
  const staffId = profile?.staffId;
  if (!profileSnap.exists || profile.role !== 'staff' || typeof staffId !== 'string' || !staffId) {
    throw new HttpsError('permission-denied', 'An active linked Staff account is required.');
  }
  const staffSnap = await db.doc(`staff/${staffId}`).get();
  if (!staffSnap.exists || staffSnap.data().status !== 'active' || staffSnap.data().authUid !== uid) {
    throw new HttpsError('permission-denied', 'This Staff account is inactive or not linked.');
  }
  let authUser;
  try {
    authUser = await getAuth().getUser(uid);
  } catch (error) {
    if (error.code === 'auth/user-not-found') {
      throw new HttpsError('permission-denied', 'This Staff sign-in account is unavailable.');
    }
    throw new HttpsError('unavailable', 'Could not verify this Staff sign-in account.');
  }
  if (!isEnabledAuthAccount(authUser)) {
    throw new HttpsError('permission-denied', 'This Staff sign-in account is disabled.');
  }
  return { db, staffId, staffRef: staffSnap.ref };
}

/** Admin-only assignment verifies the current Staff identity before changing a job. */
exports.assignMaintenance = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['jobId', 'staffId'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Maintenance assignment data is invalid.');
  }
  const jobId = text(data.jobId, 'Maintenance job', 150, true);
  const staffId = text(data.staffId, 'Staff', 150, true);
  const jobRef = db.doc(`maintenance/${jobId}`);
  const staffRef = db.doc(`staff/${staffId}`);
  const initialStaff = await staffRef.get();
  if (!initialStaff.exists) throw new HttpsError('not-found', 'Staff record not found.');
  const initial = initialStaff.data();
  if (initial.status !== 'active' || initial.deletionState === 'pending' ||
      typeof initial.authUid !== 'string' || !initial.authUid) {
    throw new HttpsError('failed-precondition', 'Only active Staff with a linked sign-in account can receive work.');
  }
  let authUser;
  try {
    authUser = await getAuth().getUser(initial.authUid);
  } catch (error) {
    if (error.code === 'auth/user-not-found') {
      throw new HttpsError('failed-precondition', 'The linked Staff sign-in account no longer exists.');
    }
    throw new HttpsError('unavailable', 'Could not verify the linked Staff sign-in account.');
  }
  if (!isEnabledAuthAccount(authUser)) {
    throw new HttpsError('failed-precondition', 'The linked Staff sign-in account is disabled.');
  }

  return db.runTransaction(async (tx) => {
    const [jobSnap, staffSnap] = await Promise.all([tx.get(jobRef), tx.get(staffRef)]);
    if (!jobSnap.exists) throw new HttpsError('not-found', 'Maintenance job not found.');
    if (!staffSnap.exists) throw new HttpsError('not-found', 'Staff record not found.');
    const staff = staffSnap.data();
    if (staff.status !== 'active' || staff.deletionState === 'pending' ||
        staff.authUid !== initial.authUid) {
      throw new HttpsError('failed-precondition', 'Staff eligibility changed. Reload and choose an active linked account.');
    }
    const userRef = db.doc(`users/${staff.authUid}`);
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists || userSnap.data().role !== 'staff' ||
        userSnap.data().staffId !== staffId) {
      throw new HttpsError('failed-precondition', 'The Staff sign-in profile is missing or linked to another Staff record.');
    }
    const job = jobSnap.data();
    if (!isAssignableMaintenanceStatus(job.status)) {
      throw new HttpsError('failed-precondition', 'This job cannot be assigned in its current status.');
    }
    if (job.assignedTo === staffId && job.status === 'assigned') {
      return { status: 'assigned', alreadyAssigned: true };
    }
    tx.update(jobRef, {
      assignedTo: staffId,
      assignedName: staff.fullName,
      assignedAt: FieldValue.serverTimestamp(),
      status: 'assigned',
    });
    return { status: 'assigned', alreadyAssigned: false };
  });
});

/** Link an existing Auth account to an Admin-managed staff record. */
exports.linkStaffAccount = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const staffId = text(request.data?.staffId, 'Staff', 150, true);
  const email = normalizeEmail(text(request.data?.email, 'Email', 254, true));
  if (!email) {
    throw new HttpsError('invalid-argument', 'Enter a valid Staff account email.');
  }
  const staffRef = db.doc(`staff/${staffId}`);
  const staffSnap = await staffRef.get();
  if (!staffSnap.exists) throw new HttpsError('not-found', 'Staff record not found.');
  if (staffSnap.data().status !== 'active') {
    throw new HttpsError('failed-precondition', 'Activate this Staff profile before linking a sign-in account.');
  }
  let authUser;
  try {
    authUser = await getAuth().getUserByEmail(email);
  } catch (error) {
    if (error.code === 'auth/user-not-found') {
      throw new HttpsError('not-found', 'Create the Staff sign-in account before linking it.');
    }
    throw new HttpsError('internal', 'Could not verify the Staff sign-in account.');
  }
  if (!isEnabledAuthAccount(authUser)) {
    throw new HttpsError(
      'failed-precondition',
      'This Firebase account is disabled. Enable it or choose another account before linking.',
    );
  }
  const uid = authUser.uid;
  const userRef = db.doc(`users/${uid}`);
  await db.runTransaction(async (tx) => {
    const [currentStaff, currentUser] = await Promise.all([tx.get(staffRef), tx.get(userRef)]);
    if (!currentStaff.exists) throw new HttpsError('not-found', 'Staff record not found.');
    if (currentStaff.data().status !== 'active') {
      throw new HttpsError('failed-precondition', 'Activate this Staff profile before linking a sign-in account.');
    }
    if (currentStaff.data().deletionState === 'pending') {
      throw new HttpsError('failed-precondition', 'This Staff account is being deleted. Retry deletion instead of editing or linking it.');
    }
    const existing = currentUser.exists ? currentUser.data() : null;
    if (existing && existing.role !== 'staff') {
      throw new HttpsError('already-exists', 'This account is already assigned another DormEase role.');
    }
    if (existing?.staffId && existing.staffId !== staffId) {
      throw new HttpsError('already-exists', 'This account is already linked to another Staff record.');
    }
    if (currentStaff.data().authUid && currentStaff.data().authUid !== uid) {
      throw new HttpsError('already-exists', 'This Staff record is already linked to another account.');
    }
    tx.set(userRef, {
      username: email,
      fullName: currentStaff.data().fullName,
      role: 'staff',
      staffId,
      mustChangePassword: existing?.mustChangePassword === true,
      onboardingStatus: 'complete',
    }, { merge: true });
    tx.update(staffRef, { authUid: uid, accountEmail: email });
  });
  return { staffId, uid, email };
});

/** Admin creates a Staff profile without direct client Firestore writes. */
exports.createStaffProfile = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  if (Object.keys(request.data || {}).some((key) =>
    !['fullName', 'position', 'phone', 'hiredDate'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Staff profile data is invalid.');
  }
  const fullName = text(request.data?.fullName, 'Full name', 120, true);
  const position = text(request.data?.position, 'Position', 80, true);
  const phone = normalizePhilippineMobile(text(request.data?.phone, 'Contact number', 32, true));
  if (fullName.length < 2) throw new HttpsError('invalid-argument', 'Enter a valid full name.');
  if (!phone) throw new HttpsError('invalid-argument', 'Enter a valid Philippine mobile number.');
  const hiredDate = new Date(text(request.data?.hiredDate, 'Hire date', 64, true));
  if (!Number.isFinite(hiredDate.getTime())) throw new HttpsError('invalid-argument', 'Enter a valid Staff hire date.');
  const staffRef = db.collection('staff').doc();
  await staffRef.create({
    fullName, position, phone, status: 'active', hiredDate,
    createdAt: FieldValue.serverTimestamp(),
  });
  return { staffId: staffRef.id };
});

/** Creates a passwordless Auth identity and links it to an existing Staff profile. */
exports.provisionStaffAccount = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  if (Object.keys(request.data || {}).some((key) => !['staffId', 'email'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Staff account data is invalid.');
  }
  const staffId = text(request.data?.staffId, 'Staff', 150, true);
  const email = normalizeEmail(text(request.data?.email, 'Email', 254, true));
  if (!email) throw new HttpsError('invalid-argument', 'Enter a valid Staff account email.');
  const staffRef = db.doc(`staff/${staffId}`);
  const staffSnap = await staffRef.get();
  if (!staffSnap.exists) throw new HttpsError('not-found', 'Staff record not found.');
  if (staffSnap.data().status !== 'active' || staffSnap.data().deletionState === 'pending') {
    throw new HttpsError('failed-precondition', 'Only active Staff profiles can receive a sign-in account.');
  }
  if (staffSnap.data().authUid) throw new HttpsError('already-exists', 'This Staff profile already has a linked sign-in account.');
  let authUser;
  try {
    authUser = await getAuth().createUser({ email, displayName: staffSnap.data().fullName });
  } catch (error) {
    if (error.code === 'auth/email-already-exists') {
      throw new HttpsError('already-exists', 'An account already uses this email. Choose Link existing account instead.');
    }
    throw new HttpsError('internal', 'Could not create the Staff sign-in account.');
  }
  const userRef = db.doc(`users/${authUser.uid}`);
  try {
    await db.runTransaction(async (tx) => {
      const [currentStaff, currentUser] = await Promise.all([tx.get(staffRef), tx.get(userRef)]);
      if (!currentStaff.exists || currentStaff.data().status !== 'active' || currentStaff.data().authUid) {
        throw new HttpsError('failed-precondition', 'Staff profile changed before account linking.');
      }
      if (currentUser.exists) throw new HttpsError('already-exists', 'This account already has a DormEase profile.');
      tx.create(userRef, {
        username: email, fullName: currentStaff.data().fullName,
        role: 'staff', staffId, onboardingStatus: 'pending',
      });
      tx.update(staffRef, { authUid: authUser.uid, accountEmail: email });
    });
  } catch (error) {
    try {
      await getAuth().deleteUser(authUser.uid);
    } catch (cleanupError) {
      console.error('Staff account compensation failed; retry cleanup for uid', authUser.uid, cleanupError);
    }
    if (error instanceof HttpsError) throw error;
    throw new HttpsError('internal', 'Could not link the new Staff account; retry after checking its status.');
  }
  return { staffId, uid: authUser.uid, email };
});

exports.updateStaffProfile = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const staffId = text(request.data?.staffId, 'Staff', 150, true);
  const fullName = text(request.data?.fullName, 'Full name', 120, true);
  const position = text(request.data?.position, 'Position', 80, true);
  const phoneInput = text(request.data?.phone, 'Contact number', 40, true);
  const phone = normalizePhilippineMobile(phoneInput);
  if (!phone) throw new HttpsError('invalid-argument', 'Enter a valid Philippine mobile number.');
  const status = text(request.data?.status, 'Status', 16, true);
  if (!['active', 'inactive'].includes(status)) {
    throw new HttpsError('invalid-argument', 'Staff status must be active or inactive.');
  }
  const hasHiredDate = request.data?.hiredDate !== undefined &&
    request.data?.hiredDate !== null;
  const hiredDate = hasHiredDate
    ? new Date(text(request.data.hiredDate, 'Hire date', 64, true))
    : null;
  if (fullName.length < 2) throw new HttpsError('invalid-argument', 'Enter a valid full name.');
  if (hiredDate && Number.isNaN(hiredDate.getTime())) {
    throw new HttpsError('invalid-argument', 'Enter a valid Staff hire date.');
  }

  const staffRef = db.doc(`staff/${staffId}`);
  const assignedQuery = db.collection('maintenance').where('assignedTo', '==', staffId);
  return db.runTransaction(async (tx) => {
    const [staffSnap, assignedJobs] = await Promise.all([
      tx.get(staffRef),
      tx.get(assignedQuery),
    ]);
    if (!staffSnap.exists) throw new HttpsError('not-found', 'Staff record not found.');
    const staff = staffSnap.data();
    if (staff.deletionState === 'pending') {
      throw new HttpsError('failed-precondition', 'This Staff account is being deleted. Retry deletion instead of editing it.');
    }

    const openJobs = assignedJobs.docs.filter((doc) => doc.data().status !== 'resolved');
    if (staff.status === 'active' && status === 'inactive' && openJobs.length > 0) {
      throw new HttpsError(
        'failed-precondition',
        `Reassign or resolve ${openJobs.length} open job${openJobs.length === 1 ? '' : 's'} before deactivating this Staff member.`,
      );
    }
    if (staff.fullName !== fullName && assignedJobs.size > 499) {
      throw new HttpsError(
        'resource-exhausted',
        'This Staff member has too many assigned history records to rename safely in one operation.',
      );
    }

    const staffUpdate = {
      fullName,
      position,
      phone,
      status,
    };
    if (hiredDate) staffUpdate.hiredDate = hiredDate;
    tx.update(staffRef, staffUpdate);
    if (staff.fullName !== fullName) {
      for (const job of assignedJobs.docs) {
        tx.update(job.ref, { assignedName: fullName });
      }
    }
    return { staffId, status };
  });
});

exports.deleteStaffAccount = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const staffId = text(request.data?.staffId, 'Staff', 150, true);
  const staffRef = db.doc(`staff/${staffId}`);
  const assignedQuery = db.collection('maintenance').where('assignedTo', '==', staffId);

  // Mark the record inactive first. The tombstone is durable across Auth and
  // Firestore failures, so a later Admin retry can safely resume cleanup.
  const preparation = await db.runTransaction(async (tx) => {
    const staffSnap = await tx.get(staffRef);
    if (!staffSnap.exists) return { exists: false, authUid: null };
    const staff = staffSnap.data();
    const authUid = staff.deletionState === 'pending'
      ? (staff.deletionAuthUid || null)
      : (staff.authUid || null);
    const userRef = authUid ? db.doc(`users/${authUid}`) : null;
    const [assignedJobs, userSnap] = await Promise.all([
      tx.get(assignedQuery),
      userRef ? tx.get(userRef) : Promise.resolve(null),
    ]);
    const openJobs = assignedJobs.docs.filter((doc) => doc.data().status !== 'resolved');
    if (openJobs.length > 0) {
      throw new HttpsError(
        'failed-precondition',
        `Reassign or resolve ${openJobs.length} open job${openJobs.length === 1 ? '' : 's'} before deleting this Staff account.`,
      );
    }
    if (userSnap?.exists) {
      const profile = userSnap.data();
      if (profile.role !== 'staff' || profile.staffId !== staffId) {
        throw new HttpsError('failed-precondition', 'The linked account no longer matches this Staff record. Resolve the account link before deleting.');
      }
    }
    if (staff.deletionState !== 'pending') {
      tx.update(staffRef, {
        status: 'inactive',
        deletionState: 'pending',
        deletionAuthUid: authUid,
        deletionRequestedAt: FieldValue.serverTimestamp(),
      });
    }
    return { exists: true, authUid };
  });
  if (!preparation.exists) return { deleted: false, alreadyDeleted: true };

  if (preparation.authUid) {
    try {
      await getAuth().deleteUser(preparation.authUid);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') {
        throw new HttpsError('unavailable', 'Staff deletion is pending. Retry the Delete action to continue cleanup.');
      }
    }
  }

  await db.runTransaction(async (tx) => {
    const [staffSnap, assignedJobs] = await Promise.all([
      tx.get(staffRef),
      tx.get(assignedQuery),
    ]);
    if (!staffSnap.exists) return;
    const staff = staffSnap.data();
    if (staff.deletionState !== 'pending' ||
        (staff.deletionAuthUid || null) !== preparation.authUid) {
      throw new HttpsError('aborted', 'The Staff deletion state changed. Retry the Delete action.');
    }
    const openJobs = assignedJobs.docs.filter((doc) => doc.data().status !== 'resolved');
    if (openJobs.length > 0) {
      throw new HttpsError('failed-precondition', 'Open work was assigned during deletion. Reassign or resolve it, then retry Delete.');
    }
    if (preparation.authUid) {
      const userRef = db.doc(`users/${preparation.authUid}`);
      const userSnap = await tx.get(userRef);
      if (userSnap.exists) {
        const profile = userSnap.data();
        if (profile.role !== 'staff' || profile.staffId !== staffId) {
          throw new HttpsError('failed-precondition', 'The linked Staff profile changed. Resolve it before retrying deletion.');
        }
        tx.delete(userRef);
      }
    }
    tx.delete(staffRef);
  });
  return { deleted: true, alreadyDeleted: false };
});

exports.startAssignedMaintenance = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const { db, staffId, staffRef } = await requireActiveStaff(request.auth.uid);
  const jobId = text(request.data?.jobId, 'Maintenance job', 150, true);
  const jobRef = db.doc(`maintenance/${jobId}`);
  return db.runTransaction(async (tx) => {
    const [snap, staffSnap] = await Promise.all([tx.get(jobRef), tx.get(staffRef)]);
    if (!staffSnap.exists || staffSnap.data().status !== 'active' || staffSnap.data().authUid !== request.auth.uid) {
      throw new HttpsError('permission-denied', 'This Staff account is inactive or no longer linked.');
    }
    if (!snap.exists) throw new HttpsError('not-found', 'Maintenance job not found.');
    const job = snap.data();
    if (job.assignedTo !== staffId) throw new HttpsError('permission-denied', 'This job is assigned to another Staff member.');
    if (job.status === 'in_progress') return { status: 'in_progress', alreadyStarted: true };
    if (!['assigned', 'correction_requested'].includes(job.status)) {
      throw new HttpsError('failed-precondition', 'This job cannot be started in its current status.');
    }
    tx.update(jobRef, {
      status: 'in_progress',
      workStartedAt: FieldValue.serverTimestamp(),
      adminFeedback: FieldValue.delete(),
    });
    return { status: 'in_progress', alreadyStarted: false };
  });
});

exports.submitMaintenanceCompletion = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const { db, staffId, staffRef } = await requireActiveStaff(request.auth.uid);
  const jobId = text(request.data?.jobId, 'Maintenance job', 150, true);
  const notes = text(request.data?.notes, 'Completion notes', 3000, true);
  const photoUrl = text(request.data?.photoUrl, 'Proof photo URL', 2048, true);
  if (!/^https:\/\/res[.]cloudinary[.]com\/.+/.test(photoUrl)) {
    throw new HttpsError('invalid-argument', 'Upload a valid work proof photo.');
  }
  const jobRef = db.doc(`maintenance/${jobId}`);
  return db.runTransaction(async (tx) => {
    const [snap, staffSnap] = await Promise.all([tx.get(jobRef), tx.get(staffRef)]);
    if (!staffSnap.exists || staffSnap.data().status !== 'active' || staffSnap.data().authUid !== request.auth.uid) {
      throw new HttpsError('permission-denied', 'This Staff account is inactive or no longer linked.');
    }
    if (!snap.exists) throw new HttpsError('not-found', 'Maintenance job not found.');
    const job = snap.data();
    if (job.assignedTo !== staffId) throw new HttpsError('permission-denied', 'This job is assigned to another Staff member.');
    if (!['in_progress', 'correction_requested'].includes(job.status)) {
      throw new HttpsError('failed-precondition', 'Start the assigned job before submitting completed work.');
    }
    tx.update(jobRef, {
      status: 'pending_admin_verification',
      completionNotes: notes,
      completionPhotoUrl: photoUrl,
      completionSubmittedBy: request.auth.uid,
      completionSubmittedAt: FieldValue.serverTimestamp(),
      adminFeedback: FieldValue.delete(),
    });
    return { status: 'pending_admin_verification' };
  });
});

exports.reviewMaintenanceCompletion = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const jobId = text(request.data?.jobId, 'Maintenance job', 150, true);
  const decision = request.data?.decision;
  const feedback = text(request.data?.feedback, 'Correction feedback', 2000);
  if (!['approve', 'request_correction'].includes(decision)) {
    throw new HttpsError('invalid-argument', 'Choose approve or request correction.');
  }
  if (decision === 'request_correction' && !feedback) {
    throw new HttpsError('invalid-argument', 'Explain what needs correction.');
  }
  const jobRef = db.doc(`maintenance/${jobId}`);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(jobRef);
    if (!snap.exists) throw new HttpsError('not-found', 'Maintenance job not found.');
    const job = snap.data();
    if (job.status !== 'pending_admin_verification' || !job.completionPhotoUrl || !job.completionNotes) {
      throw new HttpsError('failed-precondition', 'This job has no complete Staff submission to review.');
    }
    const approved = decision === 'approve';
    tx.update(jobRef, {
      status: approved ? 'resolved' : 'correction_requested',
      adminFeedback: approved ? null : feedback,
      reviewedBy: request.auth.uid,
      reviewedAt: FieldValue.serverTimestamp(),
      ...(approved ? {
        verifiedBy: request.auth.uid,
        verifiedAt: FieldValue.serverTimestamp(),
        resolvedAt: FieldValue.serverTimestamp(),
      } : {}),
    });
    return { status: approved ? 'resolved' : 'correction_requested' };
  });
});

/** Admin creates an internal or tenant-reported work order with optional verified assignment. */
exports.createAdminWorkOrder = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  const allowed = new Set([
    'roomId', 'tenantId', 'category', 'priority', 'description', 'photoUrl', 'staffId',
  ]);
  if (Object.keys(data).some((key) => !allowed.has(key))) {
    throw new HttpsError('invalid-argument', 'Work order data is invalid.');
  }
  const roomId = text(data.roomId, 'Room', 150, true);
  const tenantId = data.tenantId == null || data.tenantId === ''
    ? null : text(data.tenantId, 'Tenant', 150, true);
  const category = text(data.category, 'Category', 32, true);
  if (!['Plumbing', 'Electrical', 'Furniture', 'Cleaning'].includes(category)) {
    throw new HttpsError('invalid-argument', 'Choose a valid maintenance category.');
  }
  const priority = text(data.priority, 'Priority', 16, true);
  if (!['routine', 'urgent'].includes(priority)) {
    throw new HttpsError('invalid-argument', 'Choose routine or urgent priority.');
  }
  const description = text(data.description, 'Description', 5000, true);
  const photoUrl = text(data.photoUrl, 'Photo URL', 2048);
  if (photoUrl && !/^https:\/\/res[.]cloudinary[.]com\/.+/.test(photoUrl)) {
    throw new HttpsError('invalid-argument', 'Upload a valid work order photo.');
  }
  const staffId = data.staffId == null || data.staffId === ''
    ? null : text(data.staffId, 'Staff', 150, true);
  const roomRef = db.doc(`rooms/${roomId}`);
  const adminRef = db.doc(`users/${request.auth.uid}`);
  const tenantRef = tenantId ? db.doc(`tenants/${tenantId}`) : null;
  const staffRef = staffId ? db.doc(`staff/${staffId}`) : null;

  let expectedStaffUid = null;
  if (staffRef) {
    const initialStaff = await staffRef.get();
    if (!initialStaff.exists) throw new HttpsError('not-found', 'Staff record not found.');
    const staff = initialStaff.data();
    if (staff.status !== 'active' || staff.deletionState === 'pending' ||
        typeof staff.authUid !== 'string' || !staff.authUid) {
      throw new HttpsError('failed-precondition', 'Only active Staff with a linked sign-in account can receive work.');
    }
    expectedStaffUid = staff.authUid;
    let authUser;
    try {
      authUser = await getAuth().getUser(expectedStaffUid);
    } catch (error) {
      if (error.code === 'auth/user-not-found') {
        throw new HttpsError('failed-precondition', 'The linked Staff sign-in account no longer exists.');
      }
      throw new HttpsError('unavailable', 'Could not verify the linked Staff sign-in account.');
    }
    if (!isEnabledAuthAccount(authUser)) {
      throw new HttpsError('failed-precondition', 'The linked Staff sign-in account is disabled.');
    }
  }

  const jobRef = db.collection('maintenance').doc();
  const result = await db.runTransaction(async (tx) => {
    const [roomSnap, adminSnap, tenantSnap, staffSnap, staffUserSnap] = await Promise.all([
      tx.get(roomRef),
      tx.get(adminRef),
      tenantRef ? tx.get(tenantRef) : Promise.resolve(null),
      staffRef ? tx.get(staffRef) : Promise.resolve(null),
      expectedStaffUid ? tx.get(db.doc(`users/${expectedStaffUid}`)) : Promise.resolve(null),
    ]);
    if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
    if (!adminSnap.exists || !isAdminProfile(adminSnap.data())) {
      throw new HttpsError('permission-denied', 'Only an administrator may do this.');
    }
    if (tenantRef && (!tenantSnap.exists || tenantSnap.data().roomNumber !== roomSnap.data().roomNumber)) {
      throw new HttpsError('failed-precondition', 'The selected tenant is not assigned to this room.');
    }
    if (staffRef) {
      const staff = staffSnap?.data();
      if (!staffSnap?.exists || staff.status !== 'active' ||
          staff.deletionState === 'pending' || staff.authUid !== expectedStaffUid ||
          !staffUserSnap?.exists || staffUserSnap.data().role !== 'staff' ||
          staffUserSnap.data().staffId !== staffId) {
        throw new HttpsError('failed-precondition', 'Staff eligibility changed. Reload and choose an active linked account.');
      }
    }
    const internal = tenantRef == null;
    const reporter = internal ? adminSnap.data() : tenantSnap.data();
    const fields = {
      tenantId: internal ? request.auth.uid : tenantId,
      tenantName: reporter.fullName || 'DormEase Admin',
      internal,
      roomNumber: roomSnap.data().roomNumber,
      category,
      priority,
      aiSuggested: null,
      description,
      photoUrl: photoUrl || null,
      status: staffRef ? 'assigned' : 'pending',
      assignedTo: staffId,
      assignedName: staffRef ? staffSnap.data().fullName : null,
      createdAt: FieldValue.serverTimestamp(),
    };
    tx.create(jobRef, fields);
    return { jobId: jobRef.id, status: fields.status };
  });
  return { ...result, ticket: `MR-${result.jobId.substring(0, 5).toUpperCase()}` };
});

async function runAdminTransaction(db, worker, fallbackMessage) {
  try {
    return await db.runTransaction(worker);
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    if (error.code === 'aborted' || error.code === 10) {
      throw new HttpsError('aborted', 'Concurrent room or tenant changes detected. Reload and retry.');
    }
    throw new HttpsError('internal', fallbackMessage);
  }
}

/** Public QR room lookup. Return only fields intentionally displayed to guests. */
exports.getPublicRoomDetails = onCall(async (request) => {
  const data = request.data || {};
  if (Object.keys(data).some((key) => key !== 'roomId')) {
    throw new HttpsError('invalid-argument', 'Unexpected room lookup field.');
  }
  const roomId = text(data.roomId, 'Room', 150, true);
  if (roomId.includes('/')) {
    throw new HttpsError('invalid-argument', 'Room identifier is invalid.');
  }
  const roomSnap = await getFirestore().doc(`rooms/${roomId}`).get();
  if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
  const room = roomSnap.data();
  const statusError = roomAssignmentStatusError(room.status, true);
  if (statusError || typeof room.roomNumber !== 'string' ||
      !room.roomNumber.trim() || !Number.isInteger(room.capacity) ||
      room.capacity < 1 || room.capacity > 500) {
    throw new HttpsError('failed-precondition', 'This room page is not available.');
  }
  return {
    roomNumber: room.roomNumber,
    capacity: room.capacity,
    status: room.status,
  };
});

/** Admin-only, idempotent receipt number allocation using a trusted transaction. */
exports.allocateReceiptNumber = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => key !== 'billId')) {
    throw new HttpsError('invalid-argument', 'Unexpected receipt allocation field.');
  }
  const billId = text(data.billId, 'Bill', 150, true);
  const adminRef = db.doc(`users/${request.auth.uid}`);
  const billRef = db.doc(`bills/${billId}`);
  const counterRef = db.doc('counters/receipt');

  return runAdminTransaction(db, async (tx) => {
    const [adminSnap, billSnap, counterSnap] = await Promise.all([
      tx.get(adminRef), tx.get(billRef), tx.get(counterRef),
    ]);
    if (!adminSnap.exists || adminSnap.data().role !== 'admin') {
      throw new HttpsError('permission-denied', 'Only an administrator may allocate receipts.');
    }
    if (!billSnap.exists) throw new HttpsError('not-found', 'Bill not found.');

    const current = billSnap.data().receiptNo;
    if (current !== undefined && current !== null) {
      if (!Number.isSafeInteger(current) || current < 1) {
        throw new HttpsError('failed-precondition', 'This bill has an invalid receipt number.');
      }
      return { receiptNo: current, alreadyAllocated: true };
    }

    let receiptNo;
    try {
      receiptNo = nextReceiptNumber(counterSnap);
    } catch (error) {
      throw new HttpsError('failed-precondition', error.message);
    }

    const higherExistingReceipts = await tx.get(
      db.collection('bills').where('receiptNo', '>', receiptNo - 1).limit(1),
    );
    if (!higherExistingReceipts.empty) {
      throw new HttpsError(
        'failed-precondition',
        'Receipt counter is behind an existing receipt number. Admin reconciliation is required.',
      );
    }

    tx.set(counterRef, { last: receiptNo }, { merge: true });
    tx.update(billRef, { receiptNo });
    return { receiptNo, alreadyAllocated: false };
  }, 'Could not allocate the receipt number. Please retry.');
});

function billingDate(value, field) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    throw new HttpsError('invalid-argument', `${field} must be a calendar date.`);
  }
  const [year, month, day] = value.split('-').map(Number);
  const date = new Date(Date.UTC(year, month - 1, day));
  if (date.getUTCFullYear() !== year || date.getUTCMonth() !== month - 1 || date.getUTCDate() !== day) {
    throw new HttpsError('invalid-argument', `${field} must be a valid calendar date.`);
  }
  // Store Manila midnight as an absolute instant; billing.js compares Manila calendar days.
  return new Date(`${value}T00:00:00+08:00`);
}

async function refreshBillLateFees(db, query, now = new Date()) {
  const bills = await query.get();
  let updated = 0;
  for (const billDoc of bills.docs) {
    if (billDoc.data().status === 'paid') continue;
    const changed = await db.runTransaction(async (tx) => {
      const current = await tx.get(billDoc.ref);
      if (!current.exists || current.data().status === 'paid') return false;
      const bill = current.data();
      const dueDate = bill.dueDate;
      if (!dueDate) throw new HttpsError('failed-precondition', 'A bill is missing its due date.');
      const rentPaid = billRentPaid(bill);
      // Fee accrual stops once base rent is settled. Keep the last accrued fee
      // and overdue snapshot so the remaining fee balance remains auditable.
      if (rentPaid >= Number(bill.amount || 0)) return false;
      const result = calculateLateFee(dueDate, now, {
        baseRent: Number(bill.amount || 0), rentPaid,
      });
      if (bill.lateFee !== result.lateFee || bill.overdueDays !== result.overdueDays) {
        tx.update(billDoc.ref, { lateFee: result.lateFee, overdueDays: result.overdueDays });
        return true;
      }
      return false;
    });
    if (changed) updated++;
  }
  return { updated, checked: bills.size };
}

exports.refreshLateFees = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = getFirestore();
  const profile = await db.doc(`users/${request.auth.uid}`).get();
  if (!profile.exists) throw new HttpsError('permission-denied', 'Account profile not found.');
  const role = profile.data().role;
  if (role !== 'admin' && !(role === 'tenant' && profile.data().tenantAccessDisabled !== true)) {
    throw new HttpsError('permission-denied', 'This account cannot view bill balances.');
  }
  const query = role === 'tenant'
    ? db.collection('bills').where('tenantId', '==', request.auth.uid)
    : db.collection('bills');
  return refreshBillLateFees(db, query);
});

exports.generateBilling = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  const { year, month } = data;
  const onlyTenantId = data.tenantId == null
    ? null
    : text(data.tenantId, 'Tenant', 150, true);
  if (!Number.isInteger(year) || year < 2020 || year > 2100 ||
      !Number.isInteger(month) || month < 1 || month > 12) {
    throw new HttpsError('invalid-argument', 'Choose a valid billing month.');
  }
  const dueDate = billingDate(data.dueDate, 'Due date');
  const monthKey = `${year}-${String(month).padStart(2, '0')}`;
  const lastDay = new Date(Date.UTC(year, month, 0)).getUTCDate();
  const endOfMonth = new Date(`${year}-${String(month).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}T23:59:59+08:00`);
  const now = new Date();
  return runAdminTransaction(db, async (tx) => {
    const [tenantSnap, roomsSnap, billsSnap] = await Promise.all([
      onlyTenantId
        ? tx.get(db.doc(`tenants/${onlyTenantId}`))
        : tx.get(db.collection('tenants').where('status', '==', 'active')),
      tx.get(db.collection('rooms')),
      tx.get(db.collection('bills').where('month', '==', monthKey)),
    ]);
    const tenantDocs = Array.isArray(tenantSnap.docs)
      ? tenantSnap.docs
      : (tenantSnap.exists ? [tenantSnap] : []);
    const rates = new Map(roomsSnap.docs.map((doc) => [doc.id, Number(doc.data().monthlyRate)]));
    const billed = new Set(billsSnap.docs.map((doc) => doc.data().tenantId));
    let created = 0;
    let skipped = 0;
    for (const tenantDoc of tenantDocs) {
      const tenant = tenantDoc.data();
      if (tenant.status !== 'active') {
        skipped++;
        continue;
      }
      const roomId = tenant.roomId;
      if (!roomId || !rates.has(roomId) || !Number.isFinite(rates.get(roomId)) ||
          billed.has(tenantDoc.id) || !isEligibleForCalendarBill(tenant, endOfMonth)) {
        skipped++;
        continue;
      }
      const ref = db.doc(`bills/${tenantDoc.id}_${monthKey}`);
      const fee = calculateLateFee(dueDate, now);
      tx.create(ref, {
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || '',
        roomNumber: tenant.roomNumber || '',
        month: monthKey,
        amount: rates.get(roomId),
        lateFee: fee.lateFee,
        overdueDays: fee.overdueDays,
        dueDate: Timestamp.fromDate(dueDate),
        status: 'pending',
        paymentMethod: null,
        hasProof: false,
        proofUrl: null,
        rejectionReason: null,
        createdAt: FieldValue.serverTimestamp(),
      });
      billed.add(tenantDoc.id);
      created++;
    }
    if (created > 450) throw new HttpsError('resource-exhausted', 'Generate billing in smaller monthly groups.');
    return { created, skipped };
  }, 'Could not generate billing. Please retry.');
});

/** Creates the current move-in-anchored cycle once per active tenant. */
async function generateCurrentTenantBillingCycles(db, now = new Date(), onlyTenantId = null) {
  const tenants = onlyTenantId
    ? await db.doc(`tenants/${onlyTenantId}`).get().then((doc) => ({ docs: doc.exists ? [doc] : [], size: doc.exists ? 1 : 0 }))
    : await db.collection('tenants').where('status', '==', 'active').get();
  if (tenants.size > 450) {
    throw new HttpsError('resource-exhausted', 'More than 450 tenants require processing. Ask an Admin to run an individual tenant cycle check.');
  }
  let created = 0;
  let skipped = 0;
  const exceptionDetails = [];

  for (const tenantDoc of tenants.docs) {
    const tenant = tenantDoc.data();
    const moveInDate = tenant.moveInDate?.toDate?.() ?? tenant.moveInDate;
    if (!moveInDate || !tenant.roomId || typeof tenant.roomId !== 'string') {
      exceptionDetails.push({
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || tenantDoc.id,
        reason: !moveInDate ? 'Missing official move-in date.' : 'Missing room assignment.',
      });
      continue;
    }
    let cycle;
    try {
      cycle = billingCycleForDate(moveInDate, now);
    } catch (_) {
      exceptionDetails.push({
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || tenantDoc.id,
        reason: 'Invalid official move-in date.',
      });
      continue;
    }
    if (!cycle) {
      skipped++;
      continue;
    }

    const billRef = db.doc(`bills/${tenantDoc.id}_${cycle.id}`);
    const roomRef = db.doc(`rooms/${tenant.roomId}`);
    const outcome = await db.runTransaction(async (tx) => {
      const [currentTenant, room, currentBill, existingBills] = await Promise.all([
        tx.get(tenantDoc.ref),
        tx.get(roomRef),
        tx.get(billRef),
        tx.get(db.collection('bills').where('tenantId', '==', tenantDoc.id)),
      ]);
      if (!currentTenant.exists || currentTenant.data().status !== 'active') return 'skipped';
      if (currentBill.exists) return 'skipped';
      // Preserve legacy calendar-month bills and avoid billing the same tenant
      // twice while the app transitions from the older month-based workflow.
      const priorBillInCycleMonth = existingBills.docs.some((bill) =>
        bill.data().month === cycle.month);
      if (priorBillInCycleMonth) return 'skipped';
      if (!room.exists) return 'Room record is missing.';
      const amount = Number(room.data().monthlyRate);
      if (!Number.isFinite(amount) || amount <= 0) return 'Room has an invalid monthly rent rate.';

      const dueDate = billingDate(cycle.dueDate, 'Billing cycle due date');
      const fee = calculateLateFee(dueDate, now);
      tx.create(billRef, {
        tenantId: tenantDoc.id,
        tenantName: currentTenant.data().fullName || '',
        roomNumber: currentTenant.data().roomNumber || room.data().roomNumber || '',
        month: cycle.month,
        billingCycleId: cycle.id,
        billingAnchorDay: cycle.anchorDay,
        periodStart: cycle.start,
        periodEnd: cycle.end,
        amount,
        lateFee: fee.lateFee,
        overdueDays: fee.overdueDays,
        dueDate: Timestamp.fromDate(dueDate),
        status: 'pending',
        paymentMethod: null,
        hasProof: false,
        proofUrl: null,
        rejectionReason: null,
        createdAt: FieldValue.serverTimestamp(),
      });
      return 'created';
    });
    if (outcome === 'created') created++;
    else if (typeof outcome === 'string' && outcome !== 'skipped') {
      exceptionDetails.push({
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || tenantDoc.id,
        reason: outcome,
      });
    }
    else skipped++;
  }
  return {
    created,
    skipped,
    exceptions: exceptionDetails.length,
    exceptionDetails,
    checked: tenants.size,
  };
}

exports.generateTenantBillingCycles = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const onlyTenantId = request.data?.tenantId == null
    ? null
    : text(request.data.tenantId, 'Tenant', 150, true);
  return generateCurrentTenantBillingCycles(db, new Date(), onlyTenantId);
});

exports.scheduledTenantBillingCycles = onSchedule({
  schedule: 'every day 00:15',
  timeZone: 'Asia/Manila',
  timeoutSeconds: 540,
}, async () => {
  const db = getFirestore();
  await generateCurrentTenantBillingCycles(db);
  await refreshBillLateFees(db, db.collection('bills'));
});

function validMoneyAmount(amount) {
  return Number.isFinite(amount) && amount > 0 && Math.abs(amount * 100 - Math.round(amount * 100)) < 0.000001;
}

async function applyPaymentTransaction(tx, {
  billRef,
  paymentId,
  amount,
  method,
  paymentDate,
  recordedBy,
  notes = '',
  address = '',
  receiptUrl = null,
  manual = false,
  seedBill = null,
  now = new Date(),
}) {
  const paymentRef = billRef.collection('payments').doc(paymentId);
  const [billSnap, paymentSnap] = await Promise.all([
    tx.get(billRef),
    tx.get(paymentRef),
  ]);
  if (paymentSnap.exists) {
    const prior = paymentSnap.data();
    if (prior.amount === amount && prior.method === method) {
      return { alreadyRecorded: true, balance: 0 };
    }
    throw new HttpsError('already-exists', 'This payment request ID was already used with different details. Refresh before trying again.');
  }
  if (!billSnap.exists && !seedBill) throw new HttpsError('not-found', 'Bill not found.');
  const bill = billSnap.exists ? billSnap.data() : seedBill;
  if (!billSnap.exists && billRef.id === '') throw new HttpsError('invalid-argument', 'Bill identity is invalid.');
  if (bill.hasProof === true && method !== 'GCash') {
    throw new HttpsError('failed-precondition', 'Review or reject the submitted GCash proof before recording another payment.');
  }
  const previousRentPaid = billRentPaid(bill);
  const fee = previousRentPaid >= Number(bill.amount || 0)
    ? Number(bill.lateFee || 0)
    : calculateLateFee(bill.dueDate, now, {
      baseRent: Number(bill.amount || 0), rentPaid: previousRentPaid,
    }).lateFee;
  const currentBill = { ...bill, lateFee: fee };
  let allocation;
  try {
    allocation = paymentAllocation(currentBill, amount, now);
  } catch (error) {
    if (error instanceof RangeError) {
      throw new HttpsError('failed-precondition', 'Payment exceeds the current outstanding balance. Refresh the bill and enter the remaining amount.');
    }
    throw new HttpsError('failed-precondition', 'This bill has invalid financial data and cannot accept a payment.');
  }
  const status = allocation.outstanding <= 0.000001 ? 'paid' : 'partially_paid';
  const payment = {
    tenantId: bill.tenantId,
    amount,
    rentAmount: allocation.rentAmount,
    lateFeeAmount: allocation.lateFeeAmount,
    method,
    paymentDate: Timestamp.fromDate(paymentDate),
    recordedAt: FieldValue.serverTimestamp(),
    recordedBy,
    notes,
    address,
    receiptUrl,
  };
  tx.create(paymentRef, payment);
  const updated = {
    tenantId: bill.tenantId,
    tenantName: bill.tenantName || '',
    roomNumber: bill.roomNumber || '',
    month: bill.month,
    amount: Number(bill.amount),
    lateFee: allocation.lateFee,
    overdueDays: allocation.overdueDays,
    dueDate: bill.dueDate,
    rentPaid: allocation.rentPaid,
    lateFeePaid: allocation.lateFeePaid,
    status,
    paymentMethod: method,
    paymentDate: Timestamp.fromDate(paymentDate),
    verifiedBy: recordedBy,
    hasProof: false,
    proofUrl: bill.proofUrl ?? null,
    proofAmount: FieldValue.delete(),
    rejectionReason: null,
    address: address || bill.address || '',
    notes: notes || bill.notes || '',
    manual: bill.manual === true || manual,
  };
  if (status === 'paid') updated.paidAt = FieldValue.serverTimestamp();
  if (billSnap.exists) tx.update(billRef, updated);
  else tx.create(billRef, { ...seedBill, ...updated, createdAt: FieldValue.serverTimestamp() });
  return { alreadyRecorded: false, balance: allocation.outstanding, status };
}

async function settleBill(request, method) {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const billId = text(request.data?.billId, 'Bill', 180, true);
  const ref = db.doc(`bills/${billId}`);
  const now = new Date();
  return runAdminTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Bill not found.');
    const bill = snap.data();
    if (bill.status === 'paid') return { alreadyPaid: true };
    if (method === 'verify' && bill.hasProof !== true) {
      throw new HttpsError('failed-precondition', 'This bill has no payment proof to verify.');
    }
    const rentPaid = billRentPaid(bill);
    const lateFee = rentPaid >= Number(bill.amount || 0)
      ? Number(bill.lateFee || 0)
      : calculateLateFee(bill.dueDate, now, {
        baseRent: Number(bill.amount || 0), rentPaid,
      }).lateFee;
    const balance = outstandingBalance({
      amount: bill.amount,
      lateFee,
      status: bill.status,
      rentPaid,
      lateFeePaid: billLateFeePaid(bill),
    });
    const submittedAt = bill.proofSubmittedAt?.toDate?.()?.getTime?.() ?? now.getTime();
    const paymentId = method === 'verify'
      ? `proof_${submittedAt}`
      : `cash_${text(request.data?.requestId, 'Payment request', 100, true)}`;
    if (!paymentId || balance <= 0) return { alreadyPaid: true };
    return applyPaymentTransaction(tx, {
      billRef: ref,
      paymentId,
      amount: method === 'verify' && Number.isFinite(Number(bill.proofAmount))
        ? Number(bill.proofAmount)
        : balance,
      method: method === 'verify' ? 'GCash' : 'Cash',
      paymentDate: now,
      recordedBy: request.auth.uid,
      notes: method === 'verify' ? 'GCash proof verified by Admin.' : 'Full cash balance recorded by Admin.',
      receiptUrl: method === 'verify' ? bill.proofUrl ?? null : null,
      now,
    });
  }, 'Could not settle the bill. Please reload and retry.');
}

exports.verifyBillPayment = onCall((request) => settleBill(request, 'verify'));
exports.recordCashPayment = onCall((request) => settleBill(request, 'cash'));

exports.deleteBill = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const billId = text(request.data?.billId, 'Bill', 180, true);
  const ref = db.doc(`bills/${billId}`);
  return runAdminTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return { deleted: false };
    const paymentHistory = await tx.get(ref.collection('payments'));
    if (paymentHistory.size > 0 || snap.data().status === 'paid' || snap.data().receiptNo != null) {
      throw new HttpsError('failed-precondition', 'Bills with payment or receipt history cannot be deleted. Preserve the financial record.');
    }
    tx.delete(ref);
    return { deleted: true };
  }, 'Could not delete the bill. Please retry.');
});

exports.rejectBillPayment = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const billId = text(request.data?.billId, 'Bill', 180, true);
  const reason = text(request.data?.reason, 'Reason', 500, true);
  const ref = db.doc(`bills/${billId}`);
  return runAdminTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Bill not found.');
    if (!['pending', 'partially_paid'].includes(snap.data().status) || snap.data().hasProof !== true) {
      throw new HttpsError('failed-precondition', 'There is no pending proof to reject.');
    }
    const bill = snap.data();
    const hasPriorPayment = billRentPaid(bill) > 0 || billLateFeePaid(bill) > 0;
    tx.update(ref, {
      hasProof: false,
      proofUrl: null,
      paymentMethod: null,
      proofAmount: FieldValue.delete(),
      status: hasPriorPayment ? 'partially_paid' : 'pending',
      rejectionReason: reason,
    });
  }, 'Could not reject the payment proof.');
});

exports.recordManualPayment = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  const tenantId = text(data.tenantId, 'Tenant', 150, true);
  const amount = Number(data.amount);
  if (!validMoneyAmount(amount)) throw new HttpsError('invalid-argument', 'Enter a valid payment amount using up to two decimal places.');
  const dueDate = billingDate(data.dueDate, 'Due date');
  const paymentDate = billingDate(data.paymentDate, 'Payment date');
  const now = new Date();
  if (paymentDate.getTime() > now.getTime()) {
    throw new HttpsError('invalid-argument', 'Payment date cannot be in the future.');
  }
  const method = data.method;
  if (!['Cash', 'GCash'].includes(method)) throw new HttpsError('invalid-argument', 'Choose Cash or GCash.');
  const paymentId = text(data.transactionId, 'Payment request ID', 100, true);
  if (!/^[A-Za-z0-9_-]+$/.test(paymentId)) {
    throw new HttpsError('invalid-argument', 'Payment request ID is invalid.');
  }
  const address = text(data.address, 'Address', 500);
  const notes = text(data.notes, 'Notes', 2000);
  const receiptUrl = data.receiptUrl == null ? null : text(data.receiptUrl, 'Receipt URL', 2048);
  if (receiptUrl && !/^https:\/\/res\.cloudinary\.com\//.test(receiptUrl)) {
    throw new HttpsError('invalid-argument', 'Receipt URL is invalid.');
  }
  const tenantRef = db.doc(`tenants/${tenantId}`);
  const billId = data.billId == null ? null : text(data.billId, 'Bill', 180, true);
  return runAdminTransaction(db, async (tx) => {
    const [tenantSnap, userSnap] = await Promise.all([
      tx.get(tenantRef), tx.get(db.doc(`users/${tenantId}`)),
    ]);
    if (!tenantSnap.exists || !userSnap.exists || userSnap.data().role !== 'tenant') {
      throw new HttpsError('not-found', 'Tenant account was not found.');
    }
    const tenant = tenantSnap.data();
    if (!['active', 'temporary_away'].includes(tenant.status)) {
      throw new HttpsError('failed-precondition', 'Only moved-in tenants can receive rent payments.');
    }
    if (!tenant.roomId) throw new HttpsError('failed-precondition', 'Tenant has no assigned room.');
    let cycle = null;
    if (!billId) {
      if (!tenant.moveInDate) {
        throw new HttpsError('failed-precondition', 'An official move-in date is required before creating a bill.');
      }
      try {
        cycle = billingCycleForDate(tenant.moveInDate?.toDate?.() ?? tenant.moveInDate, now);
      } catch (_) {
        throw new HttpsError('failed-precondition', 'Tenant has an invalid official move-in date.');
      }
      if (!cycle) {
        throw new HttpsError('failed-precondition', 'The tenant has not reached their first billing cycle.');
      }
    }
    const monthKey = cycle?.month ?? data.dueDate.slice(0, 7);
    const billsSnap = billId
      ? null
      : await tx.get(db.collection('bills').where('tenantId', '==', tenantId));
    const previousBill = billsSnap?.docs.find((doc) => doc.data().month === monthKey);
    const ref = billId
      ? db.doc(`bills/${billId}`)
      : previousBill?.ref ?? db.doc(`bills/${tenantId}_${cycle?.id ?? monthKey}`);
    const existingSnap = await tx.get(ref);
    const existingBill = existingSnap.exists ? existingSnap.data() : null;
    const roomSnap = existingBill || billId
      ? null
      : await tx.get(db.doc(`rooms/${tenant.roomId}`));
    if (!existingBill && !billId && !roomSnap?.exists) throw new HttpsError('failed-precondition', 'Tenant room was not found.');
    const rate = Number(roomSnap?.data()?.monthlyRate);
    if (!existingBill && !billId && (!Number.isFinite(rate) || rate <= 0)) {
      throw new HttpsError('failed-precondition', 'Tenant room has an invalid monthly rate.');
    }
    const seedBill = existingBill || billId ? null : {
      tenantId,
      tenantName: tenant.fullName || '',
      roomNumber: tenant.roomNumber || roomSnap?.data()?.roomNumber || '',
      month: monthKey,
      ...(cycle ? {
        billingCycleId: cycle.id,
        billingAnchorDay: cycle.anchorDay,
        periodStart: cycle.start,
        periodEnd: cycle.end,
      } : {}),
      amount: rate,
      lateFee: 0,
      overdueDays: 0,
      dueDate: Timestamp.fromDate(cycle ? billingDate(cycle.dueDate, 'Billing cycle due date') : dueDate),
      rentPaid: 0,
      lateFeePaid: 0,
      status: 'pending',
      paymentMethod: null,
      hasProof: false,
      proofUrl: null,
      rejectionReason: null,
      address,
      notes: '',
      manual: true,
    };
    if (existingBill && existingBill.tenantId !== tenantId) {
      throw new HttpsError('permission-denied', 'This bill belongs to another tenant.');
    }
    const result = await applyPaymentTransaction(tx, {
      billRef: ref,
      paymentId,
      amount,
      method,
      paymentDate,
      recordedBy: request.auth.uid,
      notes,
      address,
      receiptUrl,
      manual: true,
      seedBill,
      now,
    });
    return { ...result, billId: ref.id };
  }, 'Could not record the payment. Please retry.');
});

function bedAssignmentRef(db, roomId, bedNumber) {
  return db.doc(`roomBedAssignments/${roomId}_${bedNumber.trim().toLowerCase()}`);
}

function roomStatusError(status, allowExistingMaintenance = false) {
  return roomAssignmentStatusError(status, allowExistingMaintenance);
}

function tenantInput(data, includeEmail = false) {
  const allowed = new Set([
    'action', 'tenantId', 'status',
    'fullName', 'loginId', 'contactNumber', 'roomId', 'bedNumber',
    'moveInDate', 'province', 'city', 'barangay', 'street', 'address',
    'emergencyName', 'emergencyRelationship', 'emergencyNumber',
  ]);
  if (!data || typeof data !== 'object' || Array.isArray(data) ||
      Object.keys(data).some((key) => !allowed.has(key))) {
    throw new HttpsError('invalid-argument', 'Tenant data is invalid.');
  }
  const result = {
    fullName: text(data.fullName, 'Full name', 120, true),
    contactNumber: text(data.contactNumber, 'Contact number', 32),
    roomId: text(data.roomId, 'Room', 150, true),
    bedNumber: text(data.bedNumber, 'Bed', 16, true),
    province: text(data.province, 'Province', 120),
    city: text(data.city, 'City', 120),
    barangay: text(data.barangay, 'Barangay', 120),
    street: text(data.street, 'Street', 200),
    address: text(data.address, 'Address', 500),
    emergencyName: text(data.emergencyName, 'Emergency contact name', 120),
    emergencyRelationship: text(data.emergencyRelationship, 'Emergency relationship', 32),
    emergencyNumber: text(data.emergencyNumber, 'Emergency contact number', 32),
  };
  if (result.fullName.length < 2) {
    throw new HttpsError('invalid-argument', 'Enter a valid full name.');
  }
  if (!relationships.has(result.emergencyRelationship) && data.action !== 'update') {
    throw new HttpsError('invalid-argument', 'Choose a valid emergency relationship.');
  }
  if (result.contactNumber) {
    result.contactNumber = normalizePhilippineMobile(result.contactNumber);
    if (!result.contactNumber) throw new HttpsError('invalid-argument', 'Enter a valid Philippine mobile number.');
  }
  const hasEmergencyDetails = result.emergencyName || result.emergencyRelationship || result.emergencyNumber;
  if (hasEmergencyDetails && (!result.emergencyName || !result.emergencyRelationship || !result.emergencyNumber)) {
    throw new HttpsError('invalid-argument', 'Complete the emergency contact name, relationship, and number.');
  }
  if (result.emergencyNumber) {
    result.emergencyNumber = normalizePhilippineMobile(result.emergencyNumber);
    if (!result.emergencyNumber) throw new HttpsError('invalid-argument', 'Enter a valid Philippine emergency contact number.');
  }
  if (data.moveInDate == null || data.moveInDate === '') {
    result.moveInDate = null;
  } else {
    const parsed = new Date(data.moveInDate);
    if (!Number.isFinite(parsed.getTime())) {
      throw new HttpsError('invalid-argument', 'Move-in date is invalid.');
    }
    result.moveInDate = Timestamp.fromDate(parsed);
  }
  if (includeEmail) {
    result.loginId = normalizeEmail(text(data.loginId, 'Email', 254, true));
    if (!result.loginId) throw new HttpsError('invalid-argument', 'Enter a valid tenant email address.');
  }
  return result;
}

function tenantDocumentFields(input, room, bedNumber, status) {
  return {
    fullName: input.fullName,
    contactNumber: input.contactNumber,
    roomId: room.id,
    roomNumber: room.roomNumber,
    bedNumber,
    moveInDate: input.moveInDate,
    status,
    province: input.province,
    city: input.city,
    barangay: input.barangay,
    street: input.street,
    address: input.address,
    emergencyName: input.emergencyName,
    emergencyRelationship: input.emergencyRelationship,
    emergencyNumber: input.emergencyNumber,
  };
}

function rejectRoomStatus(status, allowExistingMaintenance = false) {
  const error = roomStatusError(status, allowExistingMaintenance);
  if (error === 'maintenance') {
    throw new HttpsError('failed-precondition', 'The selected room is under maintenance.');
  }
  if (error) {
    throw new HttpsError('failed-precondition', 'The selected room has an invalid status.');
  }
}

exports.manageRoom = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  const action = data.action;
  if (!['create', 'update', 'delete'].includes(action)) {
    throw new HttpsError('invalid-argument', 'Unsupported room operation.');
  }

  if (action === 'delete') {
    const roomId = text(data.roomId, 'Room', 150, true);
    const roomRef = db.doc(`rooms/${roomId}`);
    return runAdminTransaction(db, async (tx) => {
      const [roomSnap, tenantSnap, reservationSnap] = await Promise.all([
        tx.get(roomRef),
        tx.get(db.collection('tenants').where('roomId', '==', roomId)),
        tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomId)),
      ]);
      if (!roomSnap.exists) return { deleted: false };
      const tenants = tenantSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      const reservations = reservationSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      if (hasProtectedRoomAssignments({ roomId, tenants, reservations })) {
        throw new HttpsError(
          'failed-precondition',
          'This room still has active, pending, or temporarily-away assignments or reservations. Resolve them before deleting.',
        );
      }
      tx.delete(roomRef);
      return { deleted: true };
    }, 'Could not delete the room. Please retry.');
  }

  const roomNumber = text(data.roomNumber, 'Room number', 40, true);
  const capacity = data.capacity;
  const monthlyRate = data.monthlyRate;
  const status = data.status;
  if (!hasValidRoomInput({ roomNumber, capacity, monthlyRate, status })) {
    throw new HttpsError('invalid-argument', 'Enter a valid room number, capacity, rate, and status.');
  }
  const roomRef = action === 'create'
    ? db.collection('rooms').doc()
    : db.doc(`rooms/${text(data.roomId, 'Room', 150, true)}`);
  return runAdminTransaction(db, async (tx) => {
    const roomsQuery = tx.get(db.collection('rooms'));
    const roomRead = action === 'update' ? tx.get(roomRef) : Promise.resolve(null);
    const tenantsQuery = action === 'update'
      ? tx.get(db.collection('tenants').where('roomId', '==', roomRef.id))
      : Promise.resolve(null);
    const reservationsQuery = action === 'update'
      ? tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomRef.id))
      : Promise.resolve(null);
    const [roomsSnap, currentRoom, tenantSnap, reservationSnap] = await Promise.all([
      roomsQuery, roomRead, tenantsQuery, reservationsQuery,
    ]);
    if (action === 'update' && !currentRoom.exists) {
      throw new HttpsError('not-found', 'Room not found.');
    }
    const duplicate = roomsSnap.docs.some((doc) =>
      doc.id !== roomRef.id &&
      String(doc.data().roomNumber || '').trim().toLowerCase() === roomNumber.toLowerCase());
    if (duplicate) throw new HttpsError('already-exists', 'This room number already exists.');
    if (action === 'update') {
      const tenants = tenantSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      const reservations = reservationSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      try {
        validateCapacityCoversBeds(capacity, reservedBedLabels({
          roomId: roomRef.id, tenants, reservations,
        }));
      } catch (error) {
        throw new HttpsError('failed-precondition', error.message);
      }
      if (tenantSnap.size > 499) {
        throw new HttpsError('resource-exhausted', 'Too many tenant records reference this room to update it safely.');
      }
      tx.update(roomRef, {
        roomNumber,
        capacity,
        monthlyRate,
        status,
        assignmentVersion: FieldValue.increment(1),
      });
      for (const tenant of tenantSnap.docs) {
        tx.update(tenant.ref, { roomNumber });
      }
    } else {
      tx.create(roomRef, {
        roomNumber, capacity, monthlyRate, status,
        assignmentVersion: 0,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return { roomId: roomRef.id };
  }, 'Could not save the room. Please retry.');
});

exports.manageTenant = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  const action = data.action;
  if (!['create', 'update', 'delete'].includes(action)) {
    throw new HttpsError('invalid-argument', 'Unsupported tenant operation.');
  }

  if (action === 'delete') {
    const tenantId = text(data.tenantId, 'Tenant', 150, true);
    const tenantRef = db.doc(`tenants/${tenantId}`);
    const userRef = db.doc(`users/${tenantId}`);
    const result = await runAdminTransaction(db, async (tx) => {
      const [tenantSnap, userSnap, billSnap, maintenanceSnap, reservationSnap] = await Promise.all([
        tx.get(tenantRef),
        tx.get(userRef),
        tx.get(db.collection('bills').where('tenantId', '==', tenantId)),
        tx.get(db.collection('maintenance').where('tenantId', '==', tenantId)),
        tx.get(db.collection('roomBedAssignments').where('tenantId', '==', tenantId)),
      ]);
      if (!tenantSnap.exists) throw new HttpsError('not-found', 'Tenant not found.');
      if (!userSnap.exists || userSnap.data().role !== 'tenant') {
        throw new HttpsError('failed-precondition', 'The tenant account profile is invalid.');
      }
      if (billSnap.size || maintenanceSnap.size) {
        throw new HttpsError('failed-precondition', 'This tenant has billing or maintenance history. Process Move-Out to preserve their records.');
      }
      const reservationDocs = [...reservationSnap.docs];
      const tenant = tenantSnap.data();
      if (tenant.roomId && tenant.bedNumber) {
        const currentRef = bedAssignmentRef(db, tenant.roomId, tenant.bedNumber);
        const currentSnap = await tx.get(currentRef);
        if (currentSnap.exists && !reservationMatchesAssignment(currentSnap.data(), {
          tenantId, roomId: tenant.roomId, bedNumber: tenant.bedNumber,
        })) {
          throw new HttpsError('failed-precondition', 'The assigned bed reservation belongs to another tenant.');
        }
        if (currentSnap.exists && !reservationDocs.some((doc) => doc.ref.path === currentRef.path)) {
          reservationDocs.push(currentSnap);
        }
      }
      if (reservationDocs.length + billSnap.size + maintenanceSnap.size > 450) {
        throw new HttpsError('resource-exhausted', 'This tenant has too many related records for a safe single operation.');
      }
      const roomRefs = new Map();
      for (const reservation of reservationDocs) {
        const roomId = reservation.data().roomId;
        if (roomId) roomRefs.set(roomId, db.doc(`rooms/${roomId}`));
      }
      if (tenant.roomId) roomRefs.set(tenant.roomId, db.doc(`rooms/${tenant.roomId}`));
      if (reservationDocs.length + roomRefs.size + 2 > 500) {
        throw new HttpsError('resource-exhausted', 'This tenant has too many reservations for a safe deletion.');
      }
      const roomSnaps = await Promise.all([...roomRefs.values()].map((ref) => tx.get(ref)));
      for (let i = 0; i < roomSnaps.length; i++) {
        if (roomSnaps[i].exists) {
          tx.update([...roomRefs.values()][i], { assignmentVersion: FieldValue.increment(1) });
        }
      }
      for (const reservation of reservationDocs) tx.delete(reservation.ref);
      tx.delete(tenantRef);
      if (userSnap.exists) tx.delete(userRef);
      return { uid: tenantId };
    }, 'Could not delete the tenant. Please retry.');
    let accountRemoved = true;
    try {
      await getAuth().deleteUser(result.uid);
    } catch (error) {
      if (error.code !== 'auth/user-not-found') accountRemoved = false;
    }
    return { accountRemoved };
  }

  const input = tenantInput(data, action === 'create');
  if (action === 'create') {
    if (!['active', 'pending'].includes(data.status)) {
      throw new HttpsError('invalid-argument', 'New tenants must be Active or Pending.');
    }
    if (data.status === 'active' && !hasOfficialMoveInDate(input.moveInDate)) {
      throw new HttpsError(
        'invalid-argument',
        'An official move-in date is required before creating an Active tenant.',
      );
    }
    let account;
    try {
      ({ user: account } = await ensureTenantAuthAccount(getAuth(), {
        email: input.loginId,
        displayName: input.fullName,
      }));
    } catch (error) {
      if (error.code === 'auth/email-already-exists') {
        throw new HttpsError('already-exists', 'An account already uses this email.');
      }
      throw new HttpsError('internal', 'Could not create the tenant sign-in account.');
    }
    const tenantRef = db.doc(`tenants/${account.uid}`);
    const userRef = db.doc(`users/${account.uid}`);
    try {
      await runAdminTransaction(db, async (tx) => {
        const roomRef = db.doc(`rooms/${input.roomId}`);
        const [roomSnap, occupantSnap, userSnap, tenantSnap] = await Promise.all([
          tx.get(roomRef),
          tx.get(db.collection('tenants').where('roomId', '==', input.roomId)),
          tx.get(userRef),
          tx.get(tenantRef),
        ]);
        if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
        if (userSnap.exists || tenantSnap.exists) {
          throw new HttpsError('already-exists', 'This tenant account is already provisioned.');
        }
        const room = { id: roomSnap.id, ...roomSnap.data() };
        rejectRoomStatus(room.status);
        const bed = canonicalBedLabel(room.capacity, input.bedNumber);
        if (!bed) throw new HttpsError('failed-precondition', 'Selected bed is outside the room capacity.');
        const bedRef = bedAssignmentRef(db, room.id, bed);
        const reservationSnap = await tx.get(bedRef);
        if (reservationConflicts(reservationSnap.exists ? reservationSnap.data() : null, account.uid)) {
          throw new HttpsError('already-exists', 'That bed is already reserved.');
        }
        if (hasConflictingBedAssignment({
          tenants: occupantSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
          roomId: room.id, bedNumber: bed, tenantId: account.uid,
        })) {
          throw new HttpsError('already-exists', 'That bed is occupied by another tenant.');
        }
        const now = FieldValue.serverTimestamp();
        tx.create(userRef, {
          username: input.loginId,
          fullName: input.fullName,
          role: 'tenant',
          contactNumber: input.contactNumber,
          mustChangePassword: false,
          onboardingStatus: 'pending',
          createdAt: now,
        });
        tx.create(tenantRef, {
          ...tenantDocumentFields(input, room, bed, data.status),
          username: input.loginId,
          onboardingStatus: 'pending',
          createdAt: now,
        });
        tx.create(bedRef, {
          tenantId: account.uid,
          roomId: room.id,
          bedNumber: bed,
          assignedAt: now,
        });
        tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
      }, 'Tenant setup failed. No tenant records were committed; please retry.');
      return { tenantId: account.uid, email: input.loginId, onboardingStatus: 'pending' };
    } catch (error) {
      let profileAbsent = false;
      try { profileAbsent = !(await tenantRef.get()).exists; } catch (_) { /* preserve account if state is uncertain */ }
      if (profileAbsent) {
        try { await getAuth().deleteUser(account.uid); } catch (_) { /* preserve original failure */ }
      }
      if (error instanceof HttpsError) throw error;
      throw new HttpsError('aborted', 'Tenant setup failed. No tenant records were committed; please retry.');
    }
  }

  const tenantId = text(data.tenantId, 'Tenant', 150, true);
  const tenantRef = db.doc(`tenants/${tenantId}`);
  const userRef = db.doc(`users/${tenantId}`);
  return runAdminTransaction(db, async (tx) => {
    const currentSnap = await tx.get(tenantRef);
    if (!currentSnap.exists) throw new HttpsError('not-found', 'Tenant not found.');
    const current = currentSnap.data();
    if (!isKnownOrUnchangedLegacyValue(
      input.emergencyRelationship,
      current.emergencyRelationship,
      relationships,
    )) {
      throw new HttpsError('invalid-argument', 'Choose a valid emergency relationship.');
    }
    if (data.status !== current.status) {
      throw new HttpsError(
        'failed-precondition',
        'Tenant status must be changed through the dedicated lifecycle action.',
      );
    }
    if (!allowedTenantStatuses.has(current.status)) {
      throw new HttpsError('failed-precondition', 'The tenant has an invalid lifecycle status. Resolve it before editing.');
    }
    if (current.status === 'moved_out') {
      throw new HttpsError('failed-precondition', 'Moved-out tenant history is read-only.');
    }
    if (current.status === 'active' && !hasOfficialMoveInDate(input.moveInDate)) {
      throw new HttpsError(
        'failed-precondition',
        'An active tenant must have an official move-in date. Record it before saving.',
      );
    }
    const oldRoomId = typeof current.roomId === 'string' ? current.roomId : '';
    const oldBed = typeof current.bedNumber === 'string' ? current.bedNumber.trim() : '';
    if (!oldRoomId || !oldBed || typeof current.roomNumber !== 'string') {
      throw new HttpsError('failed-precondition', 'The tenant has an inconsistent current assignment. Resolve it first.');
    }
    const targetRoomRef = db.doc(`rooms/${input.roomId}`);
    const oldRoomRef = db.doc(`rooms/${oldRoomId}`);
    const [userSnap, targetRoomSnap, oldRoomSnap, targetOccupants] = await Promise.all([
      tx.get(userRef),
      tx.get(targetRoomRef),
      oldRoomId === input.roomId ? Promise.resolve(null) : tx.get(oldRoomRef),
      tx.get(db.collection('tenants').where('roomId', '==', input.roomId)),
    ]);
    if (!userSnap.exists || userSnap.data().role !== 'tenant') {
      throw new HttpsError('failed-precondition', 'Tenant account profile not found.');
    }
    if (!targetRoomSnap.exists) throw new HttpsError('not-found', 'Selected room not found.');
    const oldRoomSnapshot = oldRoomSnap || targetRoomSnap;
    if (!oldRoomSnapshot.exists) throw new HttpsError('failed-precondition', 'The existing room no longer exists.');
    const oldRoom = { id: oldRoomSnapshot.id, ...oldRoomSnapshot.data() };
    const oldCanonicalBed = canonicalBedLabel(oldRoom.capacity, oldBed);
    if (!oldCanonicalBed || oldRoom.roomNumber !== current.roomNumber ||
        roomStatusError(oldRoom.status, true)) {
      throw new HttpsError('failed-precondition', 'The tenant’s existing room/bed assignment is inconsistent.');
    }
    const targetRoom = { id: targetRoomSnap.id, ...targetRoomSnap.data() };
    const sameAssignment = oldRoomId === input.roomId && oldCanonicalBed.toLowerCase() === input.bedNumber.trim().toLowerCase();
    rejectRoomStatus(targetRoom.status, sameAssignment);
    const targetBed = canonicalBedLabel(targetRoom.capacity, input.bedNumber);
    if (!targetBed) throw new HttpsError('failed-precondition', 'Selected bed is outside the room capacity.');
    const oldBedRef = bedAssignmentRef(db, oldRoomId, oldCanonicalBed);
    const targetBedRef = bedAssignmentRef(db, targetRoom.id, targetBed);
    const [oldReservation, targetReservation, oldOccupants] = await Promise.all([
      tx.get(oldBedRef),
      oldBedRef.path === targetBedRef.path ? Promise.resolve(null) : tx.get(targetBedRef),
      oldRoomId === input.roomId
        ? Promise.resolve(targetOccupants)
        : tx.get(db.collection('tenants').where('roomId', '==', oldRoomId)),
    ]);
    const effectiveTargetReservation = targetReservation || oldReservation;
    if (oldReservation.exists && !reservationMatchesAssignment(oldReservation.data(), {
      tenantId, roomId: oldRoomId, bedNumber: oldCanonicalBed,
    })) {
      throw new HttpsError('failed-precondition', 'The tenant’s existing reservation belongs to another tenant.');
    }
    if (reservationConflicts(
      effectiveTargetReservation.exists ? effectiveTargetReservation.data() : null,
      tenantId,
    )) {
      throw new HttpsError('already-exists', 'That bed is already reserved.');
    }
    if (effectiveTargetReservation.exists && !reservationMatchesAssignment(effectiveTargetReservation.data(), {
      tenantId, roomId: targetRoom.id, bedNumber: targetBed,
    })) {
      throw new HttpsError('failed-precondition', 'The target bed reservation data is inconsistent.');
    }
    if (reservingTenantStatuses.has(current.status) && !reservationMatchesAssignment(oldReservation.data(), {
      tenantId, roomId: oldRoomId, bedNumber: oldCanonicalBed,
    })) {
      throw new HttpsError('failed-precondition', 'The tenant’s current bed reservation is missing. Resolve it before editing.');
    }
    const targetTenantRecords = targetOccupants.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    if (hasConflictingBedAssignment({
      tenants: targetTenantRecords, roomId: targetRoom.id, bedNumber: targetBed, tenantId,
    })) {
      throw new HttpsError('already-exists', 'That bed is occupied by another tenant.');
    }
    if (sameAssignment && reservingTenantStatuses.has(current.status) && !effectiveTargetReservation.exists) {
      throw new HttpsError('failed-precondition', 'The tenant’s reservation is missing.');
    }
    if (!sameAssignment && !reservingTenantStatuses.has(current.status)) {
      throw new HttpsError('failed-precondition', 'Inactive tenants cannot be reassigned. Reactivate through an approved workflow first.');
    }
    const oldTenantRecords = oldOccupants.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    if (hasConflictingBedAssignment({
      tenants: oldTenantRecords, roomId: oldRoomId, bedNumber: oldCanonicalBed, tenantId,
    })) {
      throw new HttpsError('failed-precondition', 'Another tenant record also claims the current bed. Resolve the conflict first.');
    }
    const fields = tenantDocumentFields(input, targetRoom, targetBed, current.status);
    tx.update(tenantRef, fields);
    tx.update(userRef, { fullName: input.fullName, contactNumber: input.contactNumber });
    if (!sameAssignment) {
      if (oldReservation.exists) tx.delete(oldBedRef);
      if (!effectiveTargetReservation.exists) {
        tx.create(targetBedRef, {
          tenantId,
          roomId: targetRoom.id,
          bedNumber: targetBed,
          assignedAt: FieldValue.serverTimestamp(),
        });
      }
      const roomsToBump = new Map([
        [oldRoomRef.path, oldRoomRef],
        [targetRoomRef.path, targetRoomRef],
      ]);
      for (const ref of roomsToBump.values()) {
        tx.update(ref, { assignmentVersion: FieldValue.increment(1) });
      }
    } else if (!reservingTenantStatuses.has(current.status) && oldReservation.exists) {
      tx.delete(oldBedRef);
      tx.update(oldRoomRef, { assignmentVersion: FieldValue.increment(1) });
    }
    return { tenantId };
  }, 'Could not update the tenant. Please retry.');
});

/**
 * Public callable. It accepts only the tenant-model application fields and
 * writes a server-generated pending record. Guests never receive Firestore
 * read or list access to guestApplications.
 */
exports.submitGuestApplication = onCall(async (request) => {
  const data = request.data;
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new HttpsError('invalid-argument', 'Application data is required.');
  }
  const submissionId = text(data.submissionId, 'Submission ID', 128, true);
  const applicationId = guestApplicationDocumentId(submissionId);
  if (!applicationId) {
    throw new HttpsError('invalid-argument', 'Submission ID is invalid. Please retry the application.');
  }
  const { submissionId: _submissionId, ...applicationFields } = data;
  const payload = applicationPayload(applicationFields);
  const db = getFirestore();
  const ip = request.rawRequest && request.rawRequest.ip;
  const ref = db.doc(`guestApplications/${applicationId}`);
  const limitRef = ip
    ? db.doc(`guestApplicationRateLimits/${crypto.createHash('sha256').update(ip).digest('hex')}`)
    : null;
  const result = await db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    if (existing.exists) {
      const prior = existing.data();
      const samePayload = Object.entries(payload).every(([key, value]) => prior[key] === value);
      if (!samePayload) {
        throw new HttpsError('already-exists', 'This submission ID was already used for different application details.');
      }
      return { alreadySubmitted: true };
    }

    let rateLimit = null;
    let rateLimitData = null;
    const now = Date.now();
    if (limitRef) {
      rateLimit = await tx.get(limitRef);
      const old = rateLimit.exists ? rateLimit.data() : {};
      const withinWindow = old.windowStartedAt &&
        now - old.windowStartedAt.toMillis() < 60 * 60 * 1000;
      const count = withinWindow ? (old.count || 0) : 0;
      if (count >= 8) {
        throw new HttpsError('resource-exhausted', 'Too many applications. Please try again later.');
      }
      rateLimitData = {
        count: count + 1,
        windowStartedAt: withinWindow ? old.windowStartedAt : new Date(now),
      };
    }

    tx.create(ref, {
      ...payload,
      status: 'pending',
      submittedAt: new Date(now),
      conversionState: 'not_started',
    });
    if (limitRef) tx.set(limitRef, rateLimitData);
    return { alreadySubmitted: false };
  });
  return { submitted: true, alreadySubmitted: result.alreadySubmitted };
});

/**
 * Admin-only move-in confirmation and tenant provisioning. Auth creation is
 * performed only after an application claim; Firestore rechecks occupancy and
 * atomically creates both profiles while linking the application.
 */
exports.convertGuestApplication = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  for (const key of Object.keys(data)) {
    if (!['applicationId', 'roomId', 'bedNumber', 'email', 'moveInDate'].includes(key)) {
      throw new HttpsError('invalid-argument', 'Unexpected conversion field.');
    }
  }
  const applicationId = text(data.applicationId, 'Application ID', 150, true);
  const roomId = text(data.roomId, 'Room', 150, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId) || !/^[A-Za-z0-9_-]+$/.test(roomId)) {
    throw new HttpsError('invalid-argument', 'Application or room identifier is invalid.');
  }
  const bedNumber = text(data.bedNumber, 'Bed', 20, true);
  const email = normalizeEmail(text(data.email, 'Tenant email', 254, true));
  if (!email) {
    throw new HttpsError('invalid-argument', 'Enter a valid tenant email address.');
  }
  const moveInDate = new Date(data.moveInDate);
  if (!isAllowedGuestMoveInDate(data.moveInDate)) {
    throw new HttpsError('invalid-argument', 'Choose a move-in date between 2020 and 2040.');
  }

  const appRef = db.doc(`guestApplications/${applicationId}`);
  const roomRef = db.doc(`rooms/${roomId}`);
  const firstSnap = await appRef.get();
  if (!firstSnap.exists) throw new HttpsError('not-found', 'Application not found.');
  const first = firstSnap.data();
  if (first.status === 'converted' && first.convertedTenantId) {
    return {
      tenantId: first.convertedTenantId,
      email: first.convertedEmail || first.email,
      alreadyConverted: true,
    };
  }
  if (!['pending', 'move_in_confirmed'].includes(first.status)) {
    throw new HttpsError('failed-precondition', 'This application cannot be converted.');
  }

  const roomSnap = await roomRef.get();
  if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
  const room = roomSnap.data();
  const capacity = Number(room.capacity);
  if (!Number.isInteger(capacity) || capacity < 1 || capacity > 500) {
    throw new HttpsError('failed-precondition', 'The selected room has invalid bed capacity.');
  }
  const validBeds = bedLabels(capacity);
  if (!validBeds.includes(bedNumber)) {
    throw new HttpsError('invalid-argument', 'Choose a bed in the selected room.');
  }
  const initialStatusError = roomAssignmentStatusError(room.status);
  if (initialStatusError === 'invalid') {
    throw new HttpsError('failed-precondition', 'The selected room has an invalid status.');
  }
  if (initialStatusError === 'maintenance') {
    throw new HttpsError('failed-precondition', 'This room is under maintenance.');
  }

  const token = crypto.randomUUID();
  const claimed = await db.runTransaction(async (tx) => {
    const snap = await tx.get(appRef);
    if (!snap.exists) throw new HttpsError('not-found', 'Application not found.');
    const app = snap.data();
    if (app.status === 'converted' && app.convertedTenantId) {
      return {
        alreadyConverted: true,
        tenantId: app.convertedTenantId,
        email: app.convertedEmail || app.email,
      };
    }
    if (!['pending', 'move_in_confirmed'].includes(app.status)) {
      throw new HttpsError('failed-precondition', 'This application cannot be converted.');
    }
    const lockAt = app.conversionStartedAt && app.conversionStartedAt.toMillis();
    if (app.conversionState === 'provisioning' && lockAt && Date.now() - lockAt < 15 * 60 * 1000) {
      throw new HttpsError('aborted', 'This application is already being converted.');
    }
    tx.update(appRef, {
      status: 'move_in_confirmed',
      conversionState: 'provisioning',
      conversionToken: token,
      conversionStartedAt: new Date(),
      convertedBy: request.auth.uid,
      convertedEmail: email,
      roomId,
      roomNumber: room.roomNumber || '',
      bedNumber,
      moveInDate,
      conversionError: null,
      updatedAt: new Date(),
    });
    return { alreadyConverted: false, authUid: app.provisioningAuthUid || null };
  });
  if (claimed.alreadyConverted) {
    return {
      tenantId: claimed.tenantId,
      email: claimed.email,
      alreadyConverted: true,
    };
  }

  const auth = getAuth();
  const authUid = claimed.authUid || `guest_${applicationId}`;
  let authCreated = false;
  let onboardingStatus = 'pending';
  let committed = false;
  try {
    let identity;
    try {
      identity = await ensureTenantAuthAccount(auth, {
        uid: authUid, email, displayName: first.fullName,
      });
    } catch (error) {
      if (error.code === 'auth/email-already-exists') {
        throw new HttpsError('already-exists', 'This email already has a DormEase account. Use another email.');
      }
      throw error;
    }
    authCreated = identity.created;
    if (!isEnabledAuthAccount(identity.user)) {
      throw new HttpsError(
        'failed-precondition',
        'This sign-in account is disabled. Enable it before completing tenant move-in.',
      );
    }
    onboardingStatus = hasPassword(identity.user) ? 'complete' : 'pending';

    await db.runTransaction(async (tx) => {
      const appSnap = await tx.get(appRef);
      if (!appSnap.exists || appSnap.data().conversionToken !== token ||
          appSnap.data().status !== 'move_in_confirmed') {
        throw new HttpsError('aborted', 'The application conversion claim expired.');
      }
      tx.update(appRef, { provisioningAuthUid: authUid, convertedEmail: email });
    });

    const conversion = await db.runTransaction(async (tx) => {
      const bedRef = db.doc(`roomBedAssignments/${roomId}_${bedNumber.toLowerCase()}`);
      const [appSnap, roomNow, occupants, userSnap, tenantSnap, bedSnap, emailProfiles] = await Promise.all([
        tx.get(appRef),
        tx.get(roomRef),
        tx.get(db.collection('tenants').where('roomId', '==', roomId)),
        tx.get(db.doc(`users/${authUid}`)),
        tx.get(db.doc(`tenants/${authUid}`)),
        tx.get(bedRef),
        tx.get(db.collection('users').where('username', '==', email)),
      ]);
      if (!appSnap.exists) throw new HttpsError('not-found', 'Application not found.');
      const app = appSnap.data();
      if (app.status === 'converted' && app.convertedTenantId === authUid) {
        return { alreadyConverted: true };
      }
      if (app.status !== 'move_in_confirmed' || app.conversionToken !== token) {
        throw new HttpsError('aborted', 'The application conversion claim expired.');
      }
      if (!roomNow.exists) throw new HttpsError('not-found', 'Room not found.');
      const currentStatusError = roomAssignmentStatusError(roomNow.data().status);
      if (currentStatusError === 'invalid') {
        throw new HttpsError('failed-precondition', 'The selected room has an invalid status.');
      }
      if (currentStatusError === 'maintenance') {
        throw new HttpsError('failed-precondition', 'This room is under maintenance.');
      }
      if (userSnap.exists || tenantSnap.exists) {
        throw new HttpsError('already-exists', 'A tenant profile already uses this account.');
      }
      if (emailProfiles.docs.some((doc) => doc.id !== authUid)) {
        throw new HttpsError('already-exists', 'A DormEase profile already uses this email.');
      }
      if (bedSnap.exists &&
          (!reservationMatchesAssignment(bedSnap.data(), {
            tenantId: authUid, roomId, bedNumber,
          }) || bedSnap.data().applicationId !== applicationId)) {
        throw new HttpsError('already-exists', 'That bed is already assigned.');
      }
      const currentCapacity = Number(roomNow.data().capacity);
      if (!Number.isInteger(currentCapacity) || currentCapacity < 1 || currentCapacity > 500) {
        throw new HttpsError('failed-precondition', 'The selected room has invalid bed capacity.');
      }
      const valid = bedLabels(currentCapacity);
      if (!valid.includes(bedNumber)) throw new HttpsError('failed-precondition', 'The selected bed is invalid.');
      const taken = occupants.docs.some((doc) => {
        const t = doc.data();
      return (t.status === 'active' || t.status === 'pending' ||
        t.status === 'temporary_away') &&
          String(t.bedNumber || '').toLowerCase() === bedNumber.toLowerCase();
      });
      if (taken) throw new HttpsError('already-exists', 'That bed was assigned to another tenant.');

      const serverTimestamp = FieldValue.serverTimestamp();
      tx.create(db.doc(`users/${authUid}`), {
        username: email,
        fullName: app.fullName,
        role: 'tenant',
        contactNumber: app.contactNumber || '',
        mustChangePassword: false,
        onboardingStatus,
        createdAt: serverTimestamp,
      });
      tx.create(db.doc(`tenants/${authUid}`), {
        fullName: app.fullName,
        username: email,
        applicationId,
        contactNumber: app.contactNumber || '',
        roomId,
        roomNumber: roomNow.data().roomNumber || '',
        bedNumber,
        moveInDate,
        status: 'active',
        province: '',
        city: '',
        barangay: '',
        street: '',
        address: app.address || '',
        emergencyName: app.emergencyName || '',
        emergencyRelationship: app.emergencyRelationship || '',
        emergencyNumber: app.emergencyNumber || '',
        onboardingStatus,
        createdAt: serverTimestamp,
      });
      tx.set(bedRef, {
        tenantId: authUid,
        applicationId,
        roomId,
        bedNumber,
        assignedAt: serverTimestamp,
      });
      // Serialize new reservations against room deletion/capacity changes.
      tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
      tx.update(appRef, {
        status: 'converted',
        conversionState: 'complete',
        convertedTenantId: authUid,
        onboardingStatus,
        convertedAt: serverTimestamp,
        updatedAt: serverTimestamp,
        provisioningAuthUid: FieldValue.delete(),
      });
      return { alreadyConverted: false };
    });
    committed = true;
    return {
      tenantId: authUid,
      email,
      alreadyConverted: conversion.alreadyConverted,
    };
  } catch (error) {
    const settled = await appRef.get().catch(() => null);
    if (settled && settled.exists && settled.data().status === 'converted' &&
        settled.data().convertedTenantId === authUid) {
      return {
        tenantId: authUid,
        email: settled.data().convertedEmail || email,
        alreadyConverted: true,
      };
    }
    let authDeleted = false;
    if (authCreated && !committed && settled && settled.exists &&
        settled.data().status !== 'converted') {
      try {
        await auth.deleteUser(authUid);
        authDeleted = true;
      } catch (_) {
        // Preserve the deterministic Auth UID so an Admin retry can recover it.
      }
    }
    await appRef.update({
      conversionState: 'failed',
      conversionError: error.code || 'internal',
      conversionFailedAt: new Date(),
      provisioningAuthUid:
        authDeleted ? FieldValue.delete() : authUid,
      updatedAt: new Date(),
    }).catch(() => {});
    if (error instanceof HttpsError) throw error;
    throw new HttpsError('internal', 'Tenant account setup failed. The application remains available for retry.');
  }
});
