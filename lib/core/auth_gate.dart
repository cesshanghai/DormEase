import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'models.dart';
import 'portal_access.dart';
import 'screens/change_password_screen.dart';
import 'screens/login_screen.dart';
import 'screens/portal_selection_screen.dart';
import 'screens/splash_screen.dart';
import 'services/auth_service.dart';

/// Routes authenticated users after matching the trusted profile to the portal.
class AuthGate extends StatelessWidget {
  final Portal? portal;
  final ValueChanged<Portal>? onPortalSelected;
  final VoidCallback? onChooseAnotherPortal;
  final Widget Function(AppUser user) adminHome;
  final Widget Function(AppUser user) tenantHome;
  final Widget Function(AppUser user) staffHome;

  const AuthGate(
      {super.key,
      required this.portal,
      this.onPortalSelected,
      this.onChooseAnotherPortal,
      required this.adminHome,
      required this.tenantHome,
      required this.staffHome});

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
          if (portal == Portal.admin) return LoginScreen(portal: portal!);
          if (portal == null) {
            return PortalSelectionScreen(
              onSelected: onPortalSelected ?? (_) {},
            );
          }
          return LoginScreen(
            portal: portal!,
            onChooseAnotherPortal: onChooseAnotherPortal,
          );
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
            // When Auth switches UIDs, StreamBuilder may retain the previous
            // profile snapshot while the new user's Firestore stream starts.
            // Do not route using that stale profile during the transition.
            if (snap.connectionState == ConnectionState.waiting ||
                !snap.hasData) {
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

            if (!mobilePortalMatchesRole(portal?.name, profile.role)) {
              if (portal == Portal.tenant && profile.role == 'staff') {
                return _PortalMismatch(
                  message: 'This account belongs to the Staff Portal.',
                  portal: Portal.staff,
                  onChoose: () => onPortalSelected?.call(Portal.staff),
                );
              }
              if (portal == Portal.staff && profile.role == 'tenant') {
                return _PortalMismatch(
                  message: 'This account belongs to the Tenant Portal.',
                  portal: Portal.tenant,
                  onChoose: () => onPortalSelected?.call(Portal.tenant),
                );
              }
              return const _Problem(
                  'This account cannot access the DormEase mobile portals. Contact the administrator.');
            }

            if (portal == Portal.staff ||
                (portal == null && profile.role == 'staff')) {
              if (profile.staffId == null || profile.staffId!.isEmpty) {
                return const _Problem(
                    'Your Staff account is not linked. Please contact the administrator.');
              }
              return _StaffAccessGate(
                key: ValueKey('${profile.uid}:${profile.staffId}'),
                onAuthorized: () => profile.mustChangePassword
                    ? ChangePasswordScreen(user: profile)
                    : staffHome(profile),
              );
            }

            if (profile.role != 'tenant') {
              return const _Problem(
                  'This app is for residents. The admin uses the DormEase website.');
            }
            if (profile.tenantAccessDisabled) {
              return const _Problem(
                  'This tenant account is no longer active. Please contact the dorm admin.');
            }
            if (profile.mustChangePassword) {
              return ChangePasswordScreen(user: profile);
            }
            if (profile.onboardingStatus.isNotEmpty &&
                profile.onboardingStatus != 'complete') {
              return _TenantOnboardingCompletion(
                user: profile,
                tenantHome: tenantHome,
              );
            }
            return tenantHome(profile);
          },
        );
      },
    );
  }
}

class _PortalMismatch extends StatelessWidget {
  final String message;
  final Portal portal;
  final VoidCallback onChoose;
  const _PortalMismatch({
    required this.message,
    required this.portal,
    required this.onChoose,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.switch_account_outlined,
                    size: 42, color: Colors.black45),
                const SizedBox(height: 14),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: onChoose,
                  child: Text(
                      'Continue to ${portal == Portal.staff ? 'Staff' : 'Tenant'} Portal'),
                ),
                TextButton(
                  onPressed: AuthService.signOut,
                  child: const Text('Sign out'),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _StaffAccessGate extends StatefulWidget {
  final Widget Function() onAuthorized;
  const _StaffAccessGate({super.key, required this.onAuthorized});

  @override
  State<_StaffAccessGate> createState() => _StaffAccessGateState();
}

class _StaffAccessGateState extends State<_StaffAccessGate> {
  late Future<void> _check;

  @override
  void initState() {
    super.initState();
    _check = _verify();
  }

  Future<void> _verify() async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('verifyStaffPortalAccess')
        .call<Map<Object?, Object?>>();
    if (result.data['authorized'] != true) {
      throw StateError('Staff access could not be verified.');
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: _check,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _Splash();
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final denied = error is FirebaseFunctionsException &&
                (error.code == 'permission-denied' ||
                    error.code == 'failed-precondition');
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.person_off_outlined,
                        size: 42, color: Colors.black45),
                    const SizedBox(height: 14),
                    Text(
                      denied
                          ? 'This Staff account is inactive or no longer linked. Contact the dorm administrator.'
                          : 'We could not verify Staff access. Check your connection and retry.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 14),
                    if (!denied)
                      FilledButton(
                        onPressed: () => setState(() => _check = _verify()),
                        child: const Text('Retry'),
                      ),
                    TextButton(
                      onPressed: AuthService.signOut,
                      child: const Text('Sign out'),
                    ),
                  ]),
                ),
              ),
            );
          }
          return widget.onAuthorized();
        },
      );
}

class _TenantOnboardingCompletion extends StatefulWidget {
  final AppUser user;
  final Widget Function(AppUser user) tenantHome;

  const _TenantOnboardingCompletion({
    required this.user,
    required this.tenantHome,
  });

  @override
  State<_TenantOnboardingCompletion> createState() =>
      _TenantOnboardingCompletionState();
}

class _TenantOnboardingCompletionState
    extends State<_TenantOnboardingCompletion> {
  late Future<void> _completion;

  @override
  void initState() {
    super.initState();
    _completion = _complete();
  }

  Future<void> _complete() async {
    await FirebaseFunctions.instance
        .httpsCallable('completeTenantOnboarding')
        .call<void>();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: _completion,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const _Splash();
          }
          if (snapshot.hasError) {
            return Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Your password is set, but account setup could not be recorded. Retry to continue.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () =>
                            setState(() => _completion = _complete()),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return widget.tenantHome(widget.user);
        },
      );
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
