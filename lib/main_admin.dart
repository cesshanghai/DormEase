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
  try {
    await initializeDormEaseFirebase();
    await configureFirebaseEmulators();
    runApp(const AdminApp());
  } catch (error) {
    runApp(_StartupErrorApp(error: error));
  }
}

class _StartupErrorApp extends StatelessWidget {
  final Object error;
  const _StartupErrorApp({required this.error});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DormEase',
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline,
                        size: 42, color: Colors.red),
                    const SizedBox(height: 12),
                    const Text(
                      'DormEase could not start',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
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
    if (!path.startsWith('/portal/')) return initialRoute;
    return Uri.base.hasQuery ? '$path?${Uri.base.query}' : path;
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
