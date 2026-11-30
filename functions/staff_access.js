'use strict';

/** Returns a denial reason unless the Auth identity is linked to active Staff. */
function staffAccessDenial({ uid, profile, staff, authUser }) {
  if (!uid || !profile || profile.role !== 'staff' ||
      typeof profile.staffId !== 'string' || !profile.staffId.trim()) {
    return 'This account is not linked to a Staff profile.';
  }
  if (!staff || staff.authUid !== uid || staff.status !== 'active' ||
      staff.deletionState === 'pending') {
    return 'This Staff account is inactive or no longer linked.';
  }
  if (!authUser || authUser.uid !== uid || authUser.disabled === true) {
    return 'This Staff sign-in account is unavailable.';
  }
  return null;
}

/** Maps Firebase Auth lookup failures into safe, actionable HttpsError descriptors. */
function classifyStaffAuthLookupError(error) {
  const code = typeof error?.code === 'string' ? error.code : '';
  const message = typeof error?.message === 'string' ? error.message : '';
  if (code === 'auth/user-not-found') {
    return {
      code: 'not-found',
      message: 'No existing Firebase Authentication account was found for that email. Sign in or create the account in Firebase Authentication first.',
    };
  }
  if (code === 'auth/invalid-email') {
    return {
      code: 'invalid-argument',
      message: 'Enter a valid Staff account email.',
    };
  }
  if (code === 'app/invalid-credential' ||
      code === 'app/no-app' ||
      code === 'auth/insufficient-permission' ||
      code === 'auth/project-not-found' ||
      /credential|default credentials|metadata/i.test(message)) {
    return {
      code: 'failed-precondition',
      message: 'Firebase Authentication lookup is not authorized in this backend environment. Verify backend service credentials and try again.',
    };
  }
  if (code === 'auth/network-request-failed' ||
      code === 'unavailable' ||
      /ETIMEDOUT|ECONNREFUSED|ENOTFOUND|network/i.test(code + ' ' + message)) {
    return {
      code: 'unavailable',
      message: 'Could not reach Firebase Authentication to verify this email. Please try again.',
    };
  }
  return {
    code: 'unavailable',
    message: 'Could not verify the Staff sign-in account right now. Please try again.',
  };
}

/** Validates compatibility and computes idempotent Staff/User updates for linking an existing Auth UID. */
function validateStaffAccountLink({
  staffId,
  staff,
  uid,
  email,
  userProfile,
  tenantExists = false,
  otherStaffIdsWithUid = [],
}) {
  if (!staff) {
    return { error: { code: 'not-found', message: 'Staff record not found.' } };
  }
  if (staff.status !== 'active') {
    return { error: { code: 'failed-precondition', message: 'Activate this Staff profile before linking a sign-in account.' } };
  }
  if (staff.deletionState === 'pending') {
    return { error: { code: 'failed-precondition', message: 'This Staff account is being deleted. Retry deletion instead of editing or linking it.' } };
  }
  if (userProfile && userProfile.role !== 'staff') {
    return {
      error: {
        code: 'already-exists',
        message: 'This email is already associated with another DormEase role. Tenant and Staff accounts must use separate email addresses.',
        details: 'email-role-conflict',
      },
    };
  }
  if (tenantExists) {
    return {
      error: {
        code: 'already-exists',
        message: 'This email is already associated with another DormEase role. Tenant and Staff accounts must use separate email addresses.',
        details: 'email-role-conflict',
      },
    };
  }
  if (userProfile?.staffId && userProfile.staffId !== staffId) {
    return { error: { code: 'already-exists', message: 'This account is already linked to another Staff record.' } };
  }
  if (staff.authUid && staff.authUid !== uid) {
    return { error: { code: 'already-exists', message: 'This Staff record is already linked to another account.' } };
  }
  if (Array.isArray(otherStaffIdsWithUid) && otherStaffIdsWithUid.some((id) => id !== staffId)) {
    return { error: { code: 'already-exists', message: 'This account is already linked to another Staff record.' } };
  }

  const alreadyLinked = staff.authUid === uid &&
    staff.accountEmail === email &&
    userProfile?.role === 'staff' &&
    userProfile?.staffId === staffId &&
    userProfile?.username === email;

  return {
    alreadyLinked,
    userDocUpdate: {
      username: email,
      fullName: typeof staff.fullName === 'string' ? staff.fullName : '',
      role: 'staff',
      staffId,
      mustChangePassword: userProfile?.mustChangePassword === true,
      onboardingStatus: 'complete',
    },
    staffDocUpdate: {
      authUid: uid,
      accountEmail: email,
    },
  };
}

module.exports = {
  staffAccessDenial,
  classifyStaffAuthLookupError,
  validateStaffAccountLink,
};
