import 'package:flutter_test/flutter_test.dart';

import 'package:dormease/core/models.dart';
import 'package:dormease/tenant/notices.dart';

void main() {
  test('announcements remain visible when the billing feed is unavailable', () {
    final postedAt = DateTime(2026, 11, 24, 9);
    final notices = buildTenantNotifications(
      announcements: [
        Announcement(
          id: 'notice-1',
          title: 'Water interruption',
          message: 'Water service will pause this afternoon.',
          audience: 'tenants',
          postedAt: postedAt,
        ),
      ],
    );

    expect(notices, hasLength(1));
    expect(notices.single.title, 'Water interruption');
    expect(notices.single.time, postedAt);
  });

  test('billing notices remain visible when announcements are unavailable', () {
    final sentAt = DateTime(2026, 11, 24, 8);
    final notices = buildTenantNotifications(
      bills: [
        Bill(
          id: 'bill-1',
          tenantId: 'tenant-1',
          tenantName: 'QA Tenant',
          roomNumber: 'QA-1',
          month: 'November 2026',
          status: 'pending',
          amount: 5000,
          lateFee: 0,
          dueDate: DateTime(2026, 11, 1),
          hasProof: false,
          reminderMessage: 'Your rent is due.',
          reminderSentAt: sentAt,
        ),
      ],
    );

    expect(notices, hasLength(1));
    expect(notices.single.title, 'Payment reminder');
    expect(notices.single.time, sentAt);
  });

  test('payment reminder displays the current room without rewriting bill history', () {
    final bill = Bill(
      id: 'bill-room-history',
      tenantId: 'tenant-1',
      tenantName: 'QA Tenant',
      roomNumber: 'Room 4',
      month: 'October 2026',
      status: 'pending',
      amount: 1500,
      lateFee: 150,
      dueDate: DateTime(2026, 10, 31),
      hasProof: false,
      reminderMessage: 'Your rent balance of ₱1,650 for Room 4 is now overdue.',
      reminderSentAt: DateTime(2026, 11, 2),
    );

    final notice = buildBillNotices(
      [bill],
      currentRoomNumber: 'Room 5',
    ).single;

    expect(notice.body, contains('for Room 5 is now overdue'));
    expect(notice.body, isNot(contains('Room 4')));
    expect(bill.roomNumber, 'Room 4');
    expect(bill.reminderMessage, contains('Room 4'));
  });

  test('maintenance correction feedback is surfaced as a tenant notice', () {
    final reviewedAt = DateTime(2026, 11, 24, 10);
    final notices = buildTenantNotifications(
      maintenance: [
        Maintenance(
          id: 'request-12345',
          tenantId: 'tenant-1',
          tenantName: 'QA Tenant',
          roomNumber: 'A-1',
          category: 'Plumbing',
          description: 'Sink is leaking.',
          status: 'correction_requested',
          adminFeedback: 'Please attach a photo of the replaced valve.',
          reviewedAt: reviewedAt,
        ),
      ],
    );

    expect(notices, hasLength(1));
    expect(notices.single.title, 'Maintenance correction requested');
    expect(notices.single.body, 'Please attach a photo of the replaced valve.');
    expect(notices.single.time, reviewedAt);
  });

  test('unknown maintenance states do not create misleading notices', () {
    final notices = buildTenantNotifications(
      maintenance: [
        Maintenance(
          id: 'request-12345',
          tenantId: 'tenant-1',
          tenantName: 'QA Tenant',
          roomNumber: 'A-1',
          category: 'Plumbing',
          description: 'Sink is leaking.',
          status: 'legacy_unknown',
        ),
      ],
    );

    expect(notices, isEmpty);
  });
}
