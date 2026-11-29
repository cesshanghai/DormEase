import 'package:firebase_core/firebase_core.dart';

const liveFirebaseProjectId = 'dormease-1e968';
const defaultFirebaseEmulatorProjectId = 'demo-dormease';

const useFirebaseEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');

/// Routes callable Functions to the local emulator while Auth and Firestore
/// remain on Live. Local Functions use Admin SDK privileges and can mutate
/// Live data, so this mode is deliberately explicit and debug-only.
const useFirebaseFunctionsEmulator =
    bool.fromEnvironment('USE_FIREBASE_FUNCTIONS_EMULATOR');

({bool auth, bool firestore, bool functions}) firebaseServiceEmulatorRouting({
  required bool useAllEmulators,
  required bool useFunctionsEmulator,
}) => (
      auth: useAllEmulators,
      firestore: useAllEmulators,
      functions: useAllEmulators || useFunctionsEmulator,
    );

/// Live Firebase is opt-in so a missing emulator define cannot silently route
/// a local run to the real project. The value must name the exact Live project.
const confirmedLiveFirebaseProjectId = String.fromEnvironment(
  'CONFIRM_LIVE_FIREBASE_PROJECT_ID',
);
const firebaseEmulatorProjectId = String.fromEnvironment(
  'FIREBASE_EMULATOR_PROJECT_ID',
  defaultValue: defaultFirebaseEmulatorProjectId,
);

/// Selects the Firebase project for this run and rejects unsafe project modes.
String firebaseProjectIdForMode({
  required String configuredProjectId,
  required bool useEmulators,
  String emulatorProjectId = defaultFirebaseEmulatorProjectId,
  String liveProjectConfirmation = '',
}) {
  if (useEmulators) {
    if (!emulatorProjectId.startsWith('demo-') ||
        emulatorProjectId.length == 'demo-'.length) {
      throw StateError(
        'Firebase Emulator mode requires a project ID beginning with demo-.',
      );
    }
    return emulatorProjectId;
  }

  if (configuredProjectId != liveFirebaseProjectId) {
    throw StateError(
      'Normal Firebase mode must use $liveFirebaseProjectId; refusing '
      'project $configuredProjectId.',
    );
  }
  if (liveProjectConfirmation != liveFirebaseProjectId) {
    throw StateError(
      'Live Firebase mode requires CONFIRM_LIVE_FIREBASE_PROJECT_ID='
      '$liveFirebaseProjectId. Set USE_FIREBASE_EMULATORS=true for local QA.',
    );
  }
  return liveFirebaseProjectId;
}

/// Keeps the generated platform credentials while changing only the local
/// emulator project ID. Normal mode returns the original options unchanged.
FirebaseOptions firebaseOptionsForMode(
  FirebaseOptions configuredOptions, {
  required bool useEmulators,
  String emulatorProjectId = defaultFirebaseEmulatorProjectId,
  String liveProjectConfirmation = '',
}) {
  final projectId = firebaseProjectIdForMode(
    configuredProjectId: configuredOptions.projectId,
    useEmulators: useEmulators,
    emulatorProjectId: emulatorProjectId,
    liveProjectConfirmation: liveProjectConfirmation,
  );
  if (projectId == configuredOptions.projectId) return configuredOptions;

  return FirebaseOptions(
    apiKey: configuredOptions.apiKey,
    appId: configuredOptions.appId,
    messagingSenderId: configuredOptions.messagingSenderId,
    projectId: projectId,
    authDomain: configuredOptions.authDomain,
    storageBucket: configuredOptions.storageBucket,
    measurementId: configuredOptions.measurementId,
  );
}

const webFirebaseEmulatorHost = '127.0.0.1';
const androidFirebaseEmulatorHost = '10.0.2.2';
const firebaseAuthEmulatorPort = int.fromEnvironment(
  'FIREBASE_AUTH_EMULATOR_PORT',
  defaultValue: 9099,
);
const firestoreEmulatorPort = int.fromEnvironment(
  'FIREBASE_FIRESTORE_EMULATOR_PORT',
  defaultValue: 8080,
);
const firebaseFunctionsEmulatorPort = int.fromEnvironment(
  'FIREBASE_FUNCTIONS_EMULATOR_PORT',
  defaultValue: 5001,
);

void validateFirebaseEmulatorMode({
  required bool releaseMode,
  required bool useEmulators,
  bool useFunctionsEmulator = false,
}) {
  if (releaseMode && (useEmulators || useFunctionsEmulator)) {
    throw StateError('Firebase Emulator mode is disabled in Release builds.');
  }
}

class FirebaseEmulatorEndpoints {
  const FirebaseEmulatorEndpoints({
    required this.host,
    required this.authPort,
    required this.firestorePort,
    required this.functionsPort,
  });

  final String host;
  final int authPort;
  final int firestorePort;
  final int functionsPort;
}

FirebaseEmulatorEndpoints firebaseEmulatorEndpoints({
  required bool isWeb,
  String? hostOverride,
  int authPort = firebaseAuthEmulatorPort,
  int firestorePort = firestoreEmulatorPort,
  int functionsPort = firebaseFunctionsEmulatorPort,
  bool allowPrivateLanHost = false,
}) {
  final host = hostOverride == null || hostOverride.isEmpty
      ? (isWeb ? webFirebaseEmulatorHost : androidFirebaseEmulatorHost)
      : hostOverride;
  const localHosts = {'127.0.0.1', 'localhost', '::1', '10.0.2.2'};
  if (!localHosts.contains(host) &&
      !(allowPrivateLanHost && _isPrivateLanIpv4(host))) {
    throw StateError(
      'Firebase Emulator mode only permits local or private LAN hosts; '
      'refusing $host.',
    );
  }
  for (final port in [authPort, firestorePort, functionsPort]) {
    if (port < 1 || port > 65535) {
      throw StateError('Firebase Emulator ports must be between 1 and 65535.');
    }
  }
  return FirebaseEmulatorEndpoints(
    host: host,
    authPort: authPort,
    firestorePort: firestorePort,
    functionsPort: functionsPort,
  );
}

bool _isPrivateLanIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final octets = parts.map(int.tryParse).toList();
  if (octets.any((value) => value == null || value < 0 || value > 255)) {
    return false;
  }
  final first = octets[0]!;
  final second = octets[1]!;
  return first == 10 ||
      (first == 172 && second >= 16 && second <= 31) ||
      (first == 192 && second == 168);
}
