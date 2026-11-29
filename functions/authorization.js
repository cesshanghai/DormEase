function isAdminProfile(profile) {
  return profile != null && profile.role === 'admin';
}

function isEnabledAuthAccount(user) {
  return user != null && user.disabled !== true;
}

module.exports = { isAdminProfile, isEnabledAuthAccount };
 