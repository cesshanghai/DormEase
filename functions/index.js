const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const crypto = require('crypto');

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