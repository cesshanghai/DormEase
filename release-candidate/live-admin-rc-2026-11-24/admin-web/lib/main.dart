import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import 'core/firebase_emulators.dart';
import 'main_admin.dart' show AdminApp;
import 'main_tenant.dart' show TenantApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDormEaseFirebase();
  await configureFirebaseEmulators();

  final isAdminPlatform =
      kIsWeb || defaultTargetPlatform == TargetPlatform.windows;

  runApp(isAdminPlatform ? const AdminApp() : const TenantApp());
}
