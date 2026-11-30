import 'package:dormease/core/models.dart';
import 'package:dormease/staff/staff_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser _staffUser() => const AppUser(
      uid: 'staff-uid-1',
      username: 'staff1',
      fullName: 'Juan Dela Cruz',
      role: 'staff',
      staffId: 'staff-1',
      mustChangePassword: false,
    );

Maintenance _job({
  required String id,
  required String status,
  required String description,
  String roomNumber = 'Room 1',
}) =>
    Maintenance(
      id: id,
      tenantId: 'tenant-1',
      tenantName: 'Tenant One',
      roomNumber: roomNumber,
      category: 'Plumbing',
      description: description,
      status: status,
      createdAt: DateTime(2026, 11, 29),
      priority: 'routine',
      internal: false,
    );

List<Maintenance> _sampleJobs() => [
      _job(id: 'j1', status: 'assigned', description: 'Task To Start 1'),
      _job(
          id: 'j2',
          status: 'correction_requested',
          description: 'Task To Start 2'),
      _job(id: 'j3', status: 'in_progress', description: 'Task In Progress'),
      _job(
          id: 'j4',
          status: 'pending_admin_verification',
          description: 'Task For Review'),
      _job(id: 'j5', status: 'resolved', description: 'Task Completed'),
    ];

Future<void> _pumpStaffHome(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: StaffHome(
        user: _staffUser(),
        jobsFuture: Future.value(_sampleJobs()),
        profileFuture: Future.value(const {
          'fullName': 'Juan Dela Cruz',
          'position': 'Maintenance Staff',
          'staffId': 'staff-1',
          'email': 'staff1@dormease.app',
          'phone': '09170000000',
          'status': 'active',
        }),
        announcementsStream:
            Stream<List<Announcement>>.value(const []).asBroadcastStream(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('StaffHome summary cards & My Work filter navigation', () {
    testWidgets('renders all 4 summary cards with live counts on mobile 2x2',
        (tester) async {
      await _pumpStaffHome(tester, size: const Size(390, 844));

      expect(tester.takeException(), isNull);
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('For review'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);

      // Counts: Open=2, In progress=1, For review=1, Completed=1
      expect(find.text('2'), findsOneWidget);
      expect(find.text('1'), findsNWidgets(3));

      // Verify 2x2 grid geometry: Open & In progress share top Y; For review & Completed share bottom Y
      final openPos = tester.getTopLeft(find.text('Open'));
      final progressPos = tester.getTopLeft(find.text('In progress'));
      final reviewPos = tester.getTopLeft(find.text('For review'));
      final completedPos = tester.getTopLeft(find.text('Completed'));

      expect(openPos.dy, closeTo(progressPos.dy, 2));
      expect(reviewPos.dy, closeTo(completedPos.dy, 2));
      expect(reviewPos.dy, greaterThan(openPos.dy));
    });

    testWidgets('renders 4 cards in 1 row on wider screens without overflow',
        (tester) async {
      await _pumpStaffHome(tester, size: const Size(900, 800));

      expect(tester.takeException(), isNull);
      final openY = tester.getTopLeft(find.text('Open')).dy;
      final completedY = tester.getTopLeft(find.text('Completed')).dy;
      expect(openY, closeTo(completedY, 2));
    });

    testWidgets('tapping Open card opens My Work with To start filter',
        (tester) async {
      await _pumpStaffHome(tester);

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('My Maintenance'), findsOneWidget);
      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'To start'),
      );
      expect(chip.selected, isTrue);
      expect(find.byKey(const ValueKey('j1')), findsOneWidget);
      expect(find.byKey(const ValueKey('j2')), findsOneWidget);
      expect(find.byKey(const ValueKey('j3')), findsNothing);
      expect(find.byKey(const ValueKey('j5')), findsNothing);
    });

    testWidgets(
        'tapping In progress card opens My Work with In progress filter',
        (tester) async {
      await _pumpStaffHome(tester);

      await tester.tap(find.text('In progress'));
      await tester.pumpAndSettle();

      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'In progress'),
      );
      expect(chip.selected, isTrue);
      expect(find.byKey(const ValueKey('j3')), findsOneWidget);
      expect(find.byKey(const ValueKey('j1')), findsNothing);
    });

    testWidgets('tapping For review card opens My Work with For review filter',
        (tester) async {
      await _pumpStaffHome(tester);

      await tester.tap(find.text('For review'));
      await tester.pumpAndSettle();

      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'For review'),
      );
      expect(chip.selected, isTrue);
      expect(find.byKey(const ValueKey('j4')), findsOneWidget);
      expect(find.byKey(const ValueKey('j3')), findsNothing);
    });

    testWidgets('tapping Completed card opens My Work with Completed filter',
        (tester) async {
      await _pumpStaffHome(tester);

      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();

      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Completed'),
      );
      expect(chip.selected, isTrue);
      expect(find.byKey(const ValueKey('j5')), findsOneWidget);
      expect(find.byKey(const ValueKey('j1')), findsNothing);

      // Manual filter switching continues to work
      await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All')).selected,
        isTrue,
      );
      expect(find.byKey(const ValueKey('j1')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('j5')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('j5')), findsOneWidget);
    });
  });
}
