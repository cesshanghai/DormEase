import 'package:flutter/material.dart';

import 'admin/admin_shell.dart';
import 'core/auth_gate.dart';
import 'core/firebase_emulators.dart';
import 'core/portal_access.dart';
import 'core/theme.dart';
import 'portal/room_portal.dart';

/// Admin website. Run: flutter run -d chrome -t lib/main_admin.dart
/// The same website also serves the public room pages opened from the room QR codes.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDormEaseFirebase();
  await configureFirebaseEmulators();
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  Widget _home() => AuthGate(
        portal: Portal.admin,
        adminHome: (user) => AdminShell(user: user),
        tenantHome: (user) => const SizedBox.shrink(),
        staffHome: (user) => const SizedBox.shrink(),
      );

  /// Room-portal addresses (/portal/...) open the public pages; everything else is the admin site.
  Route<dynamic> _route(RouteSettings settings) =>
      portalRoute(settings) ??
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/'),
        builder: (_) => _home(),
      );

  /// QR links look like `https://site/#/portal/room/<id>`.
  /// A plain link without the "#" (`https://site/portal/room/<id>`) works too.
  String _startRoute(String initialRoute) {
    final path = Uri.base.path;
    return path.startsWith('/portal/') ? path : initialRoute;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DormEase Admin',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      onGenerateInitialRoutes: (initialRoute) =>
          [_route(RouteSettings(name: _startRoute(initialRoute)))],
      onGenerateRoute: _route,
    );
  }
}
