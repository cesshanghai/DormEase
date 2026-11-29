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

module.exports = { staffAccessDenial };
