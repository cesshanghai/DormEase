import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'core/auth_gate.dart';
import 'core/firebase_emulators.dart';
import 'core/portal_access.dart';
import 'core/screens/splash_screen.dart';
import 'core/screens/login_screen.dart';
import 'core/screens/portal_selection_screen.dart';
import 'core/theme.dart';
import 'tenant/tenant_home.dart';
import 'staff/staff_home.dart';

/// Resident mobile app. Run: flutter run -t lib/main_tenant.dart
/// (add "-d chrome" to preview it in a phone-sized frame in the browser).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDormEaseFirebase();
  await configureFirebaseEmulators();
  runApp(const TenantApp());
}

class TenantApp extends StatelessWidget {
  const TenantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DormEase',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // In a browser, show the app in a phone-sized column.
      builder: (context, child) => kIsWeb
          ? ColoredBox(
              color: const Color(0xFFEDEDED),
              child: Center(
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: child)),
            )
          : child!,
      // Splash first (about 2 seconds), then the login or the home screen.
      home: const SplashGate(child: _MobilePortalEntry()),
    );
  }
}

class _MobilePortalEntry extends StatefulWidget {
  const _MobilePortalEntry();

  @override
  State<_MobilePortalEntry> createState() => _MobilePortalEntryState();
}

class _MobilePortalEntryState extends State<_MobilePortalEntry> {
  Portal? _selectedPortal;
  late final StreamSubscription<User?> _authChanges;

  @override
  void initState() {
    super.initState();
    _authChanges = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (user == null && mounted && _selectedPortal != null) {
        setState(() => _selectedPortal = null);
      }
    });
  }

  @override
  void dispose() {
    _authChanges.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, auth) {
          if (auth.connectionState == ConnectionState.waiting) {
            return const DormSplash(animate: false);
          }
          final user = auth.data;
          if (user == null) {
            final selected = _selectedPortal;
            if (selected == null) {
              return PortalSelectionScreen(
                onSelected: (portal) => setState(() => _selectedPortal = portal),
              );
            }
            return LoginScreen(
              portal: selected,
              onChooseAnotherPortal: () =>
                  setState(() => _selectedPortal = null),
            );
          }
          return AuthGate(
            portal: _selectedPortal,
            onPortalSelected: (portal) => setState(() => _selectedPortal = portal),
            onChooseAnotherPortal: () => setState(() => _selectedPortal = null),
            adminHome: (_) => const SizedBox.shrink(),
            tenantHome: (profile) => TenantHome(user: profile),
            staffHome: (profile) => StaffHome(user: profile),
          );
        },
      );
}
