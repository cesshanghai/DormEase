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
  });
}
