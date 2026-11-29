'use strict';

// Local helper only. Never changes an account outside the Firebase Emulators.
process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099';
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080';

const { initializeApp, deleteApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');

async function main() {
  const [email, password] = process.argv.slice(2);
  if (!email || !password || password.length < 8) {
    throw new Error('Usage: node functions/create-emulator-admin.js <email> <password (8+ chars)>');
  }
  const app = initializeApp({ projectId: 'demo-dormease' }, 'local-admin-seed');
  try {
    const auth = getAuth(app);
    const db = getFirestore(app);
    let user;
    try {
      user = await auth.createUser({ email: email.trim().toLowerCase(), password });
    } catch (error) {
      if (error.code !== 'auth/email-already-exists') throw error;
      user = await auth.getUserByEmail(email.trim().toLowerCase());
      const profile = await db.doc(`users/${user.uid}`).get();
      if (!profile.exists || profile.data().role !== 'admin') {
        throw new Error('That emulator email already exists but is not an Admin profile.');
      }
      console.log(`Existing emulator Admin retained: ${user.email}`);
      return;
    }
    await db.doc(`users/${user.uid}`).create({
      username: user.email,
      fullName: 'Local Emulator Admin',
      role: 'admin',
      createdAt: new Date(),
    });
    console.log(`Created synthetic emulator Admin: ${user.email}`);
  } finally {
    await deleteApp(app);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
