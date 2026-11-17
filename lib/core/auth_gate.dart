import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'models.dart';
import 'screens/change_password_screen.dart';
import 'screens/login_screen.dart';
import 'screens/splash_screen.dart';
import 'services/auth_service.dart';

enum Portal { admin, tenant }

/// Signs the user in and sends them to the right screen.
/// The admin website only accepts admins; the mobile app only accepts residents.
class AuthGate extends StatelessWidget {
  final Portal portal;
  final Widget Function(AppUser user) adminHome;
  final Widget Function(AppUser user) tenantHome;

  const AuthGate(
      {super.key,
      required this.portal,
      required this.adminHome,
      required this.tenantHome});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnap) {
        if (authSnap.connectionState == ConnectionState.waiting) {
          return const _Splash();
        }
        final user = authSnap.data;
        if (user == null) {
          return LoginScreen(portal: portal);
        }

        return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
          stream: FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .snapshots(),
          builder: (context, snap) {
            if (snap.hasError) {
              return const _Problem(
                  'Could not load your profile. Check your connection.');
            }
            if (!snap.hasData) {
              return const _Splash();
            }
            if (!snap.data!.exists) {
              return const _Problem(
                  'Your account has no profile yet. Please contact the dorm admin.');
            }
            final profile = AppUser.fromDoc(snap.data!);

            if (portal == Portal.admin) {
              if (profile.role != 'admin') {
                return const _Problem(
                    'This website is for the dorm admin only. Residents, please use the DormEase mobile app.');
              }
              return adminHome(profile);
            }

            if (profile.role != 'tenant') {
              return const _Problem(
                  'This app is for residents. The admin uses the DormEase website.');
            }
            if (profile.mustChangePassword) {
              return ChangePasswordScreen(user: profile);
            }
            return tenantHome(profile);
          },
        );
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => const DormSplash(animate: false);
}

class _Problem extends StatelessWidget {
  final String message;
  const _Problem(this.message);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.info_outline, size: 40, color: Colors.black38),
                const SizedBox(height: 12),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                OutlinedButton(
                    onPressed: AuthService.signOut,
                    child: const Text('Sign out')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
