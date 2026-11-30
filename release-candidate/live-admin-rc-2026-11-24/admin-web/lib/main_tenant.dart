import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'core/auth_gate.dart';
import 'core/firebase_emulators.dart';
import 'core/screens/splash_screen.dart';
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
      home: SplashGate(
        child: AuthGate(
          portal: Portal.tenant,
          adminHome: (user) => const SizedBox.shrink(),
          tenantHome: (user) => TenantHome(user: user),
          staffHome: (user) => StaffHome(user: user),
        ),
      ),
    );
  }
}
