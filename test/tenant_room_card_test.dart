import 'package:dormease/core/models.dart';
import 'package:dormease/tenant/tenant_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('room card opens details from its current tenant and room data',
      (tester) async {
    final tenant = _tenant(
      roomId: 'room-12',
      roomNumber: '12',
      bedNumber: 'D',
    );
    const room = Room(
      id: 'room-12',
      roomNumber: '12',
      status: 'available',
      capacity: 4,
      monthlyRate: 2200,
      description: 'A quiet shared room.',
      amenities: ['Study desk', 'Wi-Fi'],
    );

    await _showCard(tester, tenant, roomStream: Stream.value(room));
    await tester.pumpAndSettle();

    final card = find.byKey(const ValueKey('tenant-room-card'));
    expect(card, findsOneWidget);
    await tester.tap(card);
    await tester.pumpAndSettle();

    expect(find.text('Room details'), findsOneWidget);
    expect(find.text('Room 12'), findsNWidgets(2));
    expect(find.text('Bed D'), findsNWidgets(2));
    expect(find.text('4 beds'), findsOneWidget);
    expect(find.text('₱2,200.00/month'), findsOneWidget);
    expect(find.text('A quiet shared room.'), findsOneWidget);
    expect(find.text('Study desk'), findsOneWidget);

    await tester.tap(find.byTooltip('Close room details'));
    await tester.pumpAndSettle();
    expect(find.text('Room details'), findsNothing);
  });

  testWidgets('missing assignment opens a graceful empty details state',
      (tester) async {
    await _showCard(tester, _tenant());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('tenant-room-card')));
    await tester.pumpAndSettle();

    expect(find.text('No room assigned'), findsOneWidget);
    expect(find.textContaining('no room assignment on your tenant profile'),
        findsOneWidget);
  });
}

Tenant _tenant({String? roomId, String? roomNumber, String? bedNumber}) =>
    Tenant(
      id: 'tenant-uid',
      fullName: 'Test Tenant',
      username: 'tenant@example.com',
      status: 'active',
      roomId: roomId,
      roomNumber: roomNumber,
      bedNumber: bedNumber,
    );

Future<void> _showCard(
  WidgetTester tester,
  Tenant tenant, {
  Stream<Room?>? roomStream,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            child: TenantRoomCard(tenant: tenant, roomStream: roomStream),
          ),
        ),
      ),
    ),
  );
}
