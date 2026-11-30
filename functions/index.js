const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineBoolean, defineSecret, defineString } = require('firebase-functions/params');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore, FieldPath, FieldValue, Timestamp } = require('firebase-admin/firestore');
const crypto = require('crypto');
const { isAdminProfile, isEnabledAuthAccount } = require('./authorization');
const {
  staffAccessDenial,
  classifyStaffAuthLookupError,
  validateStaffAccountLink,
} = require('./staff_access');
const {
  resolveTenantLifecycleTransition,
  resolveLegacyTenantStatusRepair,
  hasOfficialMoveInDate,
  shouldReleaseTenantReservations,
  isMoveInDateDue,
  moveInDateInManila,
  manilaDateStart,
  resolveConvertedTenantActivation,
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
  tenantAssignmentConflicts,
  tenantReservationIntegrityError,
} = require('./room_bed_integrity');
const { ensureTenantAuthAccount, hasPassword } = require('./tenant_onboarding');
const {
  billStatusForProcessing,
  expectedProofMatches,
  rejectedProofRetryMatches,
  verifiedProofMatches,
  billLateFeePaid,
  billRentPaid,
  calculateLateFee,
  outstandingBalance,
  paymentAllocation,
} = require('./billing');
const {
  billingCycleForDate,
  billingCycleForMonth,
  isEligibleForCalendarBill,
  manilaParts,
} = require('./billing_cycle');
const { nextReceiptNumber } = require('./receipt_counter');
const { recordAdminActivity } = require('./admin_activity');
const {
  buildGuestApplicationConfirmationEmail,
  encryptConfirmationToken,
  decryptConfirmationToken,
  sendWithResend,
  resolveGuestEmailTransport,
  isGuestEmailProviderConfigured,
  sendWithGmailSmtp,
  resolveGuestEmailEmulatorDelivery,
  isApplicantReachableConfirmationBaseUrl,
  canSafelyRecoverUnencryptedGuestConfirmationToken,
  guestInvitationFailureReason,
} = require('./guest_application_email');
const {
  MAX_ROOM_BEDSPACES,
  bedspaceIdForLabel,
  expectedRoomBedspaces,
  hasBedspacePlanChanges,
  hasRoomManagementChanges,
  isRoomCapacityReduction,
  isCompleteBunkCapacityChange,
  planRoomBedspaceSync,
} = require('./bedspace_inventory');
const {
  ROOM_ID: ROOM_4_ID,
  TENANT_A_ID: ROOM_4_TENANT_A_ID,
  TENANT_B_ID: ROOM_4_TENANT_B_ID,
  planRoom4Reconciliation,
} = require('./room4_reconciliation');
const {
  confirmationDeadlineMillis,
  createConfirmationToken,
  hashConfirmationToken,
  confirmationTokenMatches,
  isConfirmationDeadlineExpired,
  isWithinSevenDayMoveInWindow,
  addCalendarDays,
  manilaCalendarDate,
} = require('./application_confirmation');
const {
  isAssignableMaintenanceStatus,
  shouldClearAdminFeedbackWhenStarting,
  canSubmitMaintenanceCompletion,
  isExactPendingMaintenanceSubmission,
  isExactMaintenanceReviewRetry,
} = require('./maintenance_status');
const {
  normalizeEmail,
  normalizePhilippineMobile,
  isValidNotFutureDateOnly,
  isAllowedGuestMoveInDate,
  guestApplicationDocumentId,
  isKnownOrUnchangedLegacyValue,
} = require('./input_validation');

initializeApp();

const resendApiKey = defineSecret('RESEND_API_KEY');
const guestConfirmationTokenEncryptionKey = defineSecret('GUEST_CONFIRMATION_TOKEN_ENCRYPTION_KEY');
const guestApplicationEmailFrom = defineString('GUEST_APPLICATION_EMAIL_FROM', { default: '' });
const guestApplicationConfirmationBaseUrl = defineString('GUEST_APPLICATION_CONFIRMATION_BASE_URL', { default: '' });
const enableGuestEmailDelivery = defineBoolean('ENABLE_GUEST_EMAIL_DELIVERY', { default: false });
const guestEmailTestRecipientAllowlist = defineString('GUEST_EMAIL_TEST_RECIPIENT_ALLOWLIST', { default: '' });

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
  const tenantName = String(tenant.fullName || '').trim();
  if (tenantName && authUser.displayName !== tenantName) {
    try {
      authUser = await getAuth().updateUser(tenantId, { displayName: tenantName });
    } catch (error) {
      console.warn('Tenant Auth display name sync failed.', {
        tenantId, code: error?.code || 'unknown',
      });
      throw new HttpsError('unavailable', 'Could not prepare the tenant account name for its password email. Please retry.');
    }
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

/**
 * Activates a Pending tenant only after validating their existing room and bed
 * claim in the same transaction as the lifecycle change. Scheduled activation
 * keeps the agreed date; an Admin early move-in records today's Manila date
 * while preserving the original schedule for history.
 */
async function activatePendingTenant(db, tenantId, { actorUid, now = new Date(), scheduled = false } = {}) {
  const tenantRef = db.doc(`tenants/${tenantId}`);
  const userRef = db.doc(`users/${tenantId}`);
  return runAdminTransaction(db, async (tx) => {
    const [tenantSnap, userSnap] = await Promise.all([
      tx.get(tenantRef), tx.get(userRef),
    ]);
    if (!tenantSnap.exists || !userSnap.exists || userSnap.data().role !== 'tenant') {
      throw new HttpsError('not-found', 'Tenant account was not found.');
    }
    const tenant = tenantSnap.data();
    if (tenant.status === 'active') return { status: 'active', alreadyApplied: true };
    if (tenant.status !== 'pending') {
      throw new HttpsError('failed-precondition', 'Only a Pending tenant can be activated.');
    }
    const scheduledMoveInDate = tenant.scheduledMoveInDate || tenant.moveInDate;
    if (!hasOfficialMoveInDate(scheduledMoveInDate)) {
      if (scheduled) return { status: 'pending', skipped: 'missing_move_in_date' };
      throw new HttpsError('failed-precondition', 'A valid scheduled move-in date is required before activation.');
    }
    const scheduledDate = moveInDateInManila(scheduledMoveInDate);
    if (scheduled && !isMoveInDateDue(scheduledMoveInDate, now)) {
      return { status: 'pending', skipped: 'move_in_date_not_reached' };
    }

    const roomId = typeof tenant.roomId === 'string' ? tenant.roomId : '';
    const bedNumber = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim() : '';
    if (!roomId || !bedNumber) {
      throw new HttpsError('failed-precondition', 'Tenant has no valid room and bed assignment.');
    }
    const roomRef = db.doc(`rooms/${roomId}`);
    const bedRef = bedAssignmentRef(db, roomId, bedNumber);
    const inventoryRef = persistentBedspaceRef(db, roomId, bedNumber);
    const [roomSnap, bedSnap, inventorySnap, occupantsSnap, tenantAssignmentsSnap] = await Promise.all([
      tx.get(roomRef),
      tx.get(bedRef),
      tx.get(inventoryRef),
      tx.get(db.collection('tenants').where('roomId', '==', roomId)),
      tx.get(db.collection('roomBedAssignments').where('tenantId', '==', tenantId)),
    ]);
    if (!roomSnap.exists) throw new HttpsError('failed-precondition', 'The assigned room no longer exists.');
    const room = roomSnap.data();
    const canonicalBed = canonicalBedLabel(room.capacity, bedNumber);
    if (!canonicalBed || room.roomNumber !== tenant.roomNumber ||
        roomAssignmentStatusError(room.status, true)) {
      throw new HttpsError('failed-precondition', 'Tenant room/bed assignment is inconsistent.');
    }
    if (!reservationMatchesAssignment(bedSnap.exists ? bedSnap.data() : null, {
      tenantId, roomId, bedNumber: canonicalBed,
    })) {
      throw new HttpsError('failed-precondition', 'The tenant bed reservation is missing or belongs to another tenant.');
    }
    const assignmentError = tenantReservationIntegrityError({
      reservations: tenantAssignmentsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
      tenantId, roomId, bedNumber: canonicalBed,
    });
    if (assignmentError) throw new HttpsError('failed-precondition', assignmentError);
    rejectUnavailableBedspace(inventorySnap, { roomId, bedNumber: canonicalBed });
    if (hasConflictingBedAssignment({
      tenants: occupantsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
      roomId, bedNumber: canonicalBed, tenantId,
    })) {
      throw new HttpsError('failed-precondition', 'Another tenant profile claims this bed. Resolve the assignment conflict before activation.');
    }

    const effectiveNow = new Date(now.getTime());
    const actualMoveInDate = scheduled
      ? scheduledMoveInDate
      : Timestamp.fromDate(manilaDateStart(moveInDateInManila(effectiveNow)));
    const action = scheduled ? 'scheduled_activation' : 'activate_now';
    tx.update(tenantRef, {
      status: 'active',
      moveInDate: actualMoveInDate,
      scheduledMoveInDate,
      activatedAt: FieldValue.serverTimestamp(),
      activatedBy: actorUid || 'scheduled_move_in',
      activationSource: scheduled ? 'scheduled_move_in' : 'admin_early_move_in',
      lifecycleEvents: FieldValue.arrayUnion({ type: action, occurredAt: Timestamp.fromDate(effectiveNow) }),
    });
    tx.update(userRef, { tenantAccessDisabled: false });
    return {
      status: 'active',
      alreadyApplied: false,
      moveInDate: actualMoveInDate,
      scheduledMoveInDate,
      activationSource: scheduled ? 'scheduled_move_in' : 'admin_early_move_in',
    };
  }, 'Could not activate the tenant. Verify the move-in date and assignment, then retry.');
}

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

  if (action === 'activate') {
    const result = await activatePendingTenant(db, tenantId, {
      actorUid: request.auth.uid,
      now: new Date(),
      scheduled: false,
    });
    if (!result.alreadyApplied) await logActivity(db, request, {
      type: 'tenant_activate_now',
      title: 'Tenant activated',
      description: 'Admin confirmed the tenant arrived and activated the existing room/bed assignment.',
      subjectType: 'tenant',
      subjectId: tenantId,
    });
    return { status: result.status, alreadyApplied: result.alreadyApplied };
  }

  const tenantRef = db.doc(`tenants/${tenantId}`);
  const userRef = db.doc(`users/${tenantId}`);
  const result = await runAdminTransaction(db, async (tx) => {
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
      return { status: lifecycleTransition.status, alreadyApplied: true };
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
    const [roomSnap, bedSnap, assignedTenants, tenantAssignmentsSnap] = await Promise.all([
      tx.get(roomRef),
      tx.get(bedRef),
      tx.get(db.collection('tenants').where('roomId', '==', roomId)),
      tx.get(db.collection('roomBedAssignments').where('tenantId', '==', tenantId)),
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

    if (!shouldReleaseTenantReservations({ operation: 'lifecycle', action })) {
      const assignmentError = tenantReservationIntegrityError({
        reservations: tenantAssignmentsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
        tenantId,
        roomId,
        bedNumber,
      });
      if (assignmentError) throw new HttpsError('failed-precondition', assignmentError);
    }

    const nextStatus = lifecycleTransition.status;
    const event = { type: action, occurredAt: Timestamp.now() };
    const tenantUpdate = {
      status: nextStatus,
      lifecycleEvents: FieldValue.arrayUnion(event),
    };
    if (shouldReleaseTenantReservations({ operation: 'lifecycle', action })) {
      const reservationDocs = tenantAssignmentsSnap.docs;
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
  if (!result.alreadyApplied) await logActivity(db, request, {
    type: `tenant_${action}`, title: `Tenant ${action.replaceAll('_', ' ')}`,
    description: `Tenant lifecycle changed to ${result.status.replaceAll('_', ' ')}.`,
    subjectType: 'tenant', subjectId: tenantId,
  });
  return result;
});

/** Backend-authoritative date-only Pending → Active processing (Manila date). */
exports.activateScheduledPendingTenants = onSchedule({
  schedule: 'every 15 minutes',
  timeZone: 'Asia/Manila',
}, async () => {
  const db = getFirestore();
  const now = new Date();
  let cursor = null;
  let checked = 0;
  let activated = 0;
  let skipped = 0;
  let failed = 0;

  do {
    let query = db.collection('tenants')
      .where('status', '==', 'pending')
      .orderBy(FieldPath.documentId())
      .limit(200);
    if (cursor) query = query.startAfter(cursor);
    const snapshot = await query.get();
    if (snapshot.empty) break;
    cursor = snapshot.docs[snapshot.docs.length - 1];
    checked += snapshot.size;

    for (const tenantDoc of snapshot.docs) {
      const tenant = tenantDoc.data();
      const scheduledMoveInDate = tenant.scheduledMoveInDate || tenant.moveInDate;
      if (!hasOfficialMoveInDate(scheduledMoveInDate) ||
          !isMoveInDateDue(scheduledMoveInDate, now)) {
        skipped++;
        if (!hasOfficialMoveInDate(scheduledMoveInDate)) {
          console.warn('Pending tenant activation skipped: missing or invalid scheduled move-in date.', {
            tenantId: tenantDoc.id,
          });
        }
        continue;
      }
      try {
        const result = await activatePendingTenant(db, tenantDoc.id, {
          now,
          scheduled: true,
        });
        if (result.status === 'active' && !result.alreadyApplied) {
          activated++;
          await recordAdminActivity(db, {
            type: 'tenant_scheduled_activation',
            title: 'Tenant automatically activated',
            description: 'Scheduled move-in date was reached and the existing assignment was validated.',
            actorUid: 'system:scheduled-move-in',
            actorRole: 'system',
            subjectType: 'tenant',
            subjectId: tenantDoc.id,
            occurredAt: FieldValue.serverTimestamp(),
          });
        } else {
          skipped++;
        }
      } catch (error) {
        failed++;
        console.error('Pending tenant activation skipped after validation failure.', {
          tenantId: tenantDoc.id,
          code: error && error.code,
          message: error && error.message,
        });
      }
    }
  } while (cursor);

  console.info('Scheduled Pending tenant activation completed.', {
    checked, activated, skipped, failed,
  });
  return { checked, activated, skipped, failed };
});

/** Expire guest reservations after their agreed date, and sweep missed confirmations. */
exports.expireGuestApplications = onSchedule({
  schedule: 'every 15 minutes',
  timeZone: 'Asia/Manila',
}, async () => {
  const db = getFirestore();
  const nowMillis = Date.now();
  const totals = { checked: 0, expired: 0, released: 0, reviewRequired: 0, failed: 0 };
  for (const status of ['approved_awaiting_confirmation', 'confirmed_awaiting_move_in']) {
    let cursor = null;
    do {
      let query = db.collection('guestApplications')
        .where('status', '==', status)
        .orderBy(FieldPath.documentId())
        .limit(200);
      if (cursor) query = query.startAfter(cursor);
      const snapshot = await query.get();
      if (snapshot.empty) break;
      cursor = snapshot.docs[snapshot.docs.length - 1];
      totals.checked += snapshot.size;
      for (const applicationDoc of snapshot.docs) {
        try {
          const result = status === 'approved_awaiting_confirmation'
            ? await expireGuestApplicationIfDue(db, applicationDoc.id, nowMillis)
            : await expireConfirmedGuestApplicationIfDue(db, applicationDoc.id, nowMillis);
          if (result.expired) totals.expired++;
          if (result.claimReleased) totals.released++;
          if (result.reviewRequired) totals.reviewRequired++;
        } catch (error) {
          totals.failed++;
          console.error('Guest application expiration skipped after validation failure.', {
            applicationId: applicationDoc.id,
            status,
            code: error && error.code,
            message: error && error.message,
          });
        }
      }
    } while (cursor);
  }
  console.info('Scheduled Guest Application expiration completed.', totals);
  return totals;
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
  'firstName',
  'middleName',
  'lastName',
  'gender',
  'dateOfBirth',
  'email',
  'contactNumber',
  'province',
  'city',
  'barangay',
  'street',
  'emergencyName',
  'emergencyRelationship',
  'emergencyNumber',
  'preferredRoomId',
  'preferredPosition',
  'acceptedRules',
  'acceptedRulesVersion',
]);
const acceptedGuestRulesVersion = 'dormease_rules_current_v1';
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
  const firstName = text(data.firstName, 'First name', 60, true);
  const middleName = text(data.middleName, 'Middle name', 60);
  const lastName = text(data.lastName, 'Last name', 60, true);
  const fullName = [firstName, middleName, lastName].filter(Boolean).join(' ');
  if (fullName.length < 2 || fullName.length > 120) {
    throw new HttpsError('invalid-argument', 'Enter a valid name.');
  }
  const gender = text(data.gender, 'Gender', 32, true);
  if (!['female', 'male', 'prefer_not_to_say'].includes(gender)) {
    throw new HttpsError('invalid-argument', 'Select a valid gender option.');
  }
  const dateOfBirth = text(data.dateOfBirth, 'Date of birth', 10, true);
  if (!isValidNotFutureDateOnly(dateOfBirth)) {
    throw new HttpsError('invalid-argument', 'Enter a valid date of birth that is not in the future.');
  }
  const email = normalizeEmail(text(data.email, 'Email', 254, true));
  if (!email) {
    throw new HttpsError('invalid-argument', 'Enter a valid email address.');
  }
  const contactNumber = normalizePhilippineMobile(text(data.contactNumber, 'Contact number', 32, true));
  if (!contactNumber) throw new HttpsError('invalid-argument', 'Enter a valid Philippine mobile number.');
  const province = text(data.province, 'Province', 120, true);
  const city = text(data.city, 'City / Municipality', 120, true);
  const barangay = text(data.barangay, 'Barangay', 120, true);
  const street = text(data.street, 'Street / Purok / House number', 200);
  const emergencyName = text(data.emergencyName, 'Emergency contact name', 120, true);
  const emergencyRelationship = text(data.emergencyRelationship, 'Emergency relationship', 32, true);
  const emergencyNumber = text(data.emergencyNumber, 'Emergency contact number', 32, true);
  if (!relationships.has(emergencyRelationship) || !emergencyRelationship) {
    throw new HttpsError('invalid-argument', 'Choose a valid emergency relationship.');
  }
  const normalizedEmergencyNumber = normalizePhilippineMobile(emergencyNumber);
  if (!normalizedEmergencyNumber) {
    throw new HttpsError('invalid-argument', 'Enter a valid Philippine emergency contact number.');
  }
  const preferredRoomId = text(data.preferredRoomId, 'Preferred room', 150, true);
  if (preferredRoomId.includes('/')) {
    throw new HttpsError('invalid-argument', 'Preferred room is invalid.');
  }
  const preferredPosition = text(data.preferredPosition, 'Preferred bunk position', 8, true);
  if (!['upper', 'lower'].includes(preferredPosition)) {
    throw new HttpsError('invalid-argument', 'Select Upper or Lower.');
  }
  if (data.acceptedRules !== true ||
      data.acceptedRulesVersion !== acceptedGuestRulesVersion) {
    throw new HttpsError('failed-precondition', 'Read and accept the current Rules and Regulations before submitting.');
  }
  const address = [street, barangay, city, province].filter(Boolean).join(', ');
  return {
    fullName,
    firstName,
    middleName,
    lastName,
    gender,
    dateOfBirth,
    email,
    contactNumber,
    address,
    province,
    city,
    barangay,
    street,
    emergencyName,
    emergencyRelationship,
    emergencyNumber: normalizedEmergencyNumber,
    preferredRoomId,
    preferredPosition,
    acceptedRules: true,
    acceptedRulesVersion: acceptedGuestRulesVersion,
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

  const result = await db.runTransaction(async (tx) => {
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
  if (!result.alreadyAssigned) await logActivity(db, request, {
    type: 'maintenance_assigned', title: 'Maintenance assigned',
    description: `Work order assigned to Staff ${staffId}.`,
    subjectType: 'maintenance', subjectId: jobId,
  });
  return result;
});

/** Self-only access check before routing into the Staff application. */
exports.verifyStaffPortalAccess = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const uid = request.auth.uid;
  const db = getFirestore();
  const userSnap = await db.doc(`users/${uid}`).get();
  const profile = userSnap.exists ? userSnap.data() : null;
  const staffId = profile?.staffId;
  const staffSnap = typeof staffId === 'string' && staffId
    ? await db.doc(`staff/${staffId}`).get()
    : null;
  let authUser = null;
  try {
    authUser = await getAuth().getUser(uid);
  } catch (error) {
    if (error.code !== 'auth/user-not-found') {
      throw new HttpsError('internal', 'Could not verify Staff sign-in status.');
    }
  }
  const denial = staffAccessDenial({
    uid,
    profile,
    staff: staffSnap?.exists ? staffSnap.data() : null,
    authUser,
  });
  if (denial) throw new HttpsError('permission-denied', denial);
  const staff = staffSnap.data();
  return {
    authorized: true,
    staff: {
      staffId,
      fullName: staff.fullName || '',
      position: staff.position || '',
      phone: staff.phone || '',
      status: staff.status,
      email: authUser.email || staff.accountEmail || '',
    },
  };
});

/** Link an existing Auth account to an Admin-managed staff record. */
exports.linkStaffAccount = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['staffId', 'email'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Staff account link data is invalid.');
  }
  const staffId = text(data.staffId, 'Staff', 150, true);
  if (!/^[A-Za-z0-9_-]+$/.test(staffId)) {
    throw new HttpsError('invalid-argument', 'Staff identifier is invalid.');
  }
  const email = normalizeEmail(text(data.email, 'Email', 254, true));
  if (!email) {
    throw new HttpsError('invalid-argument', 'Enter a valid Staff account email.');
  }
  const staffRef = db.doc(`staff/${staffId}`);
  const staffSnap = await staffRef.get();
  if (!staffSnap.exists) throw new HttpsError('not-found', 'Staff record not found.');
  if (staffSnap.data().status !== 'active') {
    throw new HttpsError('failed-precondition', 'Activate this Staff profile before linking a sign-in account.');
  }
  if (staffSnap.data().deletionState === 'pending') {
    throw new HttpsError('failed-precondition', 'This Staff account is being deleted. Retry deletion instead of editing or linking it.');
  }
  let authUser;
  try {
    authUser = await getAuth().getUserByEmail(email);
  } catch (error) {
    const mapped = classifyStaffAuthLookupError(error);
    if (error?.code !== 'auth/user-not-found') {
      console.warn('Staff Auth account lookup failed.', {
        staffId,
        code: error?.code || 'unknown',
        mappedCode: mapped.code,
      });
    }
    throw new HttpsError(mapped.code, mapped.message);
  }
  if (!isEnabledAuthAccount(authUser)) {
    throw new HttpsError(
      'failed-precondition',
      'This Firebase account is disabled. Enable it or choose another account before linking.',
    );
  }
  const uid = authUser.uid;
  const userRef = db.doc(`users/${uid}`);
  const linkResult = await db.runTransaction(async (tx) => {
    const tenantRef = db.doc(`tenants/${uid}`);
    const [currentStaff, currentUser, tenantProfile, existingStaffByUid] = await Promise.all([
      tx.get(staffRef),
      tx.get(userRef),
      tx.get(tenantRef),
      tx.get(db.collection('staff').where('authUid', '==', uid)),
    ]);
    const plan = validateStaffAccountLink({
      staffId,
      staff: currentStaff.exists ? currentStaff.data() : null,
      uid,
      email,
      userProfile: currentUser.exists ? currentUser.data() : null,
      tenantExists: tenantProfile.exists,
      otherStaffIdsWithUid: existingStaffByUid.docs.map((doc) => doc.id),
    });
    if (plan.error) {
      throw new HttpsError(plan.error.code, plan.error.message, plan.error.details);
    }
    if (!plan.alreadyLinked) {
      tx.set(userRef, plan.userDocUpdate, { merge: true });
      tx.update(staffRef, plan.staffDocUpdate);
    }
    return { alreadyLinked: plan.alreadyLinked };
  });
  if (!linkResult.alreadyLinked) {
    await logActivity(db, request, {
      type: 'staff_account_linked', title: 'Staff sign-in account linked',
      description: `A sign-in account was linked to Staff ${staffId}.`,
      subjectType: 'staff', subjectId: staffId,
    });
  }
  const staffName = String(staffSnap.data().fullName || '').trim();
  if (staffName && authUser.displayName !== staffName) {
    try {
      await getAuth().updateUser(uid, { displayName: staffName });
    } catch (error) {
      console.warn('Staff Auth display name sync failed.', {
        staffId, uid, code: error?.code || 'unknown',
      });
      throw new HttpsError('unavailable', 'The Staff account is linked, but its display name could not be updated. Retry account setup.');
    }
  }
  return { staffId, uid, email, alreadyLinked: linkResult.alreadyLinked };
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
  await logActivity(db, request, {
    type: 'staff_created', title: 'Staff profile added',
    description: `Staff profile created for ${fullName}.`,
    subjectType: 'staff', subjectId: staffRef.id,
  });
  return { staffId: staffRef.id };
});

/** Creates or safely links a Staff Auth identity to an Admin-managed profile. */
exports.provisionStaffAccount = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  if (Object.keys(request.data || {}).some((key) => !['staffId', 'email'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Staff account data is invalid.');
  }
  const staffId = text(request.data?.staffId, 'Staff', 150, true);
  if (!/^[A-Za-z0-9_-]+$/.test(staffId)) {
    throw new HttpsError('invalid-argument', 'Staff identifier is invalid.');
  }
  const email = normalizeEmail(text(request.data?.email, 'Email', 254, true));
  if (!email) throw new HttpsError('invalid-argument', 'Enter a valid Staff account email.');
  const staffRef = db.doc(`staff/${staffId}`);
  const staffSnap = await staffRef.get();
  if (!staffSnap.exists) throw new HttpsError('not-found', 'Staff record not found.');
  if (staffSnap.data().status !== 'active' || staffSnap.data().deletionState === 'pending') {
    throw new HttpsError('failed-precondition', 'Only active Staff profiles can receive a sign-in account.');
  }
  if (staffSnap.data().authUid && staffSnap.data().accountEmail !== email) {
    throw new HttpsError('already-exists', 'This Staff profile is already linked to another account.');
  }
  let authUser;
  let accountCreated = false;
  try {
    authUser = await getAuth().getUserByEmail(email);
  } catch (error) {
    if (error?.code !== 'auth/user-not-found') {
      const mapped = classifyStaffAuthLookupError(error);
      console.warn('Staff Auth account lookup failed.', {
        staffId, code: error?.code || 'unknown', mappedCode: mapped.code,
      });
      throw new HttpsError(mapped.code, mapped.message);
    }
    try {
      // Auth requires a password for email/password accounts. This random
      // value is neither returned nor persisted; the Staff member replaces it
      // through Firebase Auth's password setup email.
      authUser = await getAuth().createUser({
        email,
        displayName: staffSnap.data().fullName,
        password: crypto.randomBytes(32).toString('base64url'),
      });
      accountCreated = true;
    } catch (createError) {
      // A concurrent setup may have created this email after the lookup.
      if (createError?.code === 'auth/email-already-exists') {
        try {
          authUser = await getAuth().getUserByEmail(email);
        } catch (lookupError) {
          const mapped = classifyStaffAuthLookupError(lookupError);
          throw new HttpsError(mapped.code, mapped.message);
        }
      } else {
        console.warn('Staff Auth account creation failed.', {
          staffId, code: createError?.code || 'unknown',
        });
        throw new HttpsError('unavailable', 'Could not create the Staff sign-in account. Please try again.');
      }
    }
  }
  if (!isEnabledAuthAccount(authUser)) {
    throw new HttpsError('failed-precondition',
      'This Firebase account is disabled. Enable it or choose another account before linking.');
  }
  const userRef = db.doc(`users/${authUser.uid}`);
  let linkResult;
  try {
    linkResult = await db.runTransaction(async (tx) => {
      const [currentStaff, currentUser, tenantProfile, existingStaffByUid] = await Promise.all([
        tx.get(staffRef),
        tx.get(userRef),
        tx.get(db.doc(`tenants/${authUser.uid}`)),
        tx.get(db.collection('staff').where('authUid', '==', authUser.uid)),
      ]);
      const plan = validateStaffAccountLink({
        staffId,
        staff: currentStaff.exists ? currentStaff.data() : null,
        uid: authUser.uid,
        email,
        userProfile: currentUser.exists ? currentUser.data() : null,
        tenantExists: tenantProfile.exists,
        otherStaffIdsWithUid: existingStaffByUid.docs.map((doc) => doc.id),
      });
      if (plan.error) {
        throw new HttpsError(plan.error.code, plan.error.message, plan.error.details);
      }
      if (!plan.alreadyLinked) {
        tx.set(userRef, plan.userDocUpdate, { merge: true });
        tx.update(staffRef, plan.staffDocUpdate);
      }
      return { alreadyLinked: plan.alreadyLinked };
    });
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error('Staff Auth account exists but profile linking failed.', {
      staffId, uid: authUser.uid, code: error?.code || 'unknown',
    });
    // Keep an Auth account created above. A retry can find and link that same
    // identity rather than creating a second one or invalidating its setup.
    throw new HttpsError('unavailable', 'The Staff account exists, but its profile could not be linked. Please retry setup.');
  }
  if (!linkResult.alreadyLinked) {
    await logActivity(db, request, {
      type: 'staff_account_created', title: 'Staff sign-in account set up',
      description: `A sign-in account was linked to Staff ${staffId}.`,
      subjectType: 'staff', subjectId: staffId,
    });
  }
  const staffName = String(staffSnap.data().fullName || '').trim();
  if (staffName && authUser.displayName !== staffName) {
    try {
      await getAuth().updateUser(authUser.uid, { displayName: staffName });
    } catch (error) {
      console.warn('Staff Auth display name sync failed.', {
        staffId, uid: authUser.uid, code: error?.code || 'unknown',
      });
      throw new HttpsError('unavailable', 'The Staff account is linked, but its display name could not be updated. Retry account setup.');
    }
  }
  return {
    staffId, uid: authUser.uid, email,
    alreadyLinked: linkResult.alreadyLinked,
    accountCreated,
  };
});

/** Returns only work assigned to the authenticated, active Staff profile. */
exports.getMyAssignedMaintenance = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  if (request.data && Object.keys(request.data).length > 0) {
    throw new HttpsError('invalid-argument', 'This request does not accept parameters.');
  }
  const { db, staffId } = await requireActiveStaff(request.auth.uid);
  const snapshot = await db.collection('maintenance')
    .where('assignedTo', '==', staffId)
    .get();
  const isoDate = (value) => {
    if (!value) return null;
    const date = value instanceof Date ? value : value.toDate?.();
    return date instanceof Date && !Number.isNaN(date.getTime())
      ? date.toISOString() : null;
  };
  const jobs = snapshot.docs.map((doc) => {
    const data = doc.data();
    return {
      id: doc.id,
      tenantId: data.tenantId || '',
      tenantName: data.tenantName || '',
      roomNumber: data.roomNumber || '',
      category: data.category || '',
      description: data.description || '',
      status: data.status || 'pending',
      priority: data.priority || 'routine',
      internal: data.internal === true,
      aiSuggested: data.aiSuggested || null,
      photoUrl: data.photoUrl || null,
      assignedTo: staffId,
      assignedName: data.assignedName || null,
      completionNotes: data.completionNotes || null,
      completionPhotoUrl: data.completionPhotoUrl || null,
      adminFeedback: data.adminFeedback || null,
      createdAt: isoDate(data.createdAt),
      assignedAt: isoDate(data.assignedAt),
      workStartedAt: isoDate(data.workStartedAt),
      completionSubmittedAt: isoDate(data.completionSubmittedAt),
      reviewedAt: isoDate(data.reviewedAt),
      resolvedAt: isoDate(data.resolvedAt),
    };
  });
  return { jobs };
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
  const result = await db.runTransaction(async (tx) => {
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
  await logActivity(db, request, {
    type: 'staff_updated', title: 'Staff profile updated',
    description: `Staff ${staffId} profile or status was updated.`,
    subjectType: 'staff', subjectId: staffId,
  });
  return result;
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
  const result = await db.runTransaction(async (tx) => {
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
      ...(shouldClearAdminFeedbackWhenStarting(job.status)
        ? { adminFeedback: FieldValue.delete() }
        : {}),
    });
    return { status: 'in_progress', alreadyStarted: false };
  });
  if (!result.alreadyStarted) await logActivity(db, request, {
    type: 'maintenance_started', title: 'Maintenance work started',
    description: `Assigned work was started by Staff ${staffId}.`,
    subjectType: 'maintenance', subjectId: jobId,
    actorRole: 'staff',
  });
  return result;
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
  const result = await db.runTransaction(async (tx) => {
    const [snap, staffSnap] = await Promise.all([tx.get(jobRef), tx.get(staffRef)]);
    if (!staffSnap.exists || staffSnap.data().status !== 'active' || staffSnap.data().authUid !== request.auth.uid) {
      throw new HttpsError('permission-denied', 'This Staff account is inactive or no longer linked.');
    }
    if (!snap.exists) throw new HttpsError('not-found', 'Maintenance job not found.');
    const job = snap.data();
    if (job.assignedTo !== staffId) throw new HttpsError('permission-denied', 'This job is assigned to another Staff member.');
    if (job.status === 'pending_admin_verification') {
      if (isExactPendingMaintenanceSubmission(
        job,
        request.auth.uid,
        notes,
        photoUrl,
      )) {
        return { status: 'pending_admin_verification', alreadySubmitted: true };
      }
      throw new HttpsError(
        'failed-precondition',
        'This job already has a completion submission awaiting Admin review.',
      );
    }
    if (!canSubmitMaintenanceCompletion(job.status)) {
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
  if (!result.alreadySubmitted) await logActivity(db, request, {
    type: 'maintenance_submitted', title: 'Completion submitted for review',
    description: `Staff ${staffId} submitted completion evidence for review.`,
    subjectType: 'maintenance', subjectId: jobId,
    actorRole: 'staff',
  });
  return result;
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
  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(jobRef);
    if (!snap.exists) throw new HttpsError('not-found', 'Maintenance job not found.');
    const job = snap.data();
    if (isExactMaintenanceReviewRetry(
      job,
      request.auth.uid,
      decision,
      feedback,
    )) {
      return { status: job.status, alreadyReviewed: true };
    }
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
  if (!result.alreadyReviewed) await logActivity(db, request, {
    type: decision === 'approve' ? 'maintenance_approved' : 'maintenance_correction_requested',
    title: decision === 'approve' ? 'Maintenance completion approved' : 'Correction requested',
    description: decision === 'approve'
      ? 'Admin approved the submitted maintenance completion.'
      : 'Admin requested corrections to the maintenance completion.',
    subjectType: 'maintenance', subjectId: jobId,
  });
  return result;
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
  await logActivity(db, request, {
    type: 'maintenance_created', title: 'Maintenance work order created',
    description: `Work order created for Room ${roomId}.`,
    subjectType: 'maintenance', subjectId: result.jobId,
  });
  return { ...result, ticket: `MR-${result.jobId.substring(0, 5).toUpperCase()}` };
});

async function runAdminTransaction(db, worker, fallbackMessage, diagnosticContext = null) {
  try {
    return await db.runTransaction(worker);
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    if (error.code === 'aborted' || error.code === 10) {
      throw new HttpsError('aborted', 'Concurrent room or tenant changes detected. Reload and retry.');
    }
    if (diagnosticContext) {
      console.error('Admin transaction failed.', {
        operation: diagnosticContext.operation,
        requestId: diagnosticContext.requestId,
        code: error && error.code,
        name: error && error.name,
        message: error && error.message,
        stack: error && error.stack,
      });
      throw new HttpsError(
        'internal',
        `${fallbackMessage} Reference: ${diagnosticContext.requestId}`,
        { requestId: diagnosticContext.requestId },
      );
    }
    throw new HttpsError('internal', fallbackMessage);
  }
}

async function logActivity(db, request, activity) {
  return recordAdminActivity(db, {
    ...activity,
    actorUid: (request.auth && request.auth.uid) || activity.actorUid,
    actorRole: activity.actorRole || (request.auth ? 'admin' : 'guest'),
    occurredAt: FieldValue.serverTimestamp(),
  });
}

exports.getRecentAdminActivity = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const snapshot = await db.collection('adminActivity')
    .orderBy('occurredAt', 'desc')
    .limit(30)
    .get();
  return {
    events: snapshot.docs.map((document) => {
      const event = document.data();
      return {
        id: document.id,
        type: event.type,
        title: event.title,
        description: event.description,
        actorUid: event.actorUid,
        actorRole: event.actorRole,
        subjectType: event.subjectType,
        subjectId: event.subjectId,
        occurredAtMillis: event.occurredAt?.toMillis?.() ?? null,
      };
    }),
  };
});

/** Public room lookup returns an explicit allowlist and no tenant/claim identifiers. */
async function publicRoomDetails(db, roomSnap) {
  if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
  const room = roomSnap.data();
  if (roomAssignmentStatusError(room.status, true) ||
      typeof room.roomNumber !== 'string' || !room.roomNumber.trim() ||
      !Number.isInteger(room.capacity) || room.capacity < 1 || room.capacity > 500) {
    throw new HttpsError('failed-precondition', 'This room page is not available.');
  }

  const roomId = roomSnap.id;
  const [inventorySnap, tenantsSnap, assignmentsSnap] = await Promise.all([
    db.collection('bedspaces').where('roomId', '==', roomId).get(),
    db.collection('tenants').where('roomId', '==', roomId).get(),
    db.collection('roomBedAssignments').where('roomId', '==', roomId).get(),
  ]);
  const expectedLabels = bedLabels(room.capacity);
  const inventoryByLabel = new Map();
  let inventoryInitialized = inventorySnap.size === room.capacity;
  for (const doc of inventorySnap.docs) {
    const item = doc.data();
    const label = typeof item.legacyBedNumber === 'string'
      ? item.legacyBedNumber.trim().toLowerCase() : '';
    const index = expectedLabels.findIndex((value) => value.toLowerCase() === label);
    const expectedId = index < 0 ? '' :
      `${roomId}__bunk_${Math.floor(index / 2) + 1}_${index % 2 === 0 ? 'upper' : 'lower'}`;
    if (index < 0 || doc.id !== expectedId || item.roomId !== roomId ||
        item.roomNumber !== room.roomNumber ||
        item.bunkNumber !== Math.floor(index / 2) + 1 ||
        item.position !== (index % 2 === 0 ? 'upper' : 'lower') ||
        !['available', 'unavailable', 'pending_application', 'reserved'].includes(item.status) ||
        (['pending_application', 'reserved'].includes(item.status)
          ? typeof item.applicationId !== 'string' || !item.applicationId.trim() || item.tenantId != null
          : item.applicationId != null || item.tenantId != null) ||
        inventoryByLabel.has(label)) {
      inventoryInitialized = false;
      continue;
    }
    inventoryByLabel.set(label, item);
  }
  if (expectedLabels.some((label) => !inventoryByLabel.has(label.toLowerCase()))) {
    inventoryInitialized = false;
  }

  const assignmentDocs = assignmentsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
  const tenantDocs = tenantsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }))
    .filter((tenant) => reservingTenantStatuses.has(tenant.status));
  const claimsByLabel = new Map(expectedLabels.map((label) => [label.toLowerCase(), new Map()]));
  const labelByOwner = new Map();
  let availabilityReliable = inventoryInitialized;
  for (const tenant of tenantDocs) {
    let label = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim().toLowerCase() : '';
    if (!label) {
      const matches = assignmentDocs.filter((item) => item.tenantId === tenant.id);
      if (matches.length === 1 && typeof matches[0].bedNumber === 'string') {
        label = matches[0].bedNumber.trim().toLowerCase();
      }
    }
    const claims = claimsByLabel.get(label);
    if (!claims) {
      availabilityReliable = false;
      continue;
    }
    const tenantAssignments = assignmentDocs.filter((item) => item.tenantId === tenant.id);
    if (tenantAssignments.length !== 1 ||
        tenantAssignments[0].roomId !== roomId ||
        String(tenantAssignments[0].bedNumber || '').trim().toLowerCase() !== label) {
      // A profile alone is not enough to publish an exact active-occupancy
      // count or offer nearby spaces when its assignment ledger disagrees.
      availabilityReliable = false;
    }
    if (labelByOwner.has(tenant.id) && labelByOwner.get(tenant.id) !== label) {
      availabilityReliable = false;
    }
    labelByOwner.set(tenant.id, label);
    claims.set(tenant.id, tenant.status);
  }
  for (const assignment of assignmentDocs) {
    const label = typeof assignment.bedNumber === 'string'
      ? assignment.bedNumber.trim().toLowerCase() : '';
    const claims = claimsByLabel.get(label);
    if (!claims || typeof assignment.tenantId !== 'string' || !assignment.tenantId) {
      availabilityReliable = false;
      continue;
    }
    if (labelByOwner.has(assignment.tenantId) && labelByOwner.get(assignment.tenantId) !== label) {
      availabilityReliable = false;
    }
    labelByOwner.set(assignment.tenantId, label);
    // A reservation without a profile still claims the bed. Do not return its ID.
    if (!claims.has(assignment.tenantId)) claims.set(assignment.tenantId, 'reserved');
  }

  const verifiedActiveTenantIds = new Set();
  for (const tenant of tenantDocs) {
    if (tenant.status !== 'active') continue;
    const matchingAssignments = assignmentDocs.filter((item) => item.tenantId === tenant.id);
    const label = labelByOwner.get(tenant.id);
    if (matchingAssignments.length === 1 && label &&
        matchingAssignments[0].roomId === roomId &&
        String(matchingAssignments[0].bedNumber || '').trim().toLowerCase() === label) {
      verifiedActiveTenantIds.add(tenant.id);
    }
  }

  const bedspaces = availabilityReliable ? expectedLabels.map((legacyBedNumber, index) => {
    const label = legacyBedNumber.toLowerCase();
    const claims = claimsByLabel.get(label);
    const owners = [...claims.values()];
    const stored = inventoryByLabel.get(label);
    const storedApplicationClaim = ['pending_application', 'reserved'].includes(stored.status);
    const conflict = claims.size > 1 ||
      (storedApplicationClaim && claims.size > 0) ||
      (stored.status === 'unavailable' && claims.size > 0);
    let status = 'available';
    if (room.status === 'maintenance' || stored.status === 'unavailable' || conflict) {
      status = 'unavailable';
    } else if (stored.status === 'pending_application') {
      status = 'pending_application';
    } else if (stored.status === 'reserved') {
      status = 'reserved';
    } else if (owners.includes('active')) {
      status = 'occupied';
    } else if (owners.length > 0) {
      status = 'reserved';
    }
    return {
      bunkNumber: Math.floor(index / 2) + 1,
      position: index % 2 === 0 ? 'upper' : 'lower',
      status,
    };
  }) : [];

  return {
    roomId,
    roomNumber: room.roomNumber.trim(),
    description: typeof room.description === 'string' ? room.description.trim().slice(0, 2000) : '',
    amenities: Array.isArray(room.amenities)
      ? room.amenities.filter((item) => typeof item === 'string').map((item) => item.trim()).filter(Boolean).slice(0, 12)
      : [],
    coverImageUrl: isCloudinaryImageUrl(room.coverImageUrl) ? room.coverImageUrl : null,
    galleryImageUrls: Array.isArray(room.galleryImageUrls)
      ? [...new Set(room.galleryImageUrls.filter(isCloudinaryImageUrl))].slice(0, 8)
      : (isCloudinaryImageUrl(room.coverImageUrl) ? [room.coverImageUrl] : []),
    capacity: room.capacity,
    monthlyRate: typeof room.monthlyRate === 'number' && Number.isFinite(room.monthlyRate)
      ? room.monthlyRate : null,
    status: room.status,
    inventoryInitialized,
    availabilityReliable,
    activeTenantCount: verifiedActiveTenantIds.size,
    bedspaces,
  };
}

function isCloudinaryImageUrl(value) {
  if (typeof value !== 'string' || value.length > 2048) return false;
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && url.hostname === 'res.cloudinary.com' &&
      !url.port && !url.username && !url.password && url.pathname.length > 1;
  } catch (_) {
    return false;
  }
}

function roomPublicInfoInput(data, current = {}) {
  const description = data.description === undefined
    ? (typeof current.description === 'string' ? current.description : '')
    : text(data.description, 'Room description', 2000);
  const amenityInput = data.amenities === undefined
    ? (Array.isArray(current.amenities) ? current.amenities.filter((item) => typeof item === 'string' && item.trim().length <= 60).slice(0, 12) : [])
    : data.amenities;
  if (amenityInput != null && (!Array.isArray(amenityInput) || amenityInput.length > 12 ||
      amenityInput.some((item) => typeof item !== 'string' || item.trim().length > 60))) {
    throw new HttpsError('invalid-argument', 'Room amenities must contain at most 12 short text items.');
  }
  const amenities = [...new Set((Array.isArray(amenityInput) ? amenityInput : [])
    .map((item) => item.trim()).filter(Boolean))];
  const galleryInput = data.galleryImageUrls === undefined
    ? (Array.isArray(current.galleryImageUrls) ? current.galleryImageUrls.filter(isCloudinaryImageUrl).slice(0, 8) : [])
    : data.galleryImageUrls;
  if (galleryInput != null && (!Array.isArray(galleryInput) || galleryInput.length > 8 ||
      galleryInput.some((url) => !isCloudinaryImageUrl(url)))) {
    throw new HttpsError('invalid-argument', 'Room gallery must contain at most 8 valid Cloudinary image URLs.');
  }
  const galleryImageUrls = [...new Set(Array.isArray(galleryInput) ? galleryInput : [])];
  const coverImageUrl = data.coverImageUrl === undefined
    ? (isCloudinaryImageUrl(current.coverImageUrl) ? current.coverImageUrl : null)
    : data.coverImageUrl;
  if (coverImageUrl != null && !isCloudinaryImageUrl(coverImageUrl)) {
    throw new HttpsError('invalid-argument', 'Room cover image URL is invalid.');
  }
  if (coverImageUrl && !galleryImageUrls.includes(coverImageUrl)) {
    galleryImageUrls.unshift(coverImageUrl);
    if (galleryImageUrls.length > 8) galleryImageUrls.pop();
  }
  return { description, amenities, coverImageUrl, galleryImageUrls };
}

function publicRoomId(data) {
  if (Object.keys(data).some((key) => key !== 'roomId')) {
    throw new HttpsError('invalid-argument', 'Unexpected room lookup field.');
  }
  const roomId = text(data.roomId, 'Room', 150, true);
  if (roomId.includes('/')) throw new HttpsError('invalid-argument', 'Room identifier is invalid.');
  return roomId;
}

exports.getPublicRoomDetails = onCall(async (request) => {
  const roomId = publicRoomId(request.data || {});
  const db = getFirestore();
  return publicRoomDetails(db, await db.doc(`rooms/${roomId}`).get());
});

/** Public browser list: same sanitized payload as QR room details. */
exports.listPublicRooms = onCall(async (request) => {
  if (Object.keys(request.data || {}).length > 0) {
    throw new HttpsError('invalid-argument', 'This room listing does not accept input.');
  }
  const db = getFirestore();
  const rooms = await db.collection('rooms').get();
  const results = await Promise.all(rooms.docs.map(async (roomSnap) => {
    try {
      return await publicRoomDetails(db, roomSnap);
    } catch (error) {
      if (error instanceof HttpsError && error.code === 'failed-precondition') return null;
      throw error;
    }
  }));
  return results.filter(Boolean).sort((a, b) =>
    a.roomNumber.localeCompare(b.roomNumber, undefined, { numeric: true }));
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
    const initialStatus = billStatusForProcessing(billDoc.data());
    if (initialStatus === null || initialStatus === 'paid') continue;
    const changed = await db.runTransaction(async (tx) => {
      const current = await tx.get(billDoc.ref);
      if (!current.exists) return false;
      const bill = current.data();
      const billStatus = billStatusForProcessing(bill);
      if (billStatus === null || billStatus === 'paid') return false;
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
  const result = await runAdminTransaction(db, async (tx) => {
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
  if (result.created > 0) await logActivity(db, request, {
    type: 'billing_generated', title: 'Billing generated',
    description: `${result.created} bill(s) generated for ${monthKey}.`,
    subjectType: 'billing', subjectId: monthKey,
  });
  return result;
});

function targetBillingMonth(value, now = new Date()) {
  const parts = manilaParts(now);
  const currentMonth = `${parts.year}-${String(parts.month).padStart(2, '0')}`;
  const month = value == null ? currentMonth : text(value, 'Billing month', 7, true);
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month) || month < currentMonth) {
    throw new HttpsError(
      'failed-precondition',
      `Choose the current Manila month or a future month (from ${currentMonth}).`,
    );
  }
  return month;
}

async function inspectTenantBillingCycles(db, now, month, onlyTenantId = null) {
  const tenants = onlyTenantId
    ? await db.doc(`tenants/${onlyTenantId}`).get().then((doc) => ({ docs: doc.exists ? [doc] : [], size: doc.exists ? 1 : 0 }))
    : await db.collection('tenants').where('status', '==', 'active').get();
  if (tenants.size > 450) {
    throw new HttpsError('resource-exhausted', 'More than 450 tenants require processing. Ask an Admin to run an individual tenant cycle check.');
  }
  const eligible = [];
  const existing = [];
  const cancelled = [];
  const skipped = [];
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
      cycle = billingCycleForMonth(moveInDate, month);
    } catch (_) {
      exceptionDetails.push({
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || tenantDoc.id,
        reason: 'Invalid official move-in date.',
      });
      continue;
    }
    if (!cycle) {
      skipped.push({
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || tenantDoc.id,
        reason: 'The selected billing period begins before the official move-in anniversary.',
      });
      continue;
    }

    const billRef = db.doc(`bills/${tenantDoc.id}_${cycle.id}`);
    const roomRef = db.doc(`rooms/${tenant.roomId}`);
    const [room, currentBill, tenantBills] = await Promise.all([
      roomRef.get(),
      billRef.get(),
      db.collection('bills').where('tenantId', '==', tenantDoc.id).get(),
    ]);
    const legacyBill = tenantBills.docs.find((bill) => bill.data().month === cycle.month);
    const existingBill = currentBill.exists ? currentBill : legacyBill;
    if (existingBill) {
      const item = {
        tenantId: tenantDoc.id,
        tenantName: tenant.fullName || tenantDoc.id,
        periodStart: cycle.start,
      };
      (existingBill.data().status === 'cancelled' ? cancelled : existing).push(item);
      continue;
    }
    if (!room.exists) {
      exceptionDetails.push({ tenantId: tenantDoc.id, tenantName: tenant.fullName || tenantDoc.id, reason: 'Room record is missing.' });
      continue;
    }
    const amount = Number(room.data().monthlyRate);
    if (!Number.isFinite(amount) || amount <= 0) {
      exceptionDetails.push({ tenantId: tenantDoc.id, tenantName: tenant.fullName || tenantDoc.id, reason: 'Room has an invalid monthly rent rate.' });
      continue;
    }
    eligible.push({
      tenantId: tenantDoc.id,
      tenantName: tenant.fullName || tenantDoc.id,
      roomId: tenant.roomId,
      roomNumber: tenant.roomNumber || room.data().roomNumber || '',
      amount,
      periodStart: cycle.start,
      periodEnd: cycle.end,
      dueDate: cycle.dueDate,
      cycleId: cycle.id,
      anchorDay: cycle.anchorDay,
      month: cycle.month,
    });
  }
  return {
    month,
    checked: tenants.size,
    eligible,
    existing,
    cancelled,
    skipped,
    exceptionDetails,
  };
}

function billingPreviewFingerprint(preview) {
  const rows = preview.eligible
    .map(({ tenantId, roomId, amount, cycleId }) => ({ tenantId, roomId, amount, cycleId }))
    .sort((a, b) => a.tenantId.localeCompare(b.tenantId));
  return crypto.createHash('sha256').update(JSON.stringify({ month: preview.month, rows })).digest('hex');
}

exports.previewTenantBillingCycles = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const month = targetBillingMonth(request.data?.targetMonth);
  const onlyTenantId = request.data?.tenantId == null
    ? null
    : text(request.data.tenantId, 'Tenant', 150, true);
  const preview = await inspectTenantBillingCycles(db, new Date(), month, onlyTenantId);
  return { ...preview, fingerprint: billingPreviewFingerprint(preview) };
});

/** Creates only the explicitly previewed move-in-anniversary cycles. */
async function generateCurrentTenantBillingCycles(db, now = new Date(), onlyTenantId = null, requestedMonth = null, expectedFingerprint = null) {
  const month = targetBillingMonth(requestedMonth, now);
  const preview = await inspectTenantBillingCycles(db, now, month, onlyTenantId);
  if (expectedFingerprint && expectedFingerprint !== billingPreviewFingerprint(preview)) {
    throw new HttpsError('failed-precondition', 'Billing data changed after preview. Refresh the preview and confirm again.');
  }
  let created = 0;
  let skipped = preview.skipped.length + preview.existing.length;
  const cancelledPeriods = preview.cancelled.length;
  const exceptionDetails = [...preview.exceptionDetails];
  for (const item of preview.eligible) {
    const tenantRef = db.doc(`tenants/${item.tenantId}`);
    const roomRef = db.doc(`rooms/${item.roomId}`);
    const billRef = db.doc(`bills/${item.tenantId}_${item.cycleId}`);
    const outcome = await db.runTransaction(async (tx) => {
      const [tenant, room, currentBill, existingBills] = await Promise.all([
        tx.get(tenantRef), tx.get(roomRef), tx.get(billRef),
        tx.get(db.collection('bills').where('tenantId', '==', item.tenantId)),
      ]);
      if (!tenant.exists || tenant.data().status !== 'active') return 'skipped';
      if (currentBill.exists) return currentBill.data().status === 'cancelled' ? 'cancelled' : 'skipped';
      const prior = existingBills.docs.find((bill) => bill.data().month === month);
      if (prior) return prior.data().status === 'cancelled' ? 'cancelled' : 'skipped';
      if (tenant.data().roomId !== item.roomId || !room.exists ||
          Number(room.data().monthlyRate) !== item.amount) return 'changed';
      const moveIn = tenant.data().moveInDate?.toDate?.() ?? tenant.data().moveInDate;
      const cycle = billingCycleForMonth(moveIn, month);
      if (!cycle || cycle.id !== item.cycleId) return 'changed';
      const dueDate = billingDate(item.dueDate, 'Billing cycle due date');
      const fee = calculateLateFee(dueDate, now);
      tx.create(billRef, {
        tenantId: item.tenantId,
        tenantName: tenant.data().fullName || '',
        roomNumber: tenant.data().roomNumber || room.data().roomNumber || '',
        month: item.month,
        billingCycleId: item.cycleId,
        billingAnchorDay: item.anchorDay,
        periodStart: item.periodStart,
        periodEnd: item.periodEnd,
        amount: item.amount,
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
    else if (outcome === 'cancelled') skipped++;
    else if (outcome === 'changed') {
      exceptionDetails.push({
        tenantId: item.tenantId,
        tenantName: item.tenantName,
        reason: 'The tenant assignment or room rate changed after preview. Review this tenant and run a fresh preview.',
      });
    } else skipped++;
  }
  return {
    created,
    skipped,
    cancelledPeriods,
    exceptions: exceptionDetails.length,
    exceptionDetails,
    checked: preview.checked,
    month,
  };
}

exports.generateTenantBillingCycles = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const onlyTenantId = request.data?.tenantId == null
    ? null
    : text(request.data.tenantId, 'Tenant', 150, true);
  const result = await generateCurrentTenantBillingCycles(
    db,
    new Date(),
    onlyTenantId,
    request.data?.targetMonth,
    request.data?.previewFingerprint,
  );
  if (result.created > 0) await logActivity(db, request, {
    type: 'billing_cycles_generated', title: 'Billing cycles generated',
    description: `${result.created} move-in-anchored bill(s) generated for ${result.month}.`,
    subjectType: 'billing', subjectId: onlyTenantId || 'active-tenants',
  });
  return result;
});

/** Tenant-owned proof submission with server-side ownership and balance checks. */
exports.submitTenantPaymentProof = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['billId', 'amount', 'proofUrl'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Payment proof data is invalid.');
  }
  const billId = text(data.billId, 'Bill', 180, true);
  const amount = Number(data.amount);
  if (!validMoneyAmount(amount)) {
    throw new HttpsError('invalid-argument', 'Enter a valid payment amount.');
  }
  const proofUrl = data.proofUrl == null
    ? null
    : text(data.proofUrl, 'Proof URL', 2048, true);
  if (proofUrl != null && !/^https:\/\/res\.cloudinary\.com\/.+/.test(proofUrl)) {
    throw new HttpsError('invalid-argument', 'The payment proof image is invalid.');
  }

  const uid = request.auth.uid;
  const db = getFirestore();
  const userRef = db.doc(`users/${uid}`);
  const tenantRef = db.doc(`tenants/${uid}`);
  const billRef = db.doc(`bills/${billId}`);
  return db.runTransaction(async (tx) => {
    const [userSnap, tenantSnap, billSnap] = await Promise.all([
      tx.get(userRef), tx.get(tenantRef), tx.get(billRef),
    ]);
    if (!userSnap.exists || userSnap.data().role !== 'tenant' ||
        userSnap.data().tenantAccessDisabled === true || !tenantSnap.exists ||
        tenantSnap.data().status === 'moved_out') {
      throw new HttpsError('permission-denied', 'An active Tenant account is required.');
    }
    if (!billSnap.exists || billSnap.data().tenantId !== uid) {
      throw new HttpsError('not-found', 'This payment record was not found.');
    }

    const bill = billSnap.data();
    const status = billStatusForProcessing(bill);
    if (bill.hasProof === true) {
      const sameSubmission = proofUrl != null && bill.proofUrl === proofUrl &&
        Number.isFinite(Number(bill.proofAmount)) &&
        Math.round(Number(bill.proofAmount) * 100) === Math.round(amount * 100);
      if (sameSubmission) return { submitted: true, alreadySubmitted: true };
      throw new HttpsError('already-exists', 'A payment proof is already awaiting Admin review.');
    }
    if (!['pending', 'partially_paid'].includes(status)) {
      throw new HttpsError('failed-precondition', 'This bill is no longer eligible for proof submission.');
    }
    const balance = outstandingBalance({
      amount: Number(bill.amount),
      lateFee: Number(bill.lateFee || 0),
      status,
      rentPaid: billRentPaid(bill),
      lateFeePaid: billLateFeePaid(bill),
    });
    if (!Number.isFinite(balance) || balance <= 0 || amount > balance) {
      throw new HttpsError('failed-precondition', 'The outstanding balance changed. Refresh the bill and enter an amount within the current balance.');
    }
    if (proofUrl == null) return { eligible: true, balance };

    tx.update(billRef, {
      hasProof: true,
      proofUrl,
      proofAmount: amount,
      paymentMethod: 'GCash',
      proofSubmittedAt: FieldValue.serverTimestamp(),
      rejectionReason: null,
    });
    return { submitted: true, alreadySubmitted: false };
  });
});

function validMoneyAmount(amount) {
  return Number.isFinite(amount) && amount > 0 && Math.abs(amount * 100 - Math.round(amount * 100)) < 0.000001;
}

function expectedPaymentProof(data) {
  const expected = {};
  if (Object.prototype.hasOwnProperty.call(data || {}, 'expectedProofUrl')) {
    expected.url = text(data.expectedProofUrl, 'Expected proof URL', 2048, true);
  }
  if (Object.prototype.hasOwnProperty.call(data || {}, 'expectedProofAmount')) {
    expected.amount = Number(data.expectedProofAmount);
    if (!validMoneyAmount(expected.amount)) {
      throw new HttpsError('invalid-argument', 'Expected proof amount is invalid.');
    }
  }
  if (Object.prototype.hasOwnProperty.call(data || {}, 'expectedProofSubmittedAtMillis')) {
    expected.submittedAtMillis = Number(data.expectedProofSubmittedAtMillis);
    if (!Number.isSafeInteger(expected.submittedAtMillis) || expected.submittedAtMillis < 0) {
      throw new HttpsError('invalid-argument', 'Expected proof submission time is invalid.');
    }
  }
  return expected;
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
  const billStatus = billStatusForProcessing(bill);
  if (billStatus === null) {
    throw new HttpsError('failed-precondition', 'This bill has an unsupported status and must be reviewed before recording a payment.');
  }
  if (billStatus === 'paid') {
    throw new HttpsError('failed-precondition', 'This bill is already paid. Refresh before recording another payment.');
  }
  if (bill.hasProof === true && method !== 'GCash') {
    throw new HttpsError('failed-precondition', 'Review or reject the submitted GCash proof before recording another payment.');
  }
  const previousRentPaid = billRentPaid(bill);
  const fee = previousRentPaid >= Number(bill.amount || 0)
    ? Number(bill.lateFee || 0)
    : calculateLateFee(bill.dueDate, now, {
      baseRent: Number(bill.amount || 0), rentPaid: previousRentPaid,
    }).lateFee;
  const currentBill = { ...bill, status: billStatus, lateFee: fee };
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
  const expectedProof = method === 'verify' ? expectedPaymentProof(request.data) : {};
  const ref = db.doc(`bills/${billId}`);
  const now = new Date();
  const result = await runAdminTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Bill not found.');
    const bill = snap.data();

    // A retry after a committed verification must be idempotent even if the
    // Tenant has since submitted a new proof. Use the original proof timestamp
    // as its stable payment ID and leave the newer proof untouched.
    if (method === 'verify' && expectedProof.submittedAtMillis !== undefined) {
      const priorPaymentRef = ref.collection('payments').doc(`proof_${expectedProof.submittedAtMillis}`);
      const priorPayment = await tx.get(priorPaymentRef);
      if (priorPayment.exists) {
        if (!verifiedProofMatches(priorPayment.data(), expectedProof)) {
          throw new HttpsError('failed-precondition', 'This proof was already recorded with different details. Refresh the bill before continuing.');
        }
        return { alreadyRecorded: true, paymentId: priorPayment.id };
      }
    }

    const billStatus = billStatusForProcessing(bill);
    if (billStatus === null) {
      throw new HttpsError('failed-precondition', 'This bill has an unsupported status and must be reviewed before payment verification.');
    }
    if (billStatus === 'paid') return { alreadyPaid: true };
    if (method === 'verify' && bill.hasProof !== true) {
      throw new HttpsError('failed-precondition', 'This bill has no payment proof to verify.');
    }
    if (method === 'verify' && Object.keys(expectedProof).length > 0 &&
        !expectedProofMatches(bill, expectedProof)) {
      throw new HttpsError('failed-precondition', 'The submitted proof changed. Refresh the bill and review the current proof.');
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
      status: billStatus,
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
  if (!result.alreadyRecorded && !result.alreadyPaid) await logActivity(db, request, {
    type: method === 'verify' ? 'payment_verified' : 'cash_payment_recorded',
    title: method === 'verify' ? 'Payment verified' : 'Cash payment recorded',
    description: method === 'verify'
      ? 'Admin verified a submitted payment proof.'
      : 'Admin recorded a cash payment.',
    subjectType: 'payment', subjectId: billId,
  });
  return result;
}

exports.verifyBillPayment = onCall((request) => settleBill(request, 'verify'));
exports.recordCashPayment = onCall((request) => settleBill(request, 'cash'));

exports.cancelBill = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const billId = text(request.data?.billId, 'Bill', 180, true);
  const reason = text(request.data?.reason, 'Cancellation reason', 500, true);
  const ref = db.doc(`bills/${billId}`);
  const result = await runAdminTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Bill not found. Refresh Payments.');
    const bill = snap.data();
    if (bill.status === 'cancelled') return { cancelled: false, alreadyCancelled: true };
    if (billStatusForProcessing(bill) !== 'pending' || bill.receiptNo != null ||
        billRentPaid(bill) > 0 || billLateFeePaid(bill) > 0 || bill.hasProof === true ||
        (typeof bill.proofUrl === 'string' && bill.proofUrl.trim())) {
      throw new HttpsError(
        'failed-precondition',
        'Only an unpaid bill with no submitted proof or payment history can be cancelled. Review its payment activity first.',
      );
    }
    const paymentHistory = await tx.get(ref.collection('payments'));
    if (!paymentHistory.empty) {
      throw new HttpsError('failed-precondition', 'A bill with payment history cannot be cancelled. Preserve its financial record.');
    }
    tx.update(ref, {
      status: 'cancelled',
      cancellationReason: reason,
      cancelledBy: request.auth.uid,
      cancelledAt: FieldValue.serverTimestamp(),
    });
    return { cancelled: true, alreadyCancelled: false };
  }, 'Could not cancel this bill. Please refresh Payments and retry.');
  if (result.cancelled) await logActivity(db, request, {
    type: 'bill_cancelled',
    title: 'Unpaid bill cancelled',
    description: `An unpaid bill (${billId}) was cancelled. Reason: ${reason}`,
    subjectType: 'billing',
    subjectId: billId,
  });
  return result;
});

exports.deleteBill = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const billId = text(request.data?.billId, 'Bill', 180, true);
  const ref = db.doc(`bills/${billId}`);
  const snap = await ref.get();
  if (!snap.exists) return { deleted: false };
  throw new HttpsError(
    'failed-precondition',
    'Bill deletion is disabled to preserve the billing period. Use Cancel Bill with an Admin reason instead.',
  );
});

exports.rejectBillPayment = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const billId = text(request.data?.billId, 'Bill', 180, true);
  const reason = text(request.data?.reason, 'Reason', 500, true);
  const expectedProof = expectedPaymentProof(request.data);
  const ref = db.doc(`bills/${billId}`);
  const result = await runAdminTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Bill not found.');
    const bill = snap.data();
    if (rejectedProofRetryMatches(bill, reason, expectedProof)) {
      return { alreadyRejected: true };
    }
    const billStatus = billStatusForProcessing(bill);
    if (!['pending', 'partially_paid'].includes(billStatus) || bill.hasProof !== true) {
      throw new HttpsError('failed-precondition', 'There is no pending proof to reject.');
    }
    if (Object.keys(expectedProof).length > 0 && !expectedProofMatches(bill, expectedProof)) {
      throw new HttpsError('failed-precondition', 'The submitted proof changed. Refresh the bill and review the current proof.');
    }
    const hasPriorPayment = billRentPaid(bill) > 0 || billLateFeePaid(bill) > 0;
    tx.update(ref, {
      hasProof: false,
      proofUrl: null,
      paymentMethod: null,
      proofAmount: FieldValue.delete(),
      status: hasPriorPayment ? 'partially_paid' : 'pending',
      rejectionReason: reason,
    });
    return { rejected: true };
  }, 'Could not reject the payment proof.');
  if (!result.alreadyRejected) await logActivity(db, request, {
    type: 'payment_rejected', title: 'Payment proof rejected',
    description: 'Admin rejected a submitted payment proof.',
    subjectType: 'payment', subjectId: billId,
  });
  return result;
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
  const result = await runAdminTransaction(db, async (tx) => {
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
  if (!result.alreadyRecorded) await logActivity(db, request, {
    type: 'manual_payment_recorded', title: 'Manual payment recorded',
    description: `Admin recorded a ${method} payment.`,
    subjectType: 'payment', subjectId: result.billId || paymentId,
  });
  return result;
});

function bedAssignmentRef(db, roomId, bedNumber) {
  return db.doc(`roomBedAssignments/${roomId}_${bedNumber.trim().toLowerCase()}`);
}

function persistentBedspaceRef(db, roomId, bedNumber) {
  return db.doc(`bedspaces/${bedspaceIdForLabel(roomId, bedNumber)}`);
}

function rejectUnavailableBedspace(snapshot, { roomId, bedNumber }) {
  if (!snapshot.exists) return; // Legacy rooms remain assignable until initialized.
  const data = snapshot.data();
  if (data.roomId !== roomId ||
      String(data.legacyBedNumber || '').trim().toLowerCase() !== bedNumber.trim().toLowerCase()) {
    throw new HttpsError('failed-precondition', 'The selected bedspace inventory record is inconsistent.');
  }
  if (data.status === 'unavailable') {
    throw new HttpsError('failed-precondition', 'The selected bedspace is marked unavailable.');
  }
  if (data.status !== 'available') {
    throw new HttpsError('failed-precondition', 'The selected bedspace has an unsupported inventory state.');
  }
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
    const result = await runAdminTransaction(db, async (tx) => {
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
      const bedspaceSnap = await tx.get(
        db.collection('bedspaces').where('roomId', '==', roomId),
      );
      if (bedspaceSnap.docs.some((doc) => doc.data().status !== 'available' ||
          doc.data().tenantId != null || doc.data().applicationId != null)) {
        throw new HttpsError(
          'failed-precondition',
          'Restore or resolve unavailable bedspaces before deleting this room.',
        );
      }
      if (bedspaceSnap.size + 1 > 500) {
        throw new HttpsError('resource-exhausted', 'This room has too many bedspaces to delete safely.');
      }
      tx.delete(roomRef);
      for (const bedspace of bedspaceSnap.docs) tx.delete(bedspace.ref);
      return { deleted: true };
    }, 'Could not delete the room. Please retry.');
    if (result.deleted) await logActivity(db, request, {
      type: 'room_deleted', title: 'Room removed',
      description: `Room ${roomId} was removed.`, subjectType: 'room', subjectId: roomId,
    });
    return result;
  }

  const roomNumber = text(data.roomNumber, 'Room number', 40, true);
  const capacity = data.capacity;
  const monthlyRate = data.monthlyRate;
  const status = data.status;
  if (!hasValidRoomInput({ roomNumber, capacity, monthlyRate, status })) {
    throw new HttpsError('invalid-argument', 'Enter a valid room number, capacity, rate, and status.');
  }
  if (capacity > MAX_ROOM_BEDSPACES) {
    throw new HttpsError('invalid-argument', `Room capacity cannot exceed ${MAX_ROOM_BEDSPACES} bedspaces.`);
  }
  if (action === 'create' && !isCompleteBunkCapacityChange(null, capacity)) {
    throw new HttpsError('invalid-argument', 'Standard double-deck rooms require an even number of individual bedspaces (complete Upper/Lower bunk pairs).');
  }
  const roomRef = action === 'create'
    ? db.collection('rooms').doc()
    : db.doc(`rooms/${text(data.roomId, 'Room', 150, true)}`);
  const result = await runAdminTransaction(db, async (tx) => {
    const roomsQuery = tx.get(db.collection('rooms'));
    const roomRead = action === 'update' ? tx.get(roomRef) : Promise.resolve(null);
    const tenantsQuery = action === 'update'
      ? tx.get(db.collection('tenants').where('roomId', '==', roomRef.id))
      : Promise.resolve(null);
    const reservationsQuery = action === 'update'
      ? tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomRef.id))
      : Promise.resolve(null);
    const bedspacesQuery = tx.get(db.collection('bedspaces').where('roomId', '==', roomRef.id));
    const [roomsSnap, currentRoom, tenantSnap, reservationSnap, bedspaceSnap] = await Promise.all([
      roomsQuery, roomRead, tenantsQuery, reservationsQuery, bedspacesQuery,
    ]);
    if (action === 'update' && !currentRoom.exists) {
      throw new HttpsError('not-found', 'Room not found.');
    }
    const publicInfo = roomPublicInfoInput(
      data,
      action === 'update' ? currentRoom.data() : {},
    );
    const duplicate = roomsSnap.docs.some((doc) =>
      doc.id !== roomRef.id &&
      String(doc.data().roomNumber || '').trim().toLowerCase() === roomNumber.toLowerCase());
    if (duplicate) throw new HttpsError('already-exists', 'This room number already exists.');
    if (action === 'update') {
      const oldCapacity = currentRoom.data().capacity;
      if (isRoomCapacityReduction(oldCapacity, capacity)) {
        throw new HttpsError(
          'failed-precondition',
          'Room capacity cannot be reduced through this workflow. Review all tenant, assignment, reservation, and application references first.',
        );
      }
      if (!isCompleteBunkCapacityChange(oldCapacity, capacity)) {
        throw new HttpsError('invalid-argument', 'Standard double-deck rooms require an even capacity when changing inventory. Increase or decrease by a complete Upper/Lower bunk pair.');
      }
      const tenants = tenantSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      const reservations = reservationSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
      const assignmentConflicts = tenantAssignmentConflicts({
        roomId: roomRef.id, tenants, reservations,
      });
      if (assignmentConflicts.length) {
        throw new HttpsError(
          'failed-precondition',
          `Room assignments need reconciliation before changing inventory: ${assignmentConflicts[0]}`,
        );
      }
      try {
        validateCapacityCoversBeds(capacity, reservedBedLabels({
          roomId: roomRef.id, tenants, reservations,
        }));
      } catch (error) {
        throw new HttpsError('failed-precondition', error.message);
      }
      const tenantRoomUpdates = tenantSnap.docs.filter((tenant) =>
        tenant.data().roomNumber !== roomNumber);
      if (tenantRoomUpdates.length > 499) {
        throw new HttpsError('resource-exhausted', 'Too many tenant records reference this room to update it safely.');
      }
      let bedspacePlan;
      try {
        bedspacePlan = planRoomBedspaceSync({
          roomId: roomRef.id,
          roomNumber,
          capacity,
          existing: bedspaceSnap.docs.map((doc) => ({ id: doc.id, data: doc.data() })),
          protectedBedLabels: reservedBedLabels({
            roomId: roomRef.id, tenants, reservations,
          }),
          // Room edits may add/fix inventory, but must never silently retire
          // records whose application references are not part of this query.
          allowRemoval: false,
        });
      } catch (error) {
        throw new HttpsError('failed-precondition', error.message);
      }
      if (capacity % 2 !== 0 && bedspacePlan.create.length > 0) {
        throw new HttpsError('failed-precondition', 'This legacy room has an odd capacity. Set an even capacity before adding inventory so no incomplete bunk is created.');
      }
      const currentRoomData = currentRoom.data();
      const inventoryChanged = hasRoomManagementChanges({
        current: currentRoomData,
        requested: { roomNumber, capacity, monthlyRate, status },
        bedspacePlan,
        tenantRoomNumbers: tenantSnap.docs.map((tenant) => tenant.data().roomNumber),
      });
      const changed = inventoryChanged || currentRoom.data().description !== publicInfo.description ||
        JSON.stringify(currentRoom.data().amenities || []) !== JSON.stringify(publicInfo.amenities) ||
        (currentRoom.data().coverImageUrl || null) !== publicInfo.coverImageUrl ||
        JSON.stringify(currentRoom.data().galleryImageUrls || []) !== JSON.stringify(publicInfo.galleryImageUrls);
      const plannedWrites = (changed ? 1 : 0) + tenantRoomUpdates.length + bedspacePlan.create.length +
        bedspacePlan.update.length + bedspacePlan.remove.length;
      if (plannedWrites > 500) {
        throw new HttpsError('resource-exhausted', 'This room change exceeds the safe transaction limit.');
      }
      if (changed) tx.update(roomRef, {
        roomNumber,
        capacity,
        monthlyRate,
        status,
        ...publicInfo,
        ...(inventoryChanged ? { assignmentVersion: FieldValue.increment(1) } : {}),
      });
      for (const tenant of tenantRoomUpdates) {
        tx.update(tenant.ref, { roomNumber });
      }
      for (const item of bedspacePlan.create) {
        tx.create(db.doc(`bedspaces/${item.id}`), {
          ...item.data,
          status: 'available',
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      for (const item of bedspacePlan.update) {
        tx.update(db.doc(`bedspaces/${item.id}`), {
          ...item.data,
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      for (const id of bedspacePlan.remove) tx.delete(db.doc(`bedspaces/${id}`));
      return { roomId: roomRef.id, changed };
    } else {
      const bedspacePlan = planRoomBedspaceSync({
        roomId: roomRef.id,
        roomNumber,
        capacity,
      });
      tx.create(roomRef, {
        roomNumber, capacity, monthlyRate, status,
        ...publicInfo,
        assignmentVersion: 0,
        createdAt: FieldValue.serverTimestamp(),
      });
      for (const item of bedspacePlan.create) {
        tx.create(db.doc(`bedspaces/${item.id}`), {
          ...item.data,
          status: 'available',
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      return { roomId: roomRef.id, changed: true };
    }
  }, 'Could not save the room. Please retry.');
  if (result.changed) await logActivity(db, request, {
    type: action === 'create' ? 'room_created' : 'room_updated',
    title: action === 'create' ? 'Room added' : 'Room updated',
    description: `Room ${roomNumber} ${action === 'create' ? 'was added' : 'was updated'} (${capacity} beds).`,
    subjectType: 'room', subjectId: roomRef.id,
  });
  return result;
});

exports.initializeRoomBedspaces = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  if (Object.keys(request.data || {}).some((key) => key !== 'roomId')) {
    throw new HttpsError('invalid-argument', 'Bedspace initialization data is invalid.');
  }
  const roomId = text(request.data?.roomId, 'Room', 150, true);
  const roomRef = db.doc(`rooms/${roomId}`);
  const result = await runAdminTransaction(db, async (tx) => {
    const [roomSnap, tenantSnap, reservationSnap, bedspaceSnap] = await Promise.all([
      tx.get(roomRef),
      tx.get(db.collection('tenants').where('roomId', '==', roomId)),
      tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomId)),
      tx.get(db.collection('bedspaces').where('roomId', '==', roomId)),
    ]);
    if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
    const room = { id: roomSnap.id, ...roomSnap.data() };
    const tenants = tenantSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    const reservations = reservationSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    const assignmentConflicts = tenantAssignmentConflicts({ roomId, tenants, reservations });
    if (assignmentConflicts.length) {
      throw new HttpsError(
        'failed-precondition',
        `Room assignments need reconciliation before initializing inventory: ${assignmentConflicts[0]}`,
      );
    }
    let plan;
    try {
      plan = planRoomBedspaceSync({
        roomId,
        roomNumber: room.roomNumber,
        capacity: room.capacity,
        existing: bedspaceSnap.docs.map((doc) => ({ id: doc.id, data: doc.data() })),
        protectedBedLabels: reservedBedLabels({ roomId, tenants, reservations }),
        allowRemoval: false,
      });
    } catch (error) {
      throw new HttpsError('failed-precondition', error.message);
    }
    if (plan.create.length + plan.update.length + 1 > 500) {
      throw new HttpsError('resource-exhausted', 'This room inventory is too large to initialize safely.');
    }
    // assignmentVersion serializes room/inventory mutations; a no-op retry
    // must not create a new version or produce an otherwise empty write.
    if (hasBedspacePlanChanges(plan)) {
      if (room.capacity % 2 !== 0 && plan.create.length > 0) {
        throw new HttpsError('failed-precondition', 'This legacy room has an odd capacity. Set an even capacity before initializing inventory so no incomplete bunk is created.');
      }
      tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
    }
    for (const item of plan.create) {
      tx.create(db.doc(`bedspaces/${item.id}`), {
        ...item.data,
        status: 'available',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    for (const item of plan.update) {
      tx.update(db.doc(`bedspaces/${item.id}`), {
        ...item.data,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    return { initialized: plan.create.length, updated: plan.update.length };
  }, 'Could not initialize bedspaces. Please retry.');
  if (result.initialized || result.updated) await logActivity(db, request, {
    type: 'bedspace_inventory_initialized',
    title: 'Bedspace inventory initialized',
    description: `Bedspace inventory was synchronized for Room ${roomId}.`,
    subjectType: 'room', subjectId: roomId,
  });
  return result;
});

/** One-time, strictly scoped repair for the verified Room 4/A orphan. */
exports.reconcileRoom4Inventory = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  if (!request.data || typeof request.data !== 'object' || Array.isArray(request.data) ||
      Object.keys(request.data).length !== 0) {
    throw new HttpsError('invalid-argument', 'Room 4 reconciliation accepts no client-supplied identifiers or data.');
  }
  const projectId = process.env.GCLOUD_PROJECT || process.env.GCLOUD_PROJECT_ID;
  if (projectId !== 'dormease-1e968') {
    throw new HttpsError('failed-precondition', 'Room 4 reconciliation is restricted to the confirmed DormEase project.');
  }
  const requestId = crypto.randomUUID();
  let db;
  try {
    db = await requireAdmin(request.auth.uid);
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error('Room 4 reconciliation Admin authorization lookup failed.', {
      operation: 'reconcileRoom4Inventory',
      requestId,
      code: error && error.code,
      name: error && error.name,
      message: error && error.message,
      stack: error && error.stack,
    });
    throw new HttpsError(
      'internal',
      `Room 4 reconciliation could not verify Admin authorization. Reference: ${requestId}`,
      { requestId },
    );
  }
  const roomRef = db.doc(`rooms/${ROOM_4_ID}`);
  const tenantARef = db.doc(`tenants/${ROOM_4_TENANT_A_ID}`);
  const tenantBRef = db.doc(`tenants/${ROOM_4_TENANT_B_ID}`);
  const assignmentARef = bedAssignmentRef(db, ROOM_4_ID, 'A');
  const assignmentBRef = bedAssignmentRef(db, ROOM_4_ID, 'B');
  const expectedBedspaceIds = ['A', 'B', 'C', 'D', 'E', 'F']
    .map((label) => bedspaceIdForLabel(ROOM_4_ID, label));

  const result = await runAdminTransaction(db, async (tx) => {
    const [roomSnap, tenantASnap, tenantBSnap, roomAssignmentsSnap,
      tenantAAssignmentsSnap, tenantBAssignmentsSnap, existingBedspacesSnap,
      assignmentASnap, assignmentBSnap, expectedBedspaces, appsByRoomSnap,
      appsByBedspaceSnap, roomTenantsSnap] = await Promise.all([
      tx.get(roomRef),
      tx.get(tenantARef),
      tx.get(tenantBRef),
      tx.get(db.collection('roomBedAssignments').where('roomId', '==', ROOM_4_ID)),
      tx.get(db.collection('roomBedAssignments').where('tenantId', '==', ROOM_4_TENANT_A_ID)),
      tx.get(db.collection('roomBedAssignments').where('tenantId', '==', ROOM_4_TENANT_B_ID)),
      tx.get(db.collection('bedspaces').where('roomId', '==', ROOM_4_ID)),
      tx.get(assignmentARef),
      tx.get(assignmentBRef),
      Promise.all(expectedBedspaceIds.map((id) => tx.get(db.doc(`bedspaces/${id}`)))),
      tx.get(db.collection('guestApplications').where('assignedRoomId', '==', ROOM_4_ID)),
      tx.get(db.collection('guestApplications').where('assignedBedspaceId', 'in', expectedBedspaceIds)),
      tx.get(db.collection('tenants').where('roomId', '==', ROOM_4_ID)),
    ]);
    if (!roomSnap.exists || !tenantASnap.exists || !tenantBSnap.exists) {
      throw new HttpsError('failed-precondition', 'Room 4 or one of the two confirmed tenant profiles is missing. No records were changed.');
    }

    const spaceDocs = new Map(existingBedspacesSnap.docs.map((document) => [document.id, document]));
    for (const document of expectedBedspaces) {
      if (document.exists) spaceDocs.set(document.id, document);
    }
    const bedspaceRows = [...spaceDocs.values()].map((document) => ({
      id: document.id, data: document.data(),
    }));
    const appDocs = new Map();
    for (const document of [...appsByRoomSnap.docs, ...appsByBedspaceSnap.docs]) {
      appDocs.set(document.id, { id: document.id, ...document.data() });
    }
    const assignmentRowsForA = tenantAAssignmentsSnap.docs.map((document) => ({
      id: document.id, ...document.data(),
    }));
    const assignmentRowsForB = tenantBAssignmentsSnap.docs.map((document) => ({
      id: document.id, ...document.data(),
    }));
    for (const document of [assignmentASnap, assignmentBSnap]) {
      if (!document.exists) continue;
      const row = { id: document.id, ...document.data() };
      const expectedTenantId = document.id === assignmentARef.id
        ? ROOM_4_TENANT_A_ID : ROOM_4_TENANT_B_ID;
      const expectedBed = document.id === assignmentARef.id ? 'A' : 'B';
      if (row.id !== `${ROOM_4_ID}_${expectedBed.toLowerCase()}` ||
          row.roomId !== ROOM_4_ID || row.tenantId !== expectedTenantId ||
          String(row.bedNumber || '').trim().toLowerCase() !== expectedBed.toLowerCase()) {
        throw new HttpsError('failed-precondition', `Room 4/${expectedBed} assignment document contains conflicting references. No records were changed.`);
      }
      if (row.tenantId === ROOM_4_TENANT_A_ID &&
          !assignmentRowsForA.some((item) => item.id === row.id)) assignmentRowsForA.push(row);
      if (row.tenantId === ROOM_4_TENANT_B_ID &&
          !assignmentRowsForB.some((item) => item.id === row.id)) assignmentRowsForB.push(row);
    }
    let plan;
    try {
      plan = planRoom4Reconciliation({
        room: { id: roomSnap.id, ...roomSnap.data() },
        tenantA: { id: tenantASnap.id, ...tenantASnap.data() },
        tenantB: { id: tenantBSnap.id, ...tenantBSnap.data() },
        roomAssignments: roomAssignmentsSnap.docs.map((document) => ({
          id: document.id, ...document.data(),
        })),
        tenantAAssignments: assignmentRowsForA,
        tenantBAssignments: assignmentRowsForB,
        roomTenants: roomTenantsSnap.docs.map((document) => ({
          id: document.id, ...document.data(),
        })),
        existingBedspaces: bedspaceRows,
        applications: [...appDocs.values()],
      });
    } catch (error) {
      throw new HttpsError('failed-precondition', `${error.message} No records were changed.`);
    }

    const hasWrites = plan.changed;
    if (!hasWrites) {
      return { roomId: ROOM_4_ID, capacity: 6, bedspaces: 6, assignmentACreated: false, changed: false };
    }
    if (plan.createAssignmentA) {
      tx.create(assignmentARef, {
        roomId: ROOM_4_ID,
        bedNumber: 'A',
        tenantId: ROOM_4_TENANT_A_ID,
        assignedAt: FieldValue.serverTimestamp(),
      });
    }
    for (const item of plan.bedspacePlan.create) {
      tx.create(db.doc(`bedspaces/${item.id}`), {
        ...item.data,
        status: 'available',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    for (const item of plan.bedspacePlan.update) {
      tx.update(db.doc(`bedspaces/${item.id}`), {
        ...item.data,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    tx.update(roomRef, {
      ...(plan.updateCapacity ? { capacity: 6 } : {}),
      assignmentVersion: FieldValue.increment(1),
    });
    return {
      roomId: ROOM_4_ID,
      capacity: 6,
      bedspaces: 6,
      assignmentACreated: plan.createAssignmentA,
      assignmentBPreserved: true,
      createdBedspaces: plan.bedspacePlan.create.length,
      changed: true,
    };
  }, 'Room 4 reconciliation failed. No partial tenant, assignment, room, or inventory changes were committed.', {
    operation: 'reconcileRoom4Inventory',
    requestId,
  });

  if (result.changed) await logActivity(db, request, {
    type: 'room4_integrity_reconciled',
    title: 'Room 4 integrity and inventory reconciled',
    description: 'Room 4/A and Room 4/B links were validated; missing Room 4 inventory and capacity were reconciled.',
    subjectType: 'room', subjectId: ROOM_4_ID,
  });
  return result;
});

exports.setBedspaceAvailability = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['roomId', 'bedspaceId', 'action', 'reason'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Bedspace update contains unsupported fields.');
  }
  const roomId = text(data.roomId, 'Room', 150, true);
  const bedspaceId = text(data.bedspaceId, 'Bedspace', 220, true);
  const action = data.action;
  if (!['mark_unavailable', 'restore'].includes(action)) {
    throw new HttpsError('invalid-argument', 'Choose a valid bedspace action.');
  }
  const reason = action === 'mark_unavailable'
    ? text(data.reason, 'Unavailability reason', 250, true) : '';
  if (action === 'mark_unavailable' && reason.length < 3) {
    throw new HttpsError('invalid-argument', 'Enter an unavailability reason of at least 3 characters.');
  }
  const roomRef = db.doc(`rooms/${roomId}`);
  const inventoryRef = db.doc(`bedspaces/${bedspaceId}`);
  const result = await runAdminTransaction(db, async (tx) => {
    const inventorySnap = await tx.get(inventoryRef);
    if (!inventorySnap.exists) {
      throw new HttpsError('not-found', 'Initialize this room inventory before changing a bedspace.');
    }
    const current = inventorySnap.data();
    if (current.roomId !== roomId) {
      throw new HttpsError('permission-denied', 'This bedspace does not belong to the selected room.');
    }
    const roomSnap = await tx.get(roomRef);
    if (!roomSnap.exists) throw new HttpsError('not-found', 'Room not found.');
    const room = roomSnap.data();
    if (room.status !== 'available') {
      throw new HttpsError('failed-precondition', 'Restore the room from maintenance before changing individual bedspaces.');
    }
    const expected = expectedRoomBedspaces(roomId, room.roomNumber, room.capacity)
      .find((item) => item.id === bedspaceId);
    if (!expected || expected.data.legacyBedNumber !== current.legacyBedNumber ||
        expected.data.bunkNumber !== current.bunkNumber || expected.data.position !== current.position) {
      throw new HttpsError('failed-precondition', 'Bedspace identity does not match the room capacity.');
    }
    const [tenantSnap, reservationSnap] = await Promise.all([
      tx.get(db.collection('tenants').where('roomId', '==', roomId)),
      tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomId)),
    ]);
    const roomReservations = reservationSnap.docs.map((doc) => ({
      id: doc.id, ...doc.data(),
    }));
    const assignmentState = tenantSnap.docs.reduce((state, doc) => {
      const tenant = doc.data();
      if (!reservingTenantStatuses.has(tenant.status)) return state;
      let bed = typeof tenant.bedNumber === 'string' ? tenant.bedNumber.trim() : '';
      if (!bed) {
        const claims = roomReservations.filter((reservation) => reservation.tenantId === doc.id);
        if (claims.length === 1) bed = String(claims[0].bedNumber || '').trim();
      }
      if (!bed || !canonicalBedLabel(room.capacity, bed)) state.unmapped = true;
      if (bed.toLowerCase() === current.legacyBedNumber.toLowerCase()) state.assigned = true;
      return state;
    }, { assigned: false, unmapped: false });
    if (assignmentState.unmapped) {
      throw new HttpsError('failed-precondition', 'Resolve the room’s unmapped Tenant assignment before changing bedspace availability.');
    }
    const reserved = roomReservations.some((reservation) =>
      String(reservation.bedNumber || '').trim().toLowerCase() === current.legacyBedNumber.toLowerCase());
    if (assignmentState.assigned || reserved || current.tenantId != null || current.applicationId != null) {
      throw new HttpsError('failed-precondition', 'Assigned or reserved bedspaces cannot be changed.');
    }
    if (!['available', 'unavailable'].includes(current.status)) {
      throw new HttpsError('failed-precondition', 'This bedspace has an unsupported stored status.');
    }
    if (action === 'mark_unavailable' && current.status === 'unavailable') {
      return { changed: false, status: 'unavailable' };
    }
    if (action === 'restore' && current.status === 'available') {
      return { changed: false, status: 'available' };
    }
    tx.update(inventoryRef, action === 'mark_unavailable'
      ? {
        status: 'unavailable', unavailableReason: reason,
        updatedAt: FieldValue.serverTimestamp(), updatedBy: request.auth.uid,
      }
      : {
        status: 'available', unavailableReason: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(), updatedBy: request.auth.uid,
      });
    tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
    return { changed: true, status: action === 'mark_unavailable' ? 'unavailable' : 'available' };
  }, 'Could not update bedspace availability. Please retry.');
  if (result.changed) await logActivity(db, request, {
    type: result.status === 'unavailable' ? 'bedspace_unavailable' : 'bedspace_restored',
    title: result.status === 'unavailable' ? 'Bedspace marked unavailable' : 'Bedspace restored',
    description: `Bunk ${inventoryRef.id.split('_bunk_')[1] || ''} in Room ${roomId} was ${result.status === 'unavailable' ? `marked unavailable (${reason})` : 'restored as available'}.`,
    subjectType: 'room', subjectId: roomId,
  });
  return result;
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
        throw new HttpsError(
          'already-exists',
          'This email is already associated with an existing DormEase account. Tenant and Staff accounts must use separate email addresses. Please enter a different email address.',
          'email-already-registered',
        );
      }
      throw new HttpsError('internal', 'Could not create the tenant sign-in account.');
    }
    const tenantRef = db.doc(`tenants/${account.uid}`);
    const userRef = db.doc(`users/${account.uid}`);
    try {
      const created = await runAdminTransaction(db, async (tx) => {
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
        const inventoryRef = persistentBedspaceRef(db, room.id, bed);
        const [reservationSnap, inventorySnap] = await Promise.all([
          tx.get(bedRef), tx.get(inventoryRef),
        ]);
        rejectUnavailableBedspace(inventorySnap, { roomId: room.id, bedNumber: bed });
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
        return { roomNumber: room.roomNumber, bedNumber: bed };
      }, 'Tenant setup failed. No tenant records were committed; please retry.');
      await logActivity(db, request, {
        type: 'tenant_created', title: 'Tenant added',
        description: `Tenant profile created and assigned to Room ${created.roomNumber}, Bed ${created.bedNumber}.`,
        subjectType: 'tenant', subjectId: account.uid,
      });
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
  const result = await runAdminTransaction(db, async (tx) => {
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
    const [userSnap, targetRoomSnap, oldRoomSnap, targetOccupants, tenantAssignmentsSnap] = await Promise.all([
      tx.get(userRef),
      tx.get(targetRoomRef),
      oldRoomId === input.roomId ? Promise.resolve(null) : tx.get(oldRoomRef),
      tx.get(db.collection('tenants').where('roomId', '==', input.roomId)),
      tx.get(db.collection('roomBedAssignments').where('tenantId', '==', tenantId)),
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
    if (!sameAssignment) {
      const assignmentError = tenantReservationIntegrityError({
        reservations: tenantAssignmentsSnap.docs.map((doc) => ({ id: doc.id, ...doc.data() })),
        tenantId,
        roomId: oldRoomId,
        bedNumber: oldCanonicalBed,
      });
      if (assignmentError) throw new HttpsError('failed-precondition', assignmentError);
    }
    rejectRoomStatus(targetRoom.status, sameAssignment);
    const targetBed = canonicalBedLabel(targetRoom.capacity, input.bedNumber);
    if (!targetBed) throw new HttpsError('failed-precondition', 'Selected bed is outside the room capacity.');
    const oldBedRef = bedAssignmentRef(db, oldRoomId, oldCanonicalBed);
    const targetBedRef = bedAssignmentRef(db, targetRoom.id, targetBed);
    const targetInventoryRef = persistentBedspaceRef(db, targetRoom.id, targetBed);
    const [oldReservation, targetReservation, oldOccupants, targetInventory] = await Promise.all([
      tx.get(oldBedRef),
      oldBedRef.path === targetBedRef.path ? Promise.resolve(null) : tx.get(targetBedRef),
      oldRoomId === input.roomId
        ? Promise.resolve(targetOccupants)
        : tx.get(db.collection('tenants').where('roomId', '==', oldRoomId)),
      tx.get(targetInventoryRef),
    ]);
    if (!sameAssignment) {
      rejectUnavailableBedspace(targetInventory, { roomId: targetRoom.id, bedNumber: targetBed });
    }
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
    const targetTenantRecords = targetOccupants.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    if (hasConflictingBedAssignment({
      tenants: targetTenantRecords, roomId: targetRoom.id, bedNumber: targetBed, tenantId,
    })) {
      throw new HttpsError('already-exists', 'That bed is occupied by another tenant.');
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
    }
    return {
      tenantId,
      assignmentChanged: !sameAssignment,
      roomNumber: targetRoom.roomNumber,
      bedNumber: targetBed,
    };
  }, 'Could not update the tenant. Please retry.');
  await logActivity(db, request, {
    type: result.assignmentChanged ? 'tenant_reassigned' : 'tenant_updated',
    title: result.assignmentChanged ? 'Tenant reassigned' : 'Tenant updated',
    description: result.assignmentChanged
      ? `Tenant assignment changed to Room ${result.roomNumber}, Bed ${result.bedNumber}.`
      : 'Tenant profile details were updated.',
    subjectType: 'tenant', subjectId: tenantId,
  });
  return result;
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
  const db = getFirestore();
  const payload = applicationPayload(applicationFields);
  const ref = db.doc(`guestApplications/${applicationId}`);
  const priorSnap = await ref.get();
  if (priorSnap.exists) {
    const prior = priorSnap.data();
    const samePayload = Object.entries(payload).every(([key, value]) => prior[key] === value);
    if (!samePayload) {
      throw new HttpsError('already-exists', 'This submission ID was already used for different application details.');
    }
    return { submitted: true, alreadySubmitted: true };
  }

  // Recheck current public availability on the server. This is only a
  // preference validation; application submission does not claim or reserve a bed.
  const preferredRoom = await publicRoomDetails(
    db,
    await db.doc(`rooms/${payload.preferredRoomId}`).get(),
  );
  if (preferredRoom.status !== 'available' ||
      !preferredRoom.inventoryInitialized || !preferredRoom.availabilityReliable ||
      !preferredRoom.bedspaces.some((space) =>
        space.position === payload.preferredPosition && space.status === 'available')) {
    throw new HttpsError(
      'failed-precondition',
      'That room or bunk position is no longer available to select. Choose another available option.',
    );
  }
  payload.preferredRoomNumber = preferredRoom.roomNumber;
  const ip = request.rawRequest && request.rawRequest.ip;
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
      acceptedRulesAt: new Date(now),
      conversionState: 'not_started',
    });
    if (limitRef) tx.set(limitRef, rateLimitData);
    return { alreadySubmitted: false };
  });
  if (!result.alreadySubmitted) await logActivity(db, request, {
    type: 'guest_application_submitted', title: 'Guest application submitted',
    description: 'A guest application was submitted for Admin review.',
    actorUid: 'anonymous', actorRole: 'guest',
    subjectType: 'guest_application', subjectId: applicationId,
  });
  return { submitted: true, alreadySubmitted: result.alreadySubmitted };
});

async function expireGuestApplicationIfDue(db, applicationId, nowMillis = Date.now()) {
  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  return db.runTransaction(async (tx) => {
    const applicationSnap = await tx.get(applicationRef);
    if (!applicationSnap.exists) return { status: 'missing', expired: false };
    const application = applicationSnap.data();
    if (application.status !== 'approved_awaiting_confirmation') {
      return { status: application.status, expired: false };
    }
    const storedDeadline = application.confirmationDeadlineAt?.toMillis?.();
    const approvedAt = application.approvedAt?.toMillis?.();
    if (!Number.isSafeInteger(storedDeadline)) {
      throw new HttpsError('failed-precondition', 'The approval confirmation deadline is missing or invalid.');
    }
    const wasLegacyOneDayDeadline = Number.isSafeInteger(approvedAt) &&
      storedDeadline === approvedAt + 24 * 60 * 60 * 1000;
    const deadline = wasLegacyOneDayDeadline
      ? confirmationDeadlineMillis(approvedAt) : storedDeadline;
    if (!isConfirmationDeadlineExpired(deadline, nowMillis)) {
      if (wasLegacyOneDayDeadline) {
        const bedspaceRef = typeof application.assignedBedspaceId === 'string'
          ? db.doc(`bedspaces/${application.assignedBedspaceId}`) : null;
        const bedspaceSnap = bedspaceRef ? await tx.get(bedspaceRef) : null;
        const bedspace = bedspaceSnap?.exists ? bedspaceSnap.data() : null;
        if (bedspace && bedspace.applicationId === applicationId &&
            bedspace.status === 'pending_application' &&
            bedspace.roomId === application.assignedRoomId &&
            bedspace.tenantId == null) {
          const extendedDeadline = Timestamp.fromMillis(deadline);
          tx.update(applicationRef, { confirmationDeadlineAt: extendedDeadline });
          tx.update(bedspaceRef, { claimExpiresAt: extendedDeadline });
          return { status: application.status, expired: false, deadlineExtended: true };
        }
      }
      return { status: application.status, expired: false };
    }

    const bedspaceId = application.assignedBedspaceId;
    const roomId = application.assignedRoomId;
    const bedNumber = typeof application.assignedBedNumber === 'string'
      ? application.assignedBedNumber.trim().toLowerCase() : '';
    const hasLocation = typeof bedspaceId === 'string' && bedspaceId &&
      typeof roomId === 'string' && roomId && bedNumber;
    const bedspaceRef = hasLocation
      ? db.doc(`bedspaces/${bedspaceId}`) : null;
    const roomRef = hasLocation ? db.doc(`rooms/${roomId}`) : null;
    const assignmentRef = hasLocation ? bedAssignmentRef(db, roomId, bedNumber) : null;
    const [bedspaceSnap, roomSnap, assignmentSnap, tenantsSnap, assignmentsSnap, applicationsSnap] = await Promise.all([
      bedspaceRef ? tx.get(bedspaceRef) : Promise.resolve(null),
      roomRef ? tx.get(roomRef) : Promise.resolve(null),
      assignmentRef ? tx.get(assignmentRef) : Promise.resolve(null),
      roomId ? tx.get(db.collection('tenants').where('roomId', '==', roomId)) : Promise.resolve(null),
      roomId ? tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomId)) : Promise.resolve(null),
      bedspaceId ? tx.get(db.collection('guestApplications').where('assignedBedspaceId', '==', bedspaceId)) : Promise.resolve(null),
    ]);
    const roomAssignments = assignmentsSnap?.docs || [];
    const matchingAssignments = roomAssignments.filter((document) =>
      String(document.data().bedNumber || '').trim().toLowerCase() === bedNumber);
    const tenantClaims = (tenantsSnap?.docs || []).filter((document) => {
      const tenant = document.data();
      if (!reservingTenantStatuses.has(tenant.status)) return false;
      const tenantBed = typeof tenant.bedNumber === 'string'
        ? tenant.bedNumber.trim().toLowerCase() : '';
      return !tenantBed || tenantBed === bedNumber;
    });
    const otherApplicationClaims = (applicationsSnap?.docs || []).filter((document) =>
      document.id !== applicationId && !['expired', 'cancelled', 'rejected'].includes(document.data().status));
    const ownsClaim = hasLocation && roomSnap?.exists && bedspaceSnap?.exists &&
      bedspaceSnap.data().applicationId === applicationId &&
      bedspaceSnap.data().status === 'pending_application' &&
      bedspaceSnap.data().roomId === roomId &&
      bedspaceSnap.data().legacyBedNumber?.trim?.().toLowerCase() === bedNumber &&
      bedspaceSnap.data().tenantId == null &&
      assignmentSnap && !assignmentSnap.exists && matchingAssignments.length === 0 &&
      tenantClaims.length === 0 && otherApplicationClaims.length === 0;
    const claimNeedsReview = Boolean(bedspaceSnap?.exists && !ownsClaim);
    const expiredAt = Timestamp.fromMillis(nowMillis);
    tx.update(applicationRef, {
      status: 'expired',
      reservationStatus: claimNeedsReview ? 'expired_review_required' : 'expired',
      expiredAt,
      expirationReason: claimNeedsReview
        ? 'confirmation_deadline_elapsed_review_required'
        : 'confirmation_deadline_elapsed',
      expirationReviewRequired: claimNeedsReview,
      confirmationTokenCiphertext: FieldValue.delete(),
      updatedAt: expiredAt,
    });
    if (ownsClaim) {
      tx.update(bedspaceRef, {
        status: 'available',
        applicationId: FieldValue.delete(),
        claimExpiresAt: FieldValue.delete(),
        claimedAt: FieldValue.delete(),
        updatedAt: expiredAt,
        updatedBy: 'system:confirmation_expiry',
      });
      if (roomSnap?.exists) {
        tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
      }
    }
    return {
      status: 'expired',
      expired: true,
      claimReleased: Boolean(ownsClaim),
      reviewRequired: claimNeedsReview,
    };
  });
}

/** Safely releases a confirmed claim after the selected Manila date has elapsed. */
async function expireConfirmedGuestApplicationIfDue(db, applicationId, nowMillis = Date.now()) {
  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  return runAdminTransaction(db, async (tx) => {
    const applicationSnap = await tx.get(applicationRef);
    if (!applicationSnap.exists) return { status: 'missing', expired: false };
    const application = applicationSnap.data();
    if (application.status !== 'confirmed_awaiting_move_in') {
      return { status: application.status, expired: false };
    }
    const moveInDate = application.confirmedMoveInDate || application.intendedMoveInDate;
    if (typeof moveInDate !== 'string' ||
        !/^\d{4}-\d{2}-\d{2}$/.test(moveInDate) ||
        moveInDate >= manilaCalendarDate(nowMillis)) {
      return { status: application.status, expired: false };
    }

    const roomId = application.assignedRoomId;
    const bedspaceId = application.assignedBedspaceId;
    const bedNumber = typeof application.assignedBedNumber === 'string'
      ? application.assignedBedNumber.trim().toLowerCase() : '';
    const hasLocation = typeof roomId === 'string' && roomId &&
      typeof bedspaceId === 'string' && bedspaceId && bedNumber;
    const roomRef = hasLocation ? db.doc(`rooms/${roomId}`) : null;
    const bedspaceRef = hasLocation ? db.doc(`bedspaces/${bedspaceId}`) : null;
    const assignmentRef = hasLocation ? bedAssignmentRef(db, roomId, bedNumber) : null;
    const [roomSnap, bedspaceSnap, assignmentSnap, tenantsSnap, assignmentsSnap, applicationsSnap] =
      await Promise.all([
        roomRef ? tx.get(roomRef) : Promise.resolve(null),
        bedspaceRef ? tx.get(bedspaceRef) : Promise.resolve(null),
        assignmentRef ? tx.get(assignmentRef) : Promise.resolve(null),
        roomId ? tx.get(db.collection('tenants').where('roomId', '==', roomId)) : Promise.resolve(null),
        roomId ? tx.get(db.collection('roomBedAssignments').where('roomId', '==', roomId)) : Promise.resolve(null),
        bedspaceId ? tx.get(db.collection('guestApplications').where('assignedBedspaceId', '==', bedspaceId)) : Promise.resolve(null),
      ]);
    const roomAssignments = assignmentsSnap?.docs || [];
    const bedAssignments = roomAssignments.filter((document) =>
      String(document.data().bedNumber || '').trim().toLowerCase() === bedNumber);
    const tenantClaims = (tenantsSnap?.docs || []).filter((document) => {
      const tenant = document.data();
      if (!reservingTenantStatuses.has(tenant.status)) return false;
      const tenantBed = typeof tenant.bedNumber === 'string'
        ? tenant.bedNumber.trim().toLowerCase() : '';
      return !tenantBed || tenantBed === bedNumber;
    });
    const otherApplicationClaims = (applicationsSnap?.docs || []).filter((document) =>
      document.id !== applicationId && !['expired', 'cancelled', 'rejected'].includes(document.data().status));
    const bedspace = bedspaceSnap?.exists ? bedspaceSnap.data() : null;
    const mayRelease = Boolean(
      hasLocation && roomSnap?.exists && bedspace &&
      bedspace.roomId === roomId && bedspace.applicationId === applicationId &&
      bedspace.status === 'reserved' && bedspace.tenantId == null &&
      bedspace.legacyBedNumber?.trim?.().toLowerCase() === bedNumber &&
      assignmentSnap && !assignmentSnap.exists &&
      bedAssignments.length === 0 && tenantClaims.length === 0 &&
      otherApplicationClaims.length === 0,
    );
    const expiredAt = Timestamp.fromMillis(nowMillis);
    tx.update(applicationRef, {
      status: 'expired',
      reservationStatus: mayRelease ? 'expired' : 'expired_review_required',
      expiredAt,
      expirationReason: mayRelease
        ? 'agreed_move_in_date_elapsed'
        : 'agreed_move_in_date_elapsed_review_required',
      expirationReviewRequired: !mayRelease,
      updatedAt: expiredAt,
    });
    if (mayRelease) {
      tx.update(bedspaceRef, {
        status: 'available',
        applicationId: FieldValue.delete(),
        claimExpiresAt: FieldValue.delete(),
        claimedAt: FieldValue.delete(),
        updatedAt: expiredAt,
        updatedBy: 'system:guest_move_in_expiry',
      });
      tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
    }
    return {
      status: 'expired',
      expired: true,
      claimReleased: mayRelease,
      reviewRequired: !mayRelease,
    };
  }, 'Could not safely expire the guest application. Admin review is required.');
}

function applicantConfirmationFields(application) {
  const deadline = application.confirmationDeadlineAt?.toMillis?.();
  const approvedAt = application.approvedAt?.toMillis?.();
  const confirmedAt = application.applicantConfirmedAt?.toMillis?.();
  const expiredAt = application.expiredAt?.toMillis?.();
  const earliestMoveInDate = Number.isSafeInteger(approvedAt)
    ? [manilaCalendarDate(approvedAt), manilaCalendarDate()].sort().at(-1)
    : null;
  return {
    status: application.status,
    roomNumber: typeof application.assignedRoomNumber === 'string'
      ? application.assignedRoomNumber : '',
    bunkNumber: Number.isInteger(application.assignedBunkNumber)
      ? application.assignedBunkNumber : null,
    position: ['upper', 'lower'].includes(application.assignedPosition)
      ? application.assignedPosition : null,
    intendedMoveInDate: typeof application.confirmedMoveInDate === 'string'
      ? application.confirmedMoveInDate
      : typeof application.intendedMoveInDate === 'string' ? application.intendedMoveInDate : null,
    earliestMoveInDate,
    latestMoveInDate: Number.isSafeInteger(approvedAt)
      ? addCalendarDays(manilaCalendarDate(approvedAt), 7) : null,
    approvedAtMillis: Number.isSafeInteger(approvedAt) ? approvedAt : null,
    confirmationDeadlineMillis: Number.isSafeInteger(deadline) ? deadline : null,
    applicantConfirmedAtMillis: Number.isSafeInteger(confirmedAt) ? confirmedAt : null,
    expiredAtMillis: Number.isSafeInteger(expiredAt) ? expiredAt : null,
  };
}

function validateApplicantConfirmationToken(application, token) {
  if (!confirmationTokenMatches(token, application.confirmationTokenHash)) {
    throw new HttpsError('permission-denied', 'This application confirmation link is invalid.');
  }
}

async function markGuestApplicationInvitationFailed(db, applicationId, code = 'delivery_failed') {
  const ref = db.doc(`guestApplications/${applicationId}`);
  await db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists || snapshot.data().confirmationEmailStatus === 'sent') return;
    tx.update(ref, {
      confirmationEmailStatus: code === 'provider_not_configured' ? 'not_configured' : 'failed',
      confirmationEmailFailureCode: code,
      confirmationEmailAttemptId: FieldValue.delete(),
      confirmationEmailLeaseUntil: FieldValue.delete(),
    });
  });
}

/** Admin detail views trigger expiry without requiring a scheduled cleanup job. */
exports.refreshGuestApplicationExpiry = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => key !== 'applicationId')) {
    throw new HttpsError('invalid-argument', 'Application expiry request is invalid.');
  }
  const applicationId = text(data.applicationId, 'Application', 150, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId)) {
    throw new HttpsError('invalid-argument', 'Application identifier is invalid.');
  }
  return expireGuestApplicationIfDue(db, applicationId);
});

async function sendGuestApplicationInvitation(db, applicationId, token, { resend = false } = {}) {
  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  let failureStage = 'configuration';
  const preparationError = (error, stage, message) => {
    failureStage = stage;
    const reason = guestInvitationFailureReason(error);
    console.warn('Guest confirmation invitation preparation failed.', {
      stage,
      reason,
    });
    const wrapped = new HttpsError('failed-precondition', message);
    wrapped.guestEmailFailureReason = reason;
    return wrapped;
  };
  const nowMillis = Date.now();
  const apiKey = resendApiKey.value();
  const from = guestApplicationEmailFrom.value().trim();
  const baseUrl = guestApplicationConfirmationBaseUrl.value().trim().replace(/\/$/, '');
  const runningInEmulator = process.env.FUNCTIONS_EMULATOR === 'true';
  const emailTransport = resolveGuestEmailTransport({
    runningInEmulator,
    localTransport: process.env.GUEST_EMAIL_LOCAL_TRANSPORT,
  });
  const gmailUser = runningInEmulator
    ? (process.env.GMAIL_SMTP_USER || '').trim()
    : '';
  const gmailAppPassword = runningInEmulator
    ? (process.env.GMAIL_SMTP_APP_PASSWORD || '').trim()
    : '';
  const testRecipientOverride = runningInEmulator
    ? (process.env.GUEST_EMAIL_TEST_RECIPIENT_OVERRIDE || '').trim()
    : '';
  const allowDirectApplicant = runningInEmulator &&
    emailTransport === 'gmail_smtp' &&
    String(process.env.GUEST_EMAIL_ALLOW_DIRECT_APPLICANT || '').trim().toLowerCase() === 'true';
  const allowLanDemoBaseUrl = runningInEmulator &&
    String(process.env.GUEST_EMAIL_ALLOW_LAN_DEMO_BASE_URL || '').trim().toLowerCase() === 'true';
  const providerConfigured = isGuestEmailProviderConfigured({
    transport: emailTransport,
    baseUrl,
    resendApiKey: apiKey,
    resendFrom: from,
    gmailUser,
    gmailAppPassword,
    allowLanDemoBaseUrl,
  });
  const result = await runAdminTransaction(db, async (tx) => {
      failureStage = 'application_validation';
      const snapshot = await tx.get(applicationRef);
      if (!snapshot.exists) throw new HttpsError('not-found', 'Application not found.');
      const application = snapshot.data();
      if (application.status !== 'approved_awaiting_confirmation') {
        throw new HttpsError('failed-precondition', 'This application is not awaiting confirmation.');
      }
      const deadline = application.confirmationDeadlineAt?.toMillis?.();
      if (!Number.isSafeInteger(deadline) || isConfirmationDeadlineExpired(deadline, nowMillis)) {
        return { status: 'expired' };
      }
      const emulatorDecision = resolveGuestEmailEmulatorDelivery({
        runningInEmulator,
        enabled: enableGuestEmailDelivery.value(),
        recipient: application.email,
        allowlist: guestEmailTestRecipientAllowlist.value(),
        overrideRecipient: testRecipientOverride,
        transport: emailTransport,
        allowDirectApplicant,
      });
      if (application.confirmationEmailStatus === 'sent' && !resend) {
        return { status: 'sent' };
      }
      if (application.confirmationEmailStatus === 'sent' && resend && !providerConfigured) {
        return { status: 'sent', resendUnavailable: true };
      }
      const lockUntil = application.confirmationEmailLeaseUntil?.toMillis?.();
      if (application.confirmationEmailStatus === 'sending' &&
          Number.isSafeInteger(lockUntil) && lockUntil > nowMillis) {
        return { status: 'pending' };
      }
      const attemptCount = Number.isSafeInteger(application.confirmationEmailAttemptCount)
        ? application.confirmationEmailAttemptCount + 1 : 1;
      if (!providerConfigured) {
        tx.update(applicationRef, {
          confirmationEmailStatus: 'not_configured',
          confirmationEmailAttemptCount: attemptCount,
          confirmationEmailLastAttemptAt: FieldValue.serverTimestamp(),
          confirmationEmailFailureCode: 'provider_not_configured',
          confirmationEmailAttemptId: FieldValue.delete(),
          confirmationEmailLeaseUntil: FieldValue.delete(),
        });
        return { status: 'not_configured' };
      }
      if (!emulatorDecision.allowed) {
        tx.update(applicationRef, {
          confirmationEmailStatus: emulatorDecision.status,
          confirmationEmailAttemptCount: attemptCount,
          confirmationEmailLastAttemptAt: FieldValue.serverTimestamp(),
          confirmationEmailFailureCode: emulatorDecision.status === 'blocked'
            ? 'recipient_not_allowlisted' : 'emulator_delivery_disabled',
          confirmationEmailAttemptId: FieldValue.delete(),
          confirmationEmailLeaseUntil: FieldValue.delete(),
        });
        return { status: emulatorDecision.status };
      }
      failureStage = 'token_recovery';
      const encryptionSecret = guestConfirmationTokenEncryptionKey.value();
      let emailToken = token || decryptConfirmationToken(
        application.confirmationTokenCiphertext,
        encryptionSecret,
      );
      let recoveredCiphertext = null;
      if (!token && !encryptionSecret) {
        tx.update(applicationRef, {
          confirmationEmailStatus: 'not_configured',
          confirmationEmailAttemptCount: attemptCount,
          confirmationEmailLastAttemptAt: FieldValue.serverTimestamp(),
          confirmationEmailFailureCode: 'token_retry_not_configured',
          confirmationEmailAttemptId: FieldValue.delete(),
          confirmationEmailLeaseUntil: FieldValue.delete(),
        });
        return { status: 'not_configured' };
      }
      if (!token && !emailToken) {
        if (!canSafelyRecoverUnencryptedGuestConfirmationToken(application)) {
          const error = new HttpsError(
            'failed-precondition',
            'The existing confirmation link cannot be safely recovered because delivery may already have occurred.',
          );
          error.guestEmailFailureReason = 'confirmation_token_unavailable';
          throw error;
        }
        // Earlier approvals may have been made while token encryption was not
        // configured. Rotate only when the stored token cannot be recovered
        // and this application's email state proves that no invitation was sent.
        emailToken = createConfirmationToken();
        try {
          recoveredCiphertext = encryptConfirmationToken(emailToken, encryptionSecret);
        } catch (error) {
          throw preparationError(
            error,
            'token_recovery',
            'The confirmation token could not be prepared. Check the local token-encryption configuration.',
          );
        }
      }
      if (!confirmationTokenMatches(emailToken, application.confirmationTokenHash)) {
        if (!recoveredCiphertext) {
          const error = new HttpsError('failed-precondition', 'The confirmation link is unavailable.');
          error.guestEmailFailureReason = 'confirmation_token_unavailable';
          throw error;
        }
      }
      // Reuse an expired in-flight attempt ID so Resend idempotency protects
      // against a provider acceptance followed by a function crash.
      const attemptId = application.confirmationEmailStatus === 'sending' &&
          typeof application.confirmationEmailAttemptId === 'string'
        ? application.confirmationEmailAttemptId
        : application.confirmationEmailFailureCode === 'delivery_unknown' &&
            typeof application.confirmationEmailAttemptId === 'string'
        ? application.confirmationEmailAttemptId : crypto.randomUUID();
      tx.update(applicationRef, {
        ...(recoveredCiphertext
          ? {
            confirmationTokenHash: hashConfirmationToken(emailToken),
            confirmationTokenCiphertext: recoveredCiphertext,
            confirmationLinkRotatedAt: FieldValue.serverTimestamp(),
          }
          : {}),
        confirmationEmailStatus: 'sending',
        confirmationEmailAttemptCount: attemptCount,
        confirmationEmailLastAttemptAt: FieldValue.serverTimestamp(),
        confirmationEmailAttemptId: attemptId,
        confirmationEmailLeaseUntil: Timestamp.fromMillis(nowMillis + 2 * 60 * 1000),
        confirmationEmailFailureCode: FieldValue.delete(),
      });
      const confirmationUrl = `${baseUrl}/#/portal/application-confirm?applicationId=${encodeURIComponent(applicationId)}&token=${encodeURIComponent(emailToken)}`;
      failureStage = 'payload_construction';
      let payload;
      try {
        payload = buildGuestApplicationConfirmationEmail({
          email: emulatorDecision.recipient,
          applicantName: application.fullName,
          applicantFirstName: application.firstName,
          roomNumber: application.assignedRoomNumber,
          bunkNumber: application.assignedBunkNumber ?? application.assignedBedNumber,
          position: application.assignedPosition,
          confirmationDeadlineMillis: deadline,
          confirmationUrl,
          testMode: emulatorDecision.overrideUsed === true,
          testApplicationId: emulatorDecision.overrideUsed === true
            ? applicationId : undefined,
          allowLanDemoBaseUrl,
        });
      } catch (error) {
        throw preparationError(
          error,
          'payload_construction',
          'The saved application or assignment details are incomplete, so the invitation could not be prepared.',
        );
      }
      return {
        status: 'send',
        payload,
        attemptId,
        attemptCount,
        testOverrideUsed: emulatorDecision.overrideUsed === true,
        originalRecipientRedirected:
          emulatorDecision.originalRecipientRedirected === true,
      };
    }, 'Could not prepare the applicant confirmation email. Please retry.');

  if (result.status !== 'send') return result;

  if (result.testOverrideUsed && result.originalRecipientRedirected) {
    console.info('Guest invitation recipient redirected to local test override. No recipient, applicant, or token data logged.', {
      originalRecipientRedirected: true,
      testOverrideUsed: true,
    });
  }

  let deliveryStatus = 'sent';
  let failureCode = null;
  let safeFailureReason = null;
  failureStage = 'provider_request';
  try {
    if (emailTransport === 'gmail_smtp') {
      await sendWithGmailSmtp({
        user: gmailUser,
        appPassword: gmailAppPassword,
        message: result.payload,
      });
    } else {
      await sendWithResend({
        apiKey: resendApiKey.value(),
        from: guestApplicationEmailFrom.value().trim(),
        message: result.payload,
        idempotencyKey: `guest-application-${applicationId}-${result.attemptId}`,
      });
    }
  } catch (error) {
    deliveryStatus = error.code === 'email-provider-not-configured'
      ? 'not_configured' : 'failed';
    safeFailureReason = guestInvitationFailureReason(error);
    failureCode = error.code === 'email-delivery-unknown'
      ? 'delivery_unknown'
      : error.code === 'email-provider-not-configured'
        ? 'provider_not_configured' : 'delivery_failed';
    console.warn('Guest confirmation invitation failed.', {
      stage: failureStage,
      reason: safeFailureReason,
      providerStatus: Number.isInteger(error.providerStatus)
        ? error.providerStatus : undefined,
    });
  }
  await db.runTransaction(async (tx) => {
    const current = await tx.get(applicationRef);
    if (!current.exists || current.data().confirmationEmailAttemptId !== result.attemptId) return;
    tx.update(applicationRef, {
      confirmationEmailStatus: deliveryStatus,
      confirmationEmailSentAt: deliveryStatus === 'sent' ? FieldValue.serverTimestamp() : FieldValue.delete(),
      confirmationEmailFailureCode: failureCode || FieldValue.delete(),
      confirmationEmailAttemptId: failureCode === 'provider_result_unconfirmed'
        ? result.attemptId : FieldValue.delete(),
      confirmationEmailLeaseUntil: FieldValue.delete(),
    });
  });
  return {
    status: deliveryStatus,
    failureReason: safeFailureReason,
    testOverrideUsed: result.testOverrideUsed === true,
  };
}

/** Admin-only approval atomically claims one persistent bedspace and starts the seven-day clock. */
exports.approveGuestApplication = onCall({
  secrets: [resendApiKey, guestConfirmationTokenEncryptionKey],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['applicationId', 'roomId', 'bedspaceId', 'intendedMoveInDate'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Application approval data is invalid.');
  }
  const applicationId = text(data.applicationId, 'Application', 150, true);
  const roomId = text(data.roomId, 'Room', 150, true);
  const bedspaceId = text(data.bedspaceId, 'Bedspace', 220, true);
  const intendedMoveInDate = text(data.intendedMoveInDate, 'Intended move-in date', 10, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId) || !/^[A-Za-z0-9_-]+$/.test(roomId) ||
      bedspaceId.includes('/')) {
    throw new HttpsError('invalid-argument', 'Application, room, or bedspace identifier is invalid.');
  }

  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  const roomRef = db.doc(`rooms/${roomId}`);
  const inventoryRef = db.doc(`bedspaces/${bedspaceId}`);
  const token = createConfirmationToken();
  const tokenHash = hashConfirmationToken(token);
  let tokenCiphertext = null;
  try {
    tokenCiphertext = encryptConfirmationToken(
      token,
      guestConfirmationTokenEncryptionKey.value(),
    );
  } catch (_) {
    // Approval remains available when the optional retry-encryption secret is not configured.
  }

  // If this exact sleeping space has an expired application claim, release it
  // transactionally before trying to claim it for the new application.
  const initialInventory = await inventoryRef.get();
  const previousApplicationId = initialInventory.exists &&
    ['pending_application', 'reserved'].includes(initialInventory.data().status)
    ? initialInventory.data().applicationId : null;
  if (typeof previousApplicationId === 'string' && previousApplicationId !== applicationId) {
    const prior = await db.doc(`guestApplications/${previousApplicationId}`).get();
    const deadline = prior.exists
      ? prior.data().confirmationDeadlineAt?.toMillis?.() : null;
    if (prior.exists && prior.data().status === 'approved_awaiting_confirmation' &&
        Number.isSafeInteger(deadline) && isConfirmationDeadlineExpired(deadline)) {
      await expireGuestApplicationIfDue(db, previousApplicationId);
    }
  }

  const result = await runAdminTransaction(db, async (tx) => {
    const [applicationSnap, roomSnap, inventorySnap, tenantsSnap] =
      await Promise.all([
        tx.get(applicationRef),
        tx.get(roomRef),
        tx.get(inventoryRef),
        tx.get(db.collection('tenants').where('roomId', '==', roomId)),
      ]);
    if (!applicationSnap.exists) throw new HttpsError('not-found', 'Application not found.');
    if (applicationSnap.data().status !== 'pending') {
      throw new HttpsError('failed-precondition', 'Only a pending application can be approved.');
    }
    if (!roomSnap.exists || !inventorySnap.exists) {
      throw new HttpsError('not-found', 'The selected room or bedspace was not found.');
    }
    const room = roomSnap.data();
    const inventory = inventorySnap.data();
    if (room.status !== 'available') {
      throw new HttpsError('failed-precondition', 'The selected room is not available for assignment.');
    }
    if (!Number.isInteger(room.capacity) || room.capacity < 1 || room.capacity > MAX_ROOM_BEDSPACES) {
      throw new HttpsError('failed-precondition', 'The selected room has invalid bedspace capacity.');
    }
    const expected = expectedRoomBedspaces(roomId, room.roomNumber, room.capacity)
      .find((space) => space.id === bedspaceId);
    if (!expected || inventory.roomId !== roomId ||
        inventory.roomNumber !== room.roomNumber ||
        inventory.bunkNumber !== expected.data.bunkNumber ||
        inventory.position !== expected.data.position ||
        inventory.legacyBedNumber !== expected.data.legacyBedNumber ||
        bedspaceIdForLabel(roomId, inventory.legacyBedNumber) !== bedspaceId) {
      throw new HttpsError('failed-precondition', 'The selected bedspace does not match this room inventory.');
    }
    if (inventory.status === 'unavailable') {
      throw new HttpsError('failed-precondition', 'The selected bedspace is marked unavailable.');
    }
    if (inventory.status !== 'available' || inventory.applicationId != null || inventory.tenantId != null) {
      throw new HttpsError('already-exists', 'That bedspace is already claimed or assigned. Refresh and select another space.');
    }
    const legacyBedNumber = expected.data.legacyBedNumber;
    const reservationRef = bedAssignmentRef(db, roomId, legacyBedNumber);
    const reservationSnap = await tx.get(reservationRef);
    if (reservationSnap.exists) {
      throw new HttpsError('already-exists', 'That bedspace already has an assignment. Refresh and select another space.');
    }
    const occupied = tenantsSnap.docs.some((tenantDoc) => {
      const tenant = tenantDoc.data();
      return reservingTenantStatuses.has(tenant.status) &&
        typeof tenant.bedNumber === 'string' &&
        tenant.bedNumber.trim().toLowerCase() === legacyBedNumber.toLowerCase();
    });
    if (occupied) throw new HttpsError('already-exists', 'That bedspace is occupied. Refresh and select another space.');

    const nowMillis = Date.now();
    if (!isWithinSevenDayMoveInWindow(intendedMoveInDate, nowMillis)) {
      throw new HttpsError('invalid-argument', 'Choose an intended move-in date from today through seven calendar days after approval (Manila time).');
    }
    const approvedAt = Timestamp.fromMillis(nowMillis);
    const confirmationDeadlineAt = Timestamp.fromMillis(confirmationDeadlineMillis(nowMillis));
    tx.update(inventoryRef, {
      status: 'pending_application',
      applicationId,
      claimedAt: approvedAt,
      claimExpiresAt: confirmationDeadlineAt,
      updatedAt: approvedAt,
      updatedBy: request.auth.uid,
    });
    tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
    tx.update(applicationRef, {
      status: 'approved_awaiting_confirmation',
      reservationStatus: 'pending_confirmation',
      assignedRoomId: roomId,
      assignedRoomNumber: room.roomNumber,
      assignedBedspaceId: bedspaceId,
      assignedBedNumber: legacyBedNumber,
      assignedBunkNumber: expected.data.bunkNumber,
      assignedPosition: expected.data.position,
      intendedMoveInDate,
      approvedAt,
      confirmationDeadlineAt,
      confirmationTokenHash: tokenHash,
      confirmationTokenCiphertext: tokenCiphertext,
      confirmationEmailStatus: 'pending',
      confirmationEmailAttemptCount: 0,
      approvedBy: request.auth.uid,
      updatedAt: approvedAt,
    });
    return {
      roomNumber: room.roomNumber,
      bedNumber: legacyBedNumber,
      bunkNumber: expected.data.bunkNumber,
      position: expected.data.position,
      intendedMoveInDate,
      confirmationDeadlineMillis: confirmationDeadlineAt.toMillis(),
    };
  }, 'Could not approve the application. Refresh availability and retry.');

  await logActivity(db, request, {
    type: 'guest_application_approved',
    title: 'Guest application approved',
    description: `A bedspace in Room ${result.roomNumber} was claimed for an approved application.`,
    subjectType: 'guest_application', subjectId: applicationId,
  });
  let email;
  try {
    email = await sendGuestApplicationInvitation(db, applicationId, token);
  } catch (error) {
    await markGuestApplicationInvitationFailed(
      db,
      applicationId,
      error.code === 'email-provider-not-configured' ? 'provider_not_configured' : 'delivery_failed',
    );
    console.warn('Guest application invitation attempt failed.', {
      applicationId,
      code: error.code || 'delivery_failed',
    });
    email = { status: error.code === 'email-provider-not-configured' ? 'not_configured' : 'failed' };
  }
  return {
    ...result,
    confirmationEmailStatus: email.status,
    testOverrideUsed: email.testOverrideUsed === true,
  };
});

/** Admin retry resends the same hashed-token invitation without changing the deadline or token. */
exports.retryGuestApplicationConfirmationEmail = onCall({
  secrets: [resendApiKey, guestConfirmationTokenEncryptionKey],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['applicationId', 'resend'].includes(key)) ||
      (data.resend != null && typeof data.resend !== 'boolean')) {
    throw new HttpsError('invalid-argument', 'Email retry request is invalid.');
  }
  const applicationId = text(data.applicationId, 'Application', 150, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId)) {
    throw new HttpsError('invalid-argument', 'Application identifier is invalid.');
  }
  const expiration = await expireGuestApplicationIfDue(db, applicationId);
  if (expiration.expired === true || expiration.status === 'expired') {
    return { status: 'expired' };
  }
  try {
    const result = await sendGuestApplicationInvitation(
      db,
      applicationId,
      undefined,
      { resend: data.resend === true },
    );
    return {
      status: result.status,
      failureReason: result.failureReason,
      testOverrideUsed: result.testOverrideUsed === true,
      resendUnavailable: result.resendUnavailable === true,
    };
  } catch (error) {
    const failureReason = guestInvitationFailureReason(error);
    await markGuestApplicationInvitationFailed(
      db,
      applicationId,
      error.code === 'email-provider-not-configured'
        ? 'provider_not_configured'
        : error.code === 'email-delivery-unknown'
          ? 'delivery_unknown'
          : 'delivery_failed',
    );
    console.warn('Guest application invitation retry failed.', {
      stage: error.guestEmailFailureReason
        ? 'token_or_message_preparation'
        : error.providerStatus != null
          ? 'provider_request'
          : 'retry_validation_or_preparation',
      reason: failureReason,
      providerStatus: Number.isInteger(error.providerStatus)
        ? error.providerStatus : undefined,
    });
    return {
      status: error.code === 'email-provider-not-configured' ? 'not_configured' : 'failed',
      failureReason,
    };
  }
});

/** Reuses a recoverable invitation token; only rotates when no prior delivery could use it. */
exports.createGuestApplicationConfirmationLink = onCall({
  secrets: [guestConfirmationTokenEncryptionKey],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  const db = await requireAdmin(request.auth.uid);
  if (Object.keys(request.data || {}).some((key) => key !== 'applicationId')) {
    throw new HttpsError('invalid-argument', 'Application link request is invalid.');
  }
  const applicationId = text(request.data?.applicationId, 'Application', 150, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId)) {
    throw new HttpsError('invalid-argument', 'Application identifier is invalid.');
  }
  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  await expireGuestApplicationIfDue(db, applicationId);
  const result = await runAdminTransaction(db, async (tx) => {
    const applicationSnap = await tx.get(applicationRef);
    if (!applicationSnap.exists) throw new HttpsError('not-found', 'Application not found.');
    const application = applicationSnap.data();
    if (application.status !== 'approved_awaiting_confirmation') {
      throw new HttpsError('failed-precondition', 'This application is not awaiting applicant confirmation.');
    }
    const deadline = application.confirmationDeadlineAt?.toMillis?.();
    if (!Number.isSafeInteger(deadline) || isConfirmationDeadlineExpired(deadline)) {
      throw new HttpsError('failed-precondition', 'The applicant confirmation deadline has expired.');
    }
    if (typeof application.assignedBedspaceId !== 'string' ||
        !application.assignedBedspaceId.trim() ||
        application.assignedBedspaceId.includes('/')) {
      throw new HttpsError('failed-precondition', 'The assigned bedspace is missing; Admin review is required.');
    }
    const bedspaceRef = db.doc(`bedspaces/${application.assignedBedspaceId}`);
    const bedspaceSnap = await tx.get(bedspaceRef);
    if (!bedspaceSnap.exists || bedspaceSnap.data().applicationId !== applicationId ||
        bedspaceSnap.data().status !== 'pending_application') {
      throw new HttpsError('failed-precondition', 'The bedspace claim is no longer valid; Admin review is required.');
    }
    const encryptionKey = guestConfirmationTokenEncryptionKey.value();
    const recoveredToken = decryptConfirmationToken(
      application.confirmationTokenCiphertext,
      encryptionKey,
    );
    if (recoveredToken && confirmationTokenMatches(
      recoveredToken,
      application.confirmationTokenHash,
    )) {
      return {
        confirmationDeadlineMillis: deadline,
        confirmationToken: recoveredToken,
        reusedExistingLink: true,
        replacedExistingToken: false,
      };
    }

    // A sent or ambiguously delivered message may already contain the current
    // token. Never invalidate that applicant link just to satisfy a copy action.
    const deliveryMayHaveOccurred = application.confirmationEmailStatus === 'sent' ||
      application.confirmationEmailFailureCode === 'delivery_unknown' ||
      application.confirmationEmailStatus === 'sending';
    if (deliveryMayHaveOccurred) {
      throw new HttpsError(
        'failed-precondition',
        'The active confirmation link cannot be recovered safely. Resend the invitation or contact support; no replacement was created.',
      );
    }

    const token = createConfirmationToken();
    const tokenHash = hashConfirmationToken(token);
    let tokenCiphertext = null;
    try {
      tokenCiphertext = encryptConfirmationToken(token, encryptionKey);
    } catch (_) {
      // Emergency link copying remains available when retry encryption is not configured.
    }
    tx.update(applicationRef, {
      confirmationTokenHash: tokenHash,
      confirmationTokenCiphertext: tokenCiphertext,
      confirmationLinkRotatedAt: FieldValue.serverTimestamp(),
      confirmationLinkRotatedBy: request.auth.uid,
    });
    return {
      confirmationDeadlineMillis: deadline,
      confirmationToken: token,
      reusedExistingLink: false,
      replacedExistingToken: true,
    };
  }, 'Could not create the confirmation link. Please retry.');
  return result;
});

/** Public bearer-link lookup returns only room and confirmation status fields. */
exports.getGuestApplicationConfirmation = onCall(async (request) => {
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['applicationId', 'token'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Confirmation link data is invalid.');
  }
  const applicationId = text(data.applicationId, 'Application', 150, true);
  const token = text(data.token, 'Confirmation token', 64, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId)) {
    throw new HttpsError('permission-denied', 'This application confirmation link is invalid.');
  }
  const db = getFirestore();
  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  const initialSnap = await applicationRef.get();
  if (!initialSnap.exists) throw new HttpsError('permission-denied', 'This application confirmation link is invalid.');
  validateApplicantConfirmationToken(initialSnap.data(), token);
  const result = await expireGuestApplicationIfDue(db, applicationId);
  const applicationSnap = await applicationRef.get();
  if (!applicationSnap.exists) throw new HttpsError('permission-denied', 'This application confirmation link is invalid.');
  const application = applicationSnap.data();
  validateApplicantConfirmationToken(application, token);
  if (['approved_awaiting_confirmation', 'confirmed_awaiting_move_in'].includes(application.status)) {
    if (typeof application.assignedBedspaceId !== 'string' ||
        !application.assignedBedspaceId.trim() ||
        application.assignedBedspaceId.includes('/')) {
      throw new HttpsError('failed-precondition', 'The assigned bedspace is missing; Admin review is required.');
    }
    const bedspaceRef = db.doc(`bedspaces/${application.assignedBedspaceId}`);
    const bedspaceSnap = await bedspaceRef.get();
    const expectedStatus = application.status === 'approved_awaiting_confirmation'
      ? 'pending_application' : 'reserved';
    if (!bedspaceSnap.exists || bedspaceSnap.data().applicationId !== applicationId ||
        bedspaceSnap.data().status !== expectedStatus ||
        bedspaceSnap.data().roomId !== application.assignedRoomId ||
        bedspaceSnap.data().legacyBedNumber !== application.assignedBedNumber) {
      throw new HttpsError('failed-precondition', 'The application bedspace claim needs Admin review.');
    }
  }
  return { ...applicantConfirmationFields(application), expired: result.expired === true };
});

/** Applicant confirmation is authorized only by the high-entropy, expiring link token. */
exports.confirmGuestApplication = onCall(async (request) => {
  const data = request.data || {};
  if (Object.keys(data).some((key) => !['applicationId', 'token', 'intendedMoveInDate'].includes(key))) {
    throw new HttpsError('invalid-argument', 'Confirmation data is invalid.');
  }
  const applicationId = text(data.applicationId, 'Application', 150, true);
  const token = text(data.token, 'Confirmation token', 64, true);
  const intendedMoveInDate = text(data.intendedMoveInDate, 'Intended move-in date', 10, true);
  if (!/^[A-Za-z0-9_-]+$/.test(applicationId)) {
    throw new HttpsError('permission-denied', 'This application confirmation link is invalid.');
  }
  const db = getFirestore();
  await expireGuestApplicationIfDue(db, applicationId);
  const applicationRef = db.doc(`guestApplications/${applicationId}`);
  const result = await runAdminTransaction(db, async (tx) => {
    const applicationSnap = await tx.get(applicationRef);
    if (!applicationSnap.exists) throw new HttpsError('permission-denied', 'This application confirmation link is invalid.');
    const application = applicationSnap.data();
    validateApplicantConfirmationToken(application, token);
    if (application.status === 'expired') {
      return { alreadyConfirmed: false, status: 'expired' };
    }
    const alreadyConfirmed = application.status === 'confirmed_awaiting_move_in';
    if (!alreadyConfirmed && application.status !== 'approved_awaiting_confirmation') {
      throw new HttpsError('failed-precondition', 'This application cannot be confirmed in its current state.');
    }
    const deadline = application.confirmationDeadlineAt?.toMillis?.();
    if (!Number.isSafeInteger(deadline)) {
      throw new HttpsError('failed-precondition', 'The confirmation deadline is missing or invalid.');
    }
    const approvedAtMillis = application.approvedAt?.toMillis?.();
    if (!Number.isSafeInteger(approvedAtMillis) ||
        !isWithinSevenDayMoveInWindow(intendedMoveInDate, approvedAtMillis)) {
      throw new HttpsError('invalid-argument', 'Choose an intended move-in date within the seven-day window shown on this page.');
    }
    const bedspaceRef = typeof application.assignedBedspaceId === 'string'
      ? db.doc(`bedspaces/${application.assignedBedspaceId}`) : null;
    const roomRef = typeof application.assignedRoomId === 'string'
      ? db.doc(`rooms/${application.assignedRoomId}`) : null;
    if (!bedspaceRef || !roomRef) {
      throw new HttpsError('failed-precondition', 'The assigned bedspace needs Admin review.');
    }
    const [bedspaceSnap, roomSnap] = await Promise.all([tx.get(bedspaceRef), tx.get(roomRef)]);
    const bedspace = bedspaceSnap.exists ? bedspaceSnap.data() : null;
    if (!bedspace || bedspace.applicationId !== applicationId ||
        bedspace.status !== (alreadyConfirmed ? 'reserved' : 'pending_application') ||
        bedspace.roomId !== application.assignedRoomId ||
        bedspace.legacyBedNumber !== application.assignedBedNumber ||
        bedspace.bunkNumber !== application.assignedBunkNumber ||
        bedspace.position !== application.assignedPosition ||
        !roomSnap.exists || roomSnap.data().status !== 'available') {
      throw new HttpsError('failed-precondition', 'The assigned bedspace is no longer valid. Contact DormEase for help.');
    }
    const nowMillis = Date.now();
    if (alreadyConfirmed) {
      if (application.confirmedMoveInDate !== intendedMoveInDate) {
        throw new HttpsError('failed-precondition', 'This application was already confirmed with a different move-in date. Contact DormEase for help.');
      }
      return { alreadyConfirmed: true, status: application.status };
    }
    if (intendedMoveInDate < manilaCalendarDate(nowMillis)) {
      throw new HttpsError('invalid-argument', 'The intended move-in date cannot be before today. Choose another date within the confirmation window.');
    }
    if (isConfirmationDeadlineExpired(deadline, nowMillis)) {
      const expiredAt = Timestamp.fromMillis(nowMillis);
      tx.update(applicationRef, {
        status: 'expired',
        reservationStatus: 'expired',
        expiredAt,
        expirationReason: 'confirmation_deadline_elapsed',
        confirmationTokenCiphertext: FieldValue.delete(),
        updatedAt: expiredAt,
      });
      tx.update(bedspaceRef, {
        status: 'available',
        applicationId: FieldValue.delete(),
        claimExpiresAt: FieldValue.delete(),
        claimedAt: FieldValue.delete(),
        updatedAt: expiredAt,
        updatedBy: 'system:confirmation_expiry',
      });
      tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
      return { alreadyConfirmed: false, status: 'expired' };
    }
    const confirmedAt = Timestamp.fromMillis(nowMillis);
    tx.update(applicationRef, {
      status: 'confirmed_awaiting_move_in',
      reservationStatus: 'confirmed',
      confirmedMoveInDate: intendedMoveInDate,
      applicantConfirmedAt: confirmedAt,
      confirmationTokenCiphertext: FieldValue.delete(),
      updatedAt: confirmedAt,
    });
    tx.update(bedspaceRef, {
      status: 'reserved',
      claimExpiresAt: FieldValue.delete(),
      updatedAt: confirmedAt,
    });
    tx.update(roomRef, { assignmentVersion: FieldValue.increment(1) });
    return { alreadyConfirmed: false, status: 'confirmed_awaiting_move_in' };
  }, 'Could not confirm this application. Please reload the confirmation page.');
  if (result.status === 'expired') {
    throw new HttpsError('deadline-exceeded', 'The seven-day confirmation deadline has passed. The bedspace claim has been released.');
  }
  if (!result.alreadyConfirmed && result.status === 'confirmed_awaiting_move_in') {
    await logActivity(db, request, {
      type: 'guest_application_confirmed',
      title: 'Applicant confirmed approval',
      description: 'An applicant confirmed their bedspace reservation and is awaiting move-in.',
      actorUid: 'anonymous', actorRole: 'applicant',
      subjectType: 'guest_application', subjectId: applicationId,
    });
  }
  return result;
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
  if (!['confirmed_awaiting_move_in', 'move_in_confirmed'].includes(first.status)) {
    throw new HttpsError('failed-precondition', 'The applicant must confirm approval before Admin can record actual move-in.');
  }
  if (!first.assignedRoomId || !first.assignedBedspaceId || !first.assignedBedNumber ||
      !first.applicantConfirmedAt) {
    throw new HttpsError('failed-precondition', 'This application has no verified applicant confirmation and bedspace assignment. Admin review is required.');
  }
  if (!manilaDateStart(first.confirmedMoveInDate || first.intendedMoveInDate)) {
    throw new HttpsError('failed-precondition', 'The applicant-confirmed intended move-in date is missing or invalid. Admin review is required.');
  }
  if (first.status === 'confirmed_awaiting_move_in' &&
      (first.assignedRoomId !== roomId || first.assignedBedNumber !== bedNumber ||
       normalizeEmail(first.email) !== email)) {
    throw new HttpsError('failed-precondition', 'Use the applicant email and assigned bedspace for actual move-in.');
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
    if (!['confirmed_awaiting_move_in', 'move_in_confirmed'].includes(app.status)) {
      throw new HttpsError('failed-precondition', 'The applicant must confirm approval before Admin can record actual move-in.');
    }
    if (!app.assignedRoomId || !app.assignedBedspaceId || !app.assignedBedNumber ||
        !app.applicantConfirmedAt) {
      throw new HttpsError('failed-precondition', 'This application has no verified applicant confirmation and bedspace assignment. Admin review is required.');
    }
    const scheduledMoveInDate = manilaDateStart(
      app.confirmedMoveInDate || app.intendedMoveInDate,
    );
    if (!scheduledMoveInDate) {
      throw new HttpsError('failed-precondition', 'The applicant-confirmed intended move-in date is missing or invalid. Admin review is required.');
    }
    if (app.status === 'confirmed_awaiting_move_in' &&
        (app.assignedRoomId !== roomId || app.assignedBedNumber !== bedNumber ||
         normalizeEmail(app.email) !== email)) {
      throw new HttpsError('failed-precondition', 'Use the applicant email and assigned bedspace for actual move-in.');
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
      actualMoveInConfirmedAt: FieldValue.serverTimestamp(),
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
      const inventoryRef = persistentBedspaceRef(db, roomId, bedNumber);
      const [appSnap, roomNow, occupants, userSnap, tenantSnap, bedSnap, emailProfiles, inventorySnap] = await Promise.all([
        tx.get(appRef),
        tx.get(roomRef),
        tx.get(db.collection('tenants').where('roomId', '==', roomId)),
        tx.get(db.doc(`users/${authUid}`)),
        tx.get(db.doc(`tenants/${authUid}`)),
        tx.get(bedRef),
        tx.get(db.collection('users').where('username', '==', email)),
        tx.get(inventoryRef),
      ]);
      if (!appSnap.exists) throw new HttpsError('not-found', 'Application not found.');
      const app = appSnap.data();
      const scheduledMoveInDate = manilaDateStart(
        app.confirmedMoveInDate || app.intendedMoveInDate,
      );
      if (!scheduledMoveInDate) {
        throw new HttpsError('failed-precondition', 'The applicant-confirmed intended move-in date is missing or invalid. Admin review is required.');
      }
      if (app.status === 'converted' && app.convertedTenantId === authUid) {
        return { alreadyConverted: true };
      }
      if (app.status !== 'move_in_confirmed' || app.conversionToken !== token) {
        throw new HttpsError('aborted', 'The application conversion claim expired.');
      }
      if (app.status === 'move_in_confirmed' &&
          app.assignedRoomId &&
          (app.assignedRoomId !== roomId || app.assignedBedNumber !== bedNumber ||
           normalizeEmail(app.email) !== email)) {
        throw new HttpsError('failed-precondition', 'The assigned bedspace or applicant email no longer matches this move-in.');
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
      if (inventorySnap.exists && inventorySnap.data().applicationId === applicationId &&
          inventorySnap.data().status === 'reserved') {
        const inventory = inventorySnap.data();
        if (inventory.roomId !== roomId ||
            String(inventory.legacyBedNumber || '').toLowerCase() !== bedNumber.toLowerCase()) {
          throw new HttpsError('failed-precondition', 'The application reservation is inconsistent.');
        }
      } else {
        rejectUnavailableBedspace(inventorySnap, { roomId, bedNumber });
      }
      const taken = occupants.docs.some((doc) => {
        const t = doc.data();
      return (t.status === 'active' || t.status === 'pending' ||
        t.status === 'temporary_away') &&
          String(t.bedNumber || '').toLowerCase() === bedNumber.toLowerCase();
      });
      if (taken) throw new HttpsError('already-exists', 'That bed was assigned to another tenant.');

      const serverTimestamp = FieldValue.serverTimestamp();
      const conversionActivation = resolveConvertedTenantActivation({
        moveInDate,
        scheduledMoveInDate,
      });
      tx.create(db.doc(`users/${authUid}`), {
        username: email,
        fullName: app.fullName,
        role: 'tenant',
        contactNumber: app.contactNumber || '',
        mustChangePassword: false,
        tenantAccessDisabled: conversionActivation.tenantAccessDisabled,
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
        moveInDate: Timestamp.fromDate(conversionActivation.moveInDate),
        scheduledMoveInDate: Timestamp.fromDate(conversionActivation.scheduledMoveInDate),
        status: conversionActivation.status,
        ...(conversionActivation.status === 'active'
          ? {
              activatedAt: serverTimestamp,
              activatedBy: request.auth.uid,
              activationSource: 'guest_conversion',
            }
          : {}),
        province: app.province || '',
        city: app.city || '',
        barangay: app.barangay || '',
        street: app.street || '',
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
      if (inventorySnap.exists && inventorySnap.data().applicationId === applicationId) {
        tx.update(inventoryRef, {
          status: 'available',
          applicationId: FieldValue.delete(),
          claimExpiresAt: FieldValue.delete(),
          claimedAt: FieldValue.delete(),
          updatedAt: serverTimestamp,
          updatedBy: request.auth.uid,
        });
      }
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
      return {
        alreadyConverted: false,
        status: conversionActivation.status,
      };
    });
    committed = true;
    if (!conversion.alreadyConverted) await logActivity(db, request, {
      type: 'guest_converted', title: 'Guest application converted',
      description: `Applicant was provisioned as a ${conversion.status === 'pending' ? 'pending' : 'active'} tenant in Room ${room.roomNumber}, Bed ${bedNumber}.`,
      subjectType: 'tenant', subjectId: authUid,
    });
    return {
      tenantId: authUid,
      email,
      alreadyConverted: conversion.alreadyConverted,
      status: conversion.status || 'active',
    };
  } catch (error) {
    console.error('Guest Application conversion failed.', {
      code: error && error.code,
      name: error && error.name,
    });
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
