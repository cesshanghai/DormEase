'use strict';

/** Creates the tenant Auth identity without choosing or exposing a password. */
async function ensureTenantAuthAccount(auth, { email, displayName, uid }) {
  const normalizedEmail = String(email || '').trim().toLowerCase();
  if (!normalizedEmail) throw new Error('A tenant email is required.');

  if (uid) {
    try {
      const existing = await auth.getUser(uid);
      if ((existing.email || '').toLowerCase() !== normalizedEmail) {
        throw new Error('The reserved tenant account uses a different email.');
      }
      const normalizedName = String(displayName || '').trim();
      const user = normalizedName && existing.displayName !== normalizedName
        ? await auth.updateUser(existing.uid, { displayName: normalizedName })
        : existing;
      return { user, created: false };
    } catch (error) {
      if (error.code !== 'auth/user-not-found') throw error;
    }
  }

  const user = await auth.createUser({
    ...(uid ? { uid } : {}),
    email: normalizedEmail,
    displayName,
  });
  return { user, created: true };
}

function hasPassword(authUser) {
  // UserRecord.passwordHash is only exposed by listUsers(), not getUser().
  // The linked email/password provider is available on getUser() and avoids
  // scanning the entire Auth directory for every onboarding retry.
  return Array.isArray(authUser?.providerData) &&
    authUser.providerData.some((provider) => provider.providerId === 'password');
}

module.exports = { ensureTenantAuthAccount, hasPassword };
