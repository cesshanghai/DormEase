import 'package:dormease/core/firebase_environment.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const liveOptions = FirebaseOptions(
    apiKey: 'local-test-key',
    appId: '1:123:web:test',
    messagingSenderId: '123',
    projectId: liveFirebaseProjectId,
    authDomain: 'example.test',
    storageBucket: 'example.test',
    measurementId: 'G-TEST',
  );

  group('Firebase project selection', () {
    test('hybrid mode emulates Functions only', () {
      expect(
        firebaseServiceEmulatorRouting(
          useAllEmulators: false,
          useFunctionsEmulator: true,
        ),
        (auth: false, firestore: false, functions: true),
      );
    });

    test('full emulator mode still routes all Firebase services locally', () {
      expect(
        firebaseServiceEmulatorRouting(
          useAllEmulators: true,
          useFunctionsEmulator: false,
        ),
        (auth: true, firestore: true, functions: true),
      );
    });

    test('emulator mode defaults to demo-dormease and preserves app options',
        () {
      final options = firebaseOptionsForMode(
        liveOptions,
        useEmulators: true,
      );

      expect(options.projectId, 'demo-dormease');
      expect(options.apiKey, liveOptions.apiKey);
      expect(options.appId, liveOptions.appId);
      expect(options.messagingSenderId, liveOptions.messagingSenderId);
      expect(options.authDomain, liveOptions.authDomain);
    });

    test('emulator project ID can be configured to another demo project', () {
      final options = firebaseOptionsForMode(
        liveOptions,
        useEmulators: true,
        emulatorProjectId: 'demo-dormease-local',
      );

      expect(options.projectId, 'demo-dormease-local');
    });

    test('normal mode preserves the configured live options unchanged', () {
      final options = firebaseOptionsForMode(
        liveOptions,
        useEmulators: false,
        liveProjectConfirmation: liveFirebaseProjectId,
      );

      expect(options, same(liveOptions));
      expect(options.projectId, 'dormease-1e968');
    });

    test('normal mode refuses Live without explicit project confirmation', () {
      expect(
        () => firebaseOptionsForMode(liveOptions, useEmulators: false),
        throwsStateError,
      );
    });

    test('normal mode refuses a confirmation for a different project', () {
      expect(
        () => firebaseOptionsForMode(
          liveOptions,
          useEmulators: false,
          liveProjectConfirmation: 'demo-dormease-qa',
        ),
        throwsStateError,
      );
    });

    test('emulator mode rejects non-demo project IDs', () {
      expect(
        () => firebaseOptionsForMode(
          liveOptions,
          useEmulators: true,
          emulatorProjectId: liveFirebaseProjectId,
        ),
        throwsStateError,
      );
    });

    test('normal mode rejects accidental demo project initialization', () {
      const demoOptions = FirebaseOptions(
        apiKey: 'local-test-key',
        appId: '1:123:web:test',
        messagingSenderId: '123',
        projectId: 'demo-dormease',
      );

      expect(
        () => firebaseOptionsForMode(demoOptions, useEmulators: false),
        throwsStateError,
      );
    });
  });

  test('Web emulator endpoints use localhost and the required ports', () {
    final endpoints = firebaseEmulatorEndpoints(isWeb: true);

    expect(endpoints.host, '127.0.0.1');
    expect(endpoints.authPort, 9099);
    expect(endpoints.firestorePort, 8080);
    expect(endpoints.functionsPort, 5001);
  });

  test('explicit emulator host override applies to all Firebase services', () {
    final endpoints = firebaseEmulatorEndpoints(
      isWeb: true,
      hostOverride: 'localhost',
    );

    expect(endpoints.host, 'localhost');
    expect(endpoints.authPort, 9099);
    expect(endpoints.firestorePort, 8080);
    expect(endpoints.functionsPort, 5001);
  });

  test('alternate local emulator ports can be selected for isolated QA', () {
    final endpoints = firebaseEmulatorEndpoints(
      isWeb: true,
      authPort: 9199,
      firestorePort: 8180,
      functionsPort: 5101,
    );

    expect(endpoints.host, '127.0.0.1');
    expect(endpoints.authPort, 9199);
    expect(endpoints.firestorePort, 8180);
    expect(endpoints.functionsPort, 5101);
  });

  test('emulator endpoint rejects invalid ports', () {
    expect(
      () => firebaseEmulatorEndpoints(isWeb: true, authPort: 0),
      throwsStateError,
    );
    expect(
      () => firebaseEmulatorEndpoints(isWeb: true, functionsPort: 65536),
      throwsStateError,
    );
  });

  test('emulator host override rejects non-local destinations', () {
    expect(
      () => firebaseEmulatorEndpoints(
        isWeb: true,
        hostOverride: 'firebase.example.com',
      ),
      throwsStateError,
    );
  });

  test('Functions emulator accepts private LAN IPv4 but rejects public host',
      () {
    final endpoints = firebaseEmulatorEndpoints(
      isWeb: false,
      hostOverride: '192.168.1.42',
      allowPrivateLanHost: true,
    );
    expect(endpoints.host, '192.168.1.42');

    expect(
      () => firebaseEmulatorEndpoints(
        isWeb: false,
        hostOverride: '8.8.8.8',
        allowPrivateLanHost: true,
      ),
      throwsStateError,
    );
  });

  test('Release builds cannot enable emulator mode', () {
    expect(
      () => validateFirebaseEmulatorMode(
        releaseMode: true,
        useEmulators: true,
      ),
      throwsStateError,
    );
    expect(
      () => validateFirebaseEmulatorMode(
        releaseMode: true,
        useEmulators: false,
        useFunctionsEmulator: true,
      ),
      throwsStateError,
    );
    expect(
      () => validateFirebaseEmulatorMode(
        releaseMode: true,
        useEmulators: false,
        useFunctionsEmulator: false,
      ),
      returnsNormally,
    );
  });

  test('emulator Firebase project ID is the Functions callable route project',
      () {
    final options = firebaseOptionsForMode(
      liveOptions,
      useEmulators: true,
      liveProjectConfirmation: 'unused-in-emulator-mode',
    );
    final callableRoute =
        '/${options.projectId}/us-central1/submitGuestApplication';

    final expectedProjectId = firebaseProjectIdForMode(
      configuredProjectId: liveOptions.projectId,
      useEmulators: true,
      liveProjectConfirmation: 'unused-in-emulator-mode',
    );
    expect(options.projectId, expectedProjectId);
    expect(callableRoute, '/demo-dormease/us-central1/submitGuestApplication');
  });
}
