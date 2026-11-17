import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'main_admin.dart' show AdminApp;
import 'main_tenant.dart' show TenantApp;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  final isAdminPlatform =
      kIsWeb || defaultTargetPlatform == TargetPlatform.windows;

  runApp(isAdminPlatform ? const AdminApp() : const TenantApp());
}
