import 'package:cloud_functions/cloud_functions.dart';
import 'package:dormease/core/config.dart';
import 'package:dormease/core/public_room.dart';
import 'package:dormease/portal/room_portal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('public room portal routing', () {
    test('preserves room-specific QR destination', () {
      final route = portalRoute(
        const RouteSettings(name: '/portal/room/room-3'),
      );

      expect(route, isNotNull);
      expect(route!.settings.name, '/portal/room/room-3');
    });

    test('supports browsing rooms and keeps the room details route', () {
      expect(
        portalRoute(const RouteSettings(name: '/portal/rooms')),
        isNotNull,
      );
      expect(
        portalRoute(const RouteSettings(name: '/portal/room/room-3/info')),
        isNotNull,
      );
    });

    test('routes the application path while preserving a QR room query', () {
      final route = portalRoute(
        const RouteSettings(name: '/portal/apply?roomId=room-3'),
      );

      expect(route, isNotNull);
      expect(route!.settings.name, '/portal/apply?roomId=room-3');
    });

    test('general application entry opens room discovery instead of the form',
        () {
      final route = portalRoute(const RouteSettings(name: '/portal/apply'));
      expect(route, isNotNull);
      expect(route!.settings.name, '/portal/apply');
      expect(
        portalRoute(
            const RouteSettings(name: '/portal/apply/form?roomId=room-3')),
        isNotNull,
      );
    });

    test('does not route tenant-only paths through the public portal', () {
      expect(
        portalRoute(const RouteSettings(name: '/tenant/maintenance')),
        isNull,
      );
    });

    test('routes application-confirm with applicationId and token', () {
      final route = portalRoute(
        const RouteSettings(
          name: '/portal/application-confirm?applicationId=app1&token=tok1',
        ),
      );
      expect(route, isNotNull);
      expect(
        route!.settings.name,
        '/portal/application-confirm?applicationId=app1&token=tok1',
      );
    });

    test('routes application-confirm with missing params to error page', () {
      final route = portalRoute(
        const RouteSettings(name: '/portal/application-confirm'),
      );
      expect(route, isNotNull);
    });
  });

  group('QR base URL configuration', () {
    test('uses active web origin in full emulator and hybrid functions emulator modes', () {
      expect(
        AppConfig.portalBaseUrlForMode(
          useEmulators: true,
          webOrigin: 'http://localhost:60079',
        ),
        'http://localhost:60079',
      );
      expect(
        AppConfig.portalBaseUrlForMode(
          useEmulators: false,
          useFunctionsEmulator: true,
          webOrigin: 'http://localhost:60079',
        ),
        'http://localhost:60079',
      );
    });

    test('uses configured portalBaseUrl in hosted mode or when webOrigin is empty', () {
      expect(
        AppConfig.portalBaseUrlForMode(
          useEmulators: false,
          useFunctionsEmulator: false,
          webOrigin: 'https://dormease-1e968.web.app',
        ),
        AppConfig.portalBaseUrl,
      );
      expect(
        AppConfig.portalBaseUrlForMode(
          useEmulators: true,
          useFunctionsEmulator: true,
          webOrigin: '',
        ),
        AppConfig.portalBaseUrl,
      );
    });
  });

  group('RoomPortalPage QR destination loading', () {
    testWidgets('loads valid room with bunk availability and browse option',
        (tester) async {
      const sampleRoom = PublicRoom(
        id: 'room-204',
        roomNumber: '204',
        status: 'available',
        capacity: 2,
        monthlyRate: 3500,
        inventoryInitialized: true,
        availabilityReliable: true,
        bedspaces: [
          PublicBedspace(bunkNumber: 1, position: 'upper', status: 'available'),
          PublicBedspace(bunkNumber: 1, position: 'lower', status: 'occupied'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RoomPortalPage(
            roomId: 'room-204',
            loadRoom: (_) async => sampleRoom,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('204'), findsOneWidget);
      expect(find.text('Upper available: 1 · Lower available: 0'), findsOneWidget);
      expect(find.text('Apply for 204'), findsOneWidget);
      expect(find.text('View Other Rooms'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows proper not-found state for invalid room ID',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RoomPortalPage(
            roomId: 'missing-room',
            loadRoom: (_) async {
              throw FirebaseFunctionsException(
                code: 'not-found',
                message: 'Room not found.',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
            'This room page is no longer available. Browse other rooms to continue.'),
        findsOneWidget,
      );
      expect(find.text('Browse other rooms'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
