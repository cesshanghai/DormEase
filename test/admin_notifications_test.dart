import 'package:dormease/admin/admin_notifications.dart';
import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Bill _bill({
  required String id,
  String tenantName = 'RACHELL',
  String roomNumber = 'Room 1',
  double amount = 1500,
  double rentPaid = 0,
  int overdueDays = 0,
  bool hasProof = false,
  String status = 'pending',
  required DateTime dueDate,
  DateTime? proofSubmittedAt,
  DateTime? paymentDate,
  String? periodStart,
}) =>
    Bill(
      id: id,
      tenantId: 't-$id',
      tenantName: tenantName,
      roomNumber: roomNumber,
      month: 'November 2026',
      status: status,
      periodStart: periodStart,
      amount: amount,
      lateFee: 0,
      rentPaid: rentPaid,
      lateFeePaid: 0,
      overdueDays: overdueDays,
      dueDate: dueDate,
      proofSubmittedAt: proofSubmittedAt,
      paymentDate: paymentDate,
      hasProof: hasProof,
    );

Maintenance _repair({
  required String id,
  required String status,
  String description = 'Leaking faucet',
  DateTime? createdAt,
  DateTime? completionSubmittedAt,
}) =>
    Maintenance(
      id: id,
      tenantId: 't-1',
      tenantName: 'RACHELL',
      roomNumber: 'Room 1',
      category: 'Plumbing',
      description: description,
      status: status,
      createdAt: createdAt,
      completionSubmittedAt: completionSubmittedAt,
      priority: 'routine',
      internal: false,
    );

void main() {
  group('formatAdminRoomLabel', () {
    test('does not duplicate Room prefix when already present', () {
      expect(formatAdminRoomLabel('Room 1'), 'Room 1');
      expect(formatAdminRoomLabel('room 12'), 'Room 12');
      expect(formatAdminRoomLabel('  Room   A2 '), 'Room A2');
    });

    test('adds Room prefix for bare room numbers and handles blanks', () {
      expect(formatAdminRoomLabel('101'), 'Room 101');
      expect(formatAdminRoomLabel(''), 'Room —');
      expect(formatAdminRoomLabel('Room'), 'Room —');
      expect(formatAdminRoomLabel(null), 'Room —');
    });
  });

  group('buildAdminNotifications', () {
    test('formats notification body without duplicated Room prefix', () {
      final now = DateTime.now();
      final notices = buildAdminNotifications(
        bills: [
          _bill(
            id: 'b1',
            tenantName: 'RACHELL',
            roomNumber: 'Room 1',
            amount: 1500,
            dueDate: now.subtract(const Duration(days: 1)),
          ),
        ],
        repairs: const [],
      );

      expect(notices, hasLength(1));
      expect(notices.first.title, 'Pending payment from RACHELL');
      expect(notices.first.body, contains('Room 1'));
      expect(notices.first.body, isNot(contains('Room Room 1')));
    });

    test('excludes future upcoming bills so recent events stay on top', () {
      final now = DateTime.now();
      final futureDue = now.add(const Duration(days: 20));
      final futurePeriodStart =
          '${futureDue.year.toString().padLeft(4, '0')}-${futureDue.month.toString().padLeft(2, '0')}-${futureDue.day.toString().padLeft(2, '0')}';

      final notices = buildAdminNotifications(
        bills: [
          _bill(
            id: 'upcoming-1',
            tenantName: 'Future Tenant',
            dueDate: futureDue,
            periodStart: futurePeriodStart,
          ),
          _bill(
            id: 'proof-1',
            tenantName: 'Active Tenant',
            hasProof: true,
            dueDate: now.subtract(const Duration(days: 2)),
            proofSubmittedAt: now,
          ),
        ],
        repairs: const [],
      );

      expect(notices.map((n) => n.title), ['Payment proof from Active Tenant']);
    });

    test('changes notification ID when a due bill receives payment proof', () {
      final now = DateTime.now();
      final dueOnly = buildAdminNotifications(
        bills: [
          _bill(
            id: 'b2',
            dueDate: now.subtract(const Duration(days: 1)),
          ),
        ],
        repairs: const [],
      );
      final withProof = buildAdminNotifications(
        bills: [
          _bill(
            id: 'b2',
            hasProof: true,
            dueDate: now.subtract(const Duration(days: 1)),
            proofSubmittedAt: now,
          ),
        ],
        repairs: const [],
      );

      expect(dueOnly.single.id, isNot(withProof.single.id));
    });

    test('filters maintenance to pending and pending_admin_verification only',
        () {
      final now = DateTime.now();
      final notices = buildAdminNotifications(
        bills: const [],
        repairs: [
          _repair(id: 'm1', status: 'pending', createdAt: now),
          _repair(
            id: 'm2',
            status: 'pending_admin_verification',
            createdAt: now.subtract(const Duration(hours: 2)),
            completionSubmittedAt: now.add(const Duration(minutes: 5)),
          ),
          _repair(id: 'm3', status: 'assigned', createdAt: now),
          _repair(id: 'm4', status: 'in_progress', createdAt: now),
          _repair(id: 'm5', status: 'resolved', createdAt: now),
          _repair(id: 'm6', status: 'cancelled', createdAt: now),
        ],
      );

      expect(notices, hasLength(2));
      expect(notices.first.title, 'Maintenance awaiting verification');
      expect(notices.last.title, 'New maintenance request');
    });
  });
}
