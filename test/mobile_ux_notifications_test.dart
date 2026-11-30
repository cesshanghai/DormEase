import 'dart:async';

import 'package:dormease/core/models.dart';
import 'package:dormease/core/portal_access.dart';
import 'package:dormease/core/screens/portal_selection_screen.dart';
import 'package:dormease/staff/staff_change_password_dialog.dart';
import 'package:dormease/staff/staff_notifications.dart';
import 'package:dormease/tenant/notices.dart';
import 'package:dormease/tenant/notifications_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Maintenance _job({
  required String id,
  required String status,
  String roomNumber = 'Room 1',
  String category = 'Plumbing',
  String description = 'Fix sink',
  String? adminFeedback,
  DateTime? assignedAt,
  DateTime? reviewedAt,
  DateTime? createdAt,
}) =>
    Maintenance(
      id: id,
      tenantId: 'tenant-1',
      tenantName: 'Test Tenant',
      roomNumber: roomNumber,
      category: category,
      description: description,
      status: status,
      adminFeedback: adminFeedback,
      assignedAt: assignedAt,
      reviewedAt: reviewedAt,
      createdAt: createdAt ?? DateTime(2026, 11, 29),
      priority: 'routine',
      internal: false,
    );

Announcement _announcement({
  required String id,
  required String audience,
  String title = 'Notice',
  String message = 'Body',
  DateTime? postedAt,
}) =>
    Announcement(
      id: id,
      title: title,
      message: message,
      audience: audience,
      postedAt: postedAt ?? DateTime(2026, 11, 29),
    );

AppUser _tenantUser(String uid) => AppUser(
      uid: uid,
      username: uid,
      fullName: 'Test Tenant',
      role: 'tenant',
      mustChangePassword: false,
    );

void main() {
  group('PortalSelectionScreen', () {
    testWidgets('renders Tenant and Staff portals and preserves navigation',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final selected = <Portal>[];
      await tester.pumpWidget(
        MaterialApp(
          home: PortalSelectionScreen(onSelected: selected.add),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Choose your portal'), findsOneWidget);
      expect(find.text('Tenant Portal'), findsOneWidget);
      expect(find.text('Staff Portal'), findsOneWidget);
      expect(find.text('RESIDENT'), findsOneWidget);
      expect(find.text('OPERATIONS'), findsOneWidget);

      await tester.tap(find.text('Tenant Portal'));
      await tester.pump();
      await tester.tap(find.text('Staff Portal'));
      await tester.pump();

      expect(selected, [Portal.tenant, Portal.staff]);
    });
  });

  group('Staff notifications', () {
    test('builds scoped, deduplicated notifications for Staff', () {
      final now = DateTime(2026, 11, 30, 8, 0);
      final job = _job(
        id: 'j1',
        status: 'assigned',
        assignedAt: now,
      );
      final notices = buildStaffNotifications(
        jobs: [job, job],
        announcements: [
          _announcement(id: 'a1', audience: 'public', title: 'Water Outage'),
          _announcement(id: 'a2', audience: 'tenants', title: 'Tenants Only'),
          _announcement(id: 'a3', audience: 'guests', title: 'Guests Only'),
        ],
      );

      expect(notices, hasLength(2));
      expect(notices.map((n) => n.title), contains('New work assigned · Room 1'));
      expect(notices.map((n) => n.title), contains('Water Outage'));
      expect(notices.map((n) => n.title), isNot(contains('Tenants Only')));
      expect(notices.map((n) => n.title), isNot(contains('Guests Only')));
    });

    testWidgets('supports loading, mark-as-read, mark-all-read, and tap navigation',
        (tester) async {
      final completer = Completer<List<Maintenance>>();
      final navigated = <int>[];

      await tester.pumpWidget(
        MaterialApp(
          home: StaffNotificationsScreen(
            uid: 'staff-uid-1',
            jobsFuture: completer.future,
            onRetryJobs: () {},
            onNavigateTab: navigated.add,
            announcementsStream: Stream.value([
              _announcement(id: 'pub-1', audience: 'public', title: 'Drill'),
            ]),
          ),
        ),
      );
      await tester.pump();

      completer.complete([
        _job(
          id: 'job-1',
          status: 'correction_requested',
          adminFeedback: 'Please upload clearer photo',
          reviewedAt: DateTime(2026, 11, 30, 9, 0),
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.text('2 unread'), findsOneWidget);
      expect(find.text('Mark all as read'), findsOneWidget);
      expect(find.text('Correction requested · Room 1'), findsOneWidget);

      await tester.tap(find.text('Mark all as read'));
      await tester.pumpAndSettle();

      expect(find.text('All notifications read'), findsOneWidget);

      await tester.tap(find.text('Correction requested · Room 1'));
      await tester.pumpAndSettle();

      expect(navigated, [1]);
    });

    testWidgets('shows empty and error states with retry', (tester) async {
      var retried = false;
      final errorCompleter = Completer<List<Maintenance>>();
      await tester.pumpWidget(
        MaterialApp(
          home: StaffNotificationsScreen(
            uid: 'staff-uid-empty',
            jobsFuture: errorCompleter.future,
            onRetryJobs: () => retried = true,
            onNavigateTab: (_) {},
            announcementsStream: Stream.value(const []),
          ),
        ),
      );
      await tester.pump();
      errorCompleter.completeError(Exception('network'));
      await tester.pumpAndSettle();

      expect(find.text('Assigned work updates could not be loaded.'),
          findsOneWidget);
      expect(find.text("You're all caught up."), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retried, isTrue);
    });
  });

  group('StaffChangePasswordDialog', () {
    testWidgets('validates inputs and handles auth errors and success',
        (tester) async {
      String? submittedCurrent;
      String? submittedNext;
      var failWithWrongPassword = true;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => StaffChangePasswordDialog(
                    onSubmit: (current, next) async {
                      if (failWithWrongPassword) {
                        throw FirebaseAuthException(code: 'wrong-password');
                      }
                      submittedCurrent = current;
                      submittedNext = next;
                    },
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Empty current password
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Enter your current password.'), findsOneWidget);

      // Short new password
      await tester.enterText(
          find.widgetWithText(TextField, 'Current password'), 'OldPass123');
      await tester.enterText(
          find.widgetWithText(TextField, 'New password'), 'short');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('New password must be at least 8 characters.'),
          findsOneWidget);

      // Mismatch
      await tester.enterText(
          find.widgetWithText(TextField, 'New password'), 'NewPass123');
      await tester.enterText(
          find.widgetWithText(TextField, 'Confirm new password'), 'Mismatch1');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('The new passwords do not match.'), findsOneWidget);

      // Wrong password error from Firebase Auth
      await tester.enterText(
          find.widgetWithText(TextField, 'Confirm new password'), 'NewPass123');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Your current password is incorrect.'), findsOneWidget);

      // Successful change
      failWithWrongPassword = false;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(submittedCurrent, 'OldPass123');
      expect(submittedNext, 'NewPass123');
      expect(find.text('Password updated.'), findsOneWidget);
      expect(find.text('Change password'), findsNothing);
    });
  });

  group('Tenant notifications', () {
    test('scopes read state per tenant UID and prevents duplicates', () {
      final a1 = _announcement(id: 'ann-1', audience: 'tenants', title: 'Rule');
      final notices = buildTenantNotifications(
        bills: const [],
        announcements: [a1, a1],
        maintenance: [
          _job(id: 'm1', status: 'in_progress'),
        ],
      );

      expect(notices, hasLength(2));

      final storeA = TenantNotificationReadStore.forUser('tenant-a');
      final storeB = TenantNotificationReadStore.forUser('tenant-b');
      storeA.markRead(notices.first.id);

      expect(storeA.unreadCount(notices), 1);
      expect(storeB.unreadCount(notices), 2);

      storeB.markAllRead(notices.map((n) => n.id));
      expect(storeB.unreadCount(notices), 0);
      expect(storeA.unreadCount(notices), 1);
    });

    testWidgets('supports mark all as read and tap navigation', (tester) async {
      final navigated = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: NotificationsScreen(
            user: _tenantUser('tenant-ui-1'),
            currentRoomNumber: 'Room 1',
            onNavigateTab: navigated.add,
            billsStream: Stream.value([
              Bill(
                id: 'bill-1',
                tenantId: 'tenant-ui-1',
                tenantName: 'Test Tenant',
                roomNumber: 'Room 1',
                month: 'November 2026',
                status: 'pending',
                amount: 1500,
                lateFee: 0,
                rentPaid: 0,
                lateFeePaid: 0,
                overdueDays: 10,
                dueDate: DateTime(2026, 11, 10),
                hasProof: false,
              ),
            ]),
            announcementsStream: Stream.value(const []),
            maintenanceStream: Stream.value([
              _job(id: 'm-ui-1', status: 'resolved'),
            ]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 unread'), findsOneWidget);
      expect(find.text('Rent overdue'), findsOneWidget);
      expect(find.text('Maintenance request resolved'), findsOneWidget);

      await tester.tap(find.text('Mark all as read'));
      await tester.pumpAndSettle();
      expect(find.text('All notifications read'), findsOneWidget);

      await tester.tap(find.text('Rent overdue'));
      await tester.pumpAndSettle();
      expect(navigated, [1]);
    });
  });
}
