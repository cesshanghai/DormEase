// DormEase: reset a resident's password from YOUR OWN computer (free, no Blaze plan needed).
//
// Usage (PowerShell, inside the "functions" folder):
//   $env:GOOGLE_APPLICATION_CREDENTIALS = "C:\dormease-secrets\serviceAccountKey.json"
//   $env:DORMEASE_LIVE_PROJECT_CONFIRMATION = "dormease-1e968"
//   node reset-password.js <username-or-email>

const admin = require('firebase-admin');
const crypto = require('crypto');

const PROJECT_ID = 'dormease-1e968';
const PROJECT_CONFIRMATION_ENV = 'DORMEASE_LIVE_PROJECT_CONFIRMATION';

async function main() {
  if (process.env[PROJECT_CONFIRMATION_ENV] !== PROJECT_ID) {
    console.error(
      `Refusing to modify a live account. Set ${PROJECT_CONFIRMATION_ENV}=${PROJECT_ID} ` +
      'only after verifying that this is the intended live project and account.',
    );
    process.exit(1);
  }

  const input = (process.argv[2] || '').trim().toLowerCase();
  if (!input) {
    console.error('Usage: node reset-password.js <username-or-email>');
    process.exit(1);
  }
  if (!process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    console.error('Set GOOGLE_APPLICATION_CREDENTIALS to your service account key file first.');
    process.exit(1);
  }

  admin.initializeApp({ credential: admin.credential.applicationDefault(), projectId: PROJECT_ID });

  // Usernames without "@" are stored as username@dormease.app.
  const email = input.includes('@') ? input : `${input}@dormease.app`;

  let user;
  try {
    user = await admin.auth().getUserByEmail(email);
  } catch (e) {
    console.error(`No sign-in found for "${email}".`);
    process.exit(1);
  }

  // Safety: only reset TENANT accounts, never the admin.
  const profile = await admin.firestore().doc(`users/${user.uid}`).get();
  if (!profile.exists || profile.data().role !== 'tenant') {
    console.error('That account is not a tenant. Nothing was changed.');
    process.exit(1);
  }

  const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
  let password = 'Dorm-';
  for (const byte of crypto.randomBytes(6)) password += chars[byte % chars.length];

  await admin.auth().updateUser(user.uid, { password });
  await profile.ref.update({ mustChangePassword: true });

  console.log('');
  console.log(`Password reset for ${profile.data().fullName || email}`);
  console.log(`  Username:           ${profile.data().username || email}`);
  console.log(`  Temporary password: ${password}`);
  console.log('Give this to the resident. They will be asked to change it when they sign in.');
}

main().catch((e) => {
  console.error('Failed:', e.message);
  process.exit(1);
});
