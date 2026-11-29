import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, kProfileMode, kReleaseMode;

import 'firebase_environment.dart';
import '../firebase_options.dart';

/// Firebase mode is selected explicitly per run; Live requires confirming its
/// project ID, while QA uses emulator defines. Android Emulator reaches the
/// host at 10.0.2.2.
void _validateFirebaseProjectId(String configuredProjectId) {
  final expectedProjectId = firebaseProjectIdForMode(
    configuredProjectId: configuredProjectId,
    useEmulators: useFirebaseEmulators,
    emulatorProjectId: firebaseEmulatorProjectId,
    liveProjectConfirmation: confirmedLiveFirebaseProjectId,
  );
  if (configuredProjectId != expectedProjectId) {
    throw StateError(
      'DormEase Firebase initialized with $configuredProjectId, but this run '
      'requires $expectedProjectId. Refusing to start with a mismatched project.',
    );
  }
}

FirebaseEmulatorEndpoints _emulatorEndpoints() {
  const hostOverride = String.fromEnvironment('FIREBASE_EMULATOR_HOST');
  return firebaseEmulatorEndpoints(
    isWeb: kIsWeb,
    hostOverride: hostOverride.isEmpty ? null : hostOverride,
  );
}

FirebaseEmulatorEndpoints _functionsEmulatorEndpoints() {
  const functionsHostOverride =
      String.fromEnvironment('FIREBASE_FUNCTIONS_EMULATOR_HOST');
  const legacyHostOverride = String.fromEnvironment('FIREBASE_EMULATOR_HOST');
  final hostOverride = functionsHostOverride.isNotEmpty
      ? functionsHostOverride
      : (legacyHostOverride.isNotEmpty ? legacyHostOverride : null);
  return firebaseEmulatorEndpoints(
    isWeb: kIsWeb,
    hostOverride: hostOverride,
    allowPrivateLanHost: true,
  );
}

/// Describes the selected Functions route for debug diagnostics without
/// exposing credentials or callable payloads.
String firebaseFunctionsEndpointForDiagnostics() {
  final routing = firebaseServiceEmulatorRouting(
    useAllEmulators: useFirebaseEmulators,
    useFunctionsEmulator: useFirebaseFunctionsEmulator,
  );
  if (!routing.functions) return 'cloud (us-central1)';
  final endpoint = _functionsEmulatorEndpoints();
  return 'emulator ${endpoint.host}:${endpoint.functionsPort} (us-central1)';
}

/// Initializes DormEase with the selected project before any Firebase service
/// is used. The Android debug manifest disables native auto-init so Dart can
/// create the default app with the selected emulator project.
Future<FirebaseApp> initializeDormEaseFirebase() async {
  validateFirebaseEmulatorMode(
    releaseMode: kReleaseMode || kProfileMode,
    useEmulators: useFirebaseEmulators,
    useFunctionsEmulator: useFirebaseFunctionsEmulator,
  );
  final options = firebaseOptionsForMode(
    DefaultFirebaseOptions.currentPlatform,
    useEmulators: useFirebaseEmulators,
    emulatorProjectId: firebaseEmulatorProjectId,
    liveProjectConfirmation: confirmedLiveFirebaseProjectId,
  );
  final app = await Firebase.initializeApp(options: options);
  _validateFirebaseProjectId(app.options.projectId);
  return app;
}

/// Routes secondary Auth instances to the same local project as the default.
Future<void> configureFirebaseAuthEmulatorForApp(FirebaseApp app) async {
  _validateFirebaseProjectId(app.options.projectId);
  if (!useFirebaseEmulators) return;

  final endpoints = _emulatorEndpoints();
  await FirebaseAuth.instanceFor(app: app).useAuthEmulator(
    endpoints.host,
    endpoints.authPort,
  );
}

Future<void> configureFirebaseEmulators() async {
  final app = Firebase.app();
  _validateFirebaseProjectId(app.options.projectId);
  validateFirebaseEmulatorMode(
    releaseMode: kReleaseMode || kProfileMode,
    useEmulators: useFirebaseEmulators,
    useFunctionsEmulator: useFirebaseFunctionsEmulator,
  );
  final routing = firebaseServiceEmulatorRouting(
    useAllEmulators: useFirebaseEmulators,
    useFunctionsEmulator: useFirebaseFunctionsEmulator,
  );

  if (routing.auth || routing.firestore) {
    final endpoints = _emulatorEndpoints();
    await configureFirebaseAuthEmulatorForApp(app);
    FirebaseFirestore.instance.useFirestoreEmulator(
      endpoints.host,
      endpoints.firestorePort,
    );
  }
  if (routing.functions) {
    final endpoints = _functionsEmulatorEndpoints();
    FirebaseFunctions.instance.useFunctionsEmulator(
      endpoints.host,
      endpoints.functionsPort,
    );
  }
}
