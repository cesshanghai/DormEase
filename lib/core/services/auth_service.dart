import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../firebase_emulators.dart';

class AuthService {
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  /// Firebase Auth needs an email. A plain username becomes username@dormease.app;
  /// anything that already contains "@" is used as the email.
  static String emailFor(String loginId) {
    final u = loginId.trim().toLowerCase();
    return u.contains('@') ? u : '$u@dormease.app';
  }

  static Future<void> signIn(String loginId, String password) async {
    await _auth.signInWithEmailAndPassword(
        email: emailFor(loginId), password: password);
  }

  static Future<void> signOut() => _auth.signOut();

  /// First-login password change (temporary password -> permanent).
  static Future<void> changePassword(String newPassword) async {
    final user = _auth.currentUser!;
    await user.updatePassword(newPassword);
    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .update({'mustChangePassword': false});
  }

  /// Settings / Profile: confirm the current password via Firebase Auth
  /// reauthentication, then update the password without signing out.
  static Future<void> changePasswordWithCurrent(
      String current, String next) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      throw FirebaseAuthException(
        code: 'requires-recent-login',
        message: 'Please sign in again before changing your password.',
      );
    }
    final cred = EmailAuthProvider.credential(email: email, password: current);
    await user.reauthenticateWithCredential(cred);
    await user.updatePassword(next);
  }

  /// Only works for residents who have a real email address.
  static Future<void> sendResetEmail(String loginId) =>
      _auth.sendPasswordResetEmail(email: emailFor(loginId));

  /// Creates a login for a new resident WITHOUT signing the admin out:
  /// the account is created on a temporary second Firebase app instance.
  static Future<String> createLogin(String loginId, String password) async {
    final secondary = await Firebase.initializeApp(
      name: 'secondary-${DateTime.now().millisecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    try {
      await configureFirebaseAuthEmulatorForApp(secondary);
      final auth = FirebaseAuth.instanceFor(app: secondary);
      final cred = await auth.createUserWithEmailAndPassword(
          email: emailFor(loginId), password: password);
      final uid = cred.user!.uid;
      await auth.signOut();
      return uid;
    } finally {
      await secondary.delete();
    }
  }

  /// Removes a just-created account when its tenant/profile transaction fails.
  /// Uses a secondary app so the signed-in administrator remains authenticated.
  static Future<void> deleteLogin(String loginId, String password) async {
    final secondary = await Firebase.initializeApp(
      name: 'secondary-cleanup-${DateTime.now().millisecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    final auth = FirebaseAuth.instanceFor(app: secondary);
    try {
      await configureFirebaseAuthEmulatorForApp(secondary);
      final credential = await auth.signInWithEmailAndPassword(
        email: emailFor(loginId),
        password: password,
      );
      await credential.user?.delete();
    } finally {
      await auth.signOut();
      await secondary.delete();
    }
  }
}
