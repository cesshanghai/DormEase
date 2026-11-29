import 'package:dormease/admin/room_inventory_card.dart';
import 'package:dormease/core/bedspace.dart';
import 'package:dormease/core/models.dart';
import 'package:dormease/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

RoomInventoryCard _card({
  VoidCallback? onManage,
  VoidCallback? onResidents,
  VoidCallback? onQr,
  VoidCallback? onPreview,
  VoidCallback? onEdit,
  VoidCallback? onDelete,
}) {
  final room = Room(
    id: 'room-5',
    roomNumber: 'Room 5',
    status: 'available',
    capacity: 4,
    monthlyRate: 1500,
  );
  final spaces = [
    Bedspace.create(
      roomId: room.id,
      roomNumber: room.roomNumber,
      bunkNumber: 1,
      position: BedspacePosition.upper,
      legacyBedNumber: 'A',
      status: BedspaceStatus.occupied,
      tenantId: 'tenant-1',
    ),
    Bedspace.create(
      roomId: room.id,
      roomNumber: room.roomNumber,
      bunkNumber: 1,
      position: BedspacePosition.lower,
      legacyBedNumber: 'B',
      status: BedspaceStatus.reserved,
      tenantId: 'tenant-2',
    ),
    Bedspace.create(
      roomId: room.id,
      roomNumber: room.roomNumber,
      bunkNumber: 2,
      position: BedspacePosition.upper,
      legacyBedNumber: 'C',
      status: BedspaceStatus.available,
    ),
    Bedspace.create(
      roomId: room.id,
      roomNumber: room.roomNumber,
      bunkNumber: 2,
      position: BedspacePosition.lower,
      legacyBedNumber: 'D',
      status: BedspaceStatus.unavailable,
      unavailableReason: 'Repair',
    ),
  ];

  return RoomInventoryCard(
    room: room,
    occupancy: BedspaceOccupancy(bedspaces: spaces),
    residentCount: 1,
    onViewResidents: onResidents ?? () {},
    onManageBedspaces: onManage ?? () {},
    onShowQr: onQr ?? () {},
    onPreview: onPreview ?? () {},
    onEdit: onEdit ?? () {},
    onDelete: onDelete ?? () {},
  );
}

void main() {
  test('room display name avoids repeating an existing Room prefix', () {
    expect(
        roomDisplayName(const Room(
          id: 'room',
          roomNumber: 'Room 5',
          status: 'available',
          capacity: 4,
          monthlyRate: 1500,
        )),
        'Room 5');
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets('room inventory card fits ${width.toInt()}px viewport',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _card(),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Room 5'), findsOneWidget);
      expect(find.textContaining('4 bedspaces'), findsOneWidget);
      expect(find.text('2 / 4'), findsOneWidget);
      expect(find.text('1 Occupied'), findsOneWidget);
      expect(find.text('1 Reserved'), findsOneWidget);
      expect(find.text('1 Available'), findsOneWidget);
      expect(find.text('1 Unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('room card keeps resident and bedspace actions functional',
      (tester) async {
    var residentsOpened = false;
    var bedspacesOpened = false;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: _card(
            onManage: () => bedspacesOpened = true,
            onResidents: () => residentsOpened = true,
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Assignments (1)'));
    await tester.tap(find.text('Manage bedspaces'));

    expect(residentsOpened, isTrue);
    expect(bedspacesOpened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('room action menu preserves QR, preview, edit, and delete',
      (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: _card(
            onQr: () => calls.add('qr'),
            onPreview: () => calls.add('preview'),
            onEdit: () => calls.add('edit'),
            onDelete: () => calls.add('delete'),
          ),
        ),
      ),
    ));

    for (final action in [
      ('Room QR code', 'qr'),
      ('Public preview', 'preview'),
      ('Edit room', 'edit'),
      ('Delete room', 'delete'),
    ]) {
      await tester.tap(find.byTooltip('Room actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action.$1));
      await tester.pumpAndSettle();
    }

    expect(calls, ['qr', 'preview', 'edit', 'delete']);
    expect(tester.takeException(), isNull);
  });
}
