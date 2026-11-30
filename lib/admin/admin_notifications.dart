import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/widgets.dart';

enum AdminNoticeType { payment, overdue, maintenance, guestApplication }

class AdminNotice {
  final String id, title, body;
  final AdminNoticeType type;
  final int page; // admin page index to open
  final DateTime? time;

  const AdminNotice(
    this.id,
    this.type,
    this.title,
    this.body,
    this.page,
    this.time,
  );
}

/// Normalizes a stored room value so prefixes like "Room 1" never render as
/// "Room Room 1", while bare values like "101" still render as "Room 101".
String formatAdminRoomLabel(String? value) {
  final room = value?.trim() ?? '';
  if (room.isEmpty) return 'Room —';
  final match = RegExp(r'^room\s*(.*)$', caseSensitive: false).firstMatch(room);
  if (match == null) return 'Room $room';
  final suffix = match.group(1)!.trim();
  return suffix.isEmpty ? 'Room —' : 'Room $suffix';
}

/// Builds live Admin notifications from bills, maintenance tickets, and guest
/// applications using the existing categories plus guestApplication.
List<AdminNotice> buildAdminNotifications({
  required List<Bill> bills,
  required List<Maintenance> repairs,
  List<GuestApplication> applications = const [],
  int limit = 20,
}) {
  final out = <AdminNotice>[];
  for (final b in bills) {
    if (b.isSettled) continue;
    final roomLabel = formatAdminRoomLabel(b.roomNumber);
    final name = b.tenantName.trim().isEmpty ? 'a tenant' : b.tenantName.trim();
    switch (b.state) {
      case BillState.cancelled:
      case BillState.upcoming:
      case BillState.paid:
        break;
      case BillState.needsReview:
        out.add(AdminNotice(
          'payment-review-${b.id}',
          AdminNoticeType.payment,
          'Bill needs review: $name',
          'The saved bill status is unsupported. Review the billing record before taking payment action. $roomLabel.',
          4,
          b.proofSubmittedAt ?? b.paymentDate ?? b.dueDate,
        ));
      case BillState.overdue:
      case BillState.overduePartiallyPaid:
        out.add(AdminNotice(
          'payment-${b.state.name}-${b.id}',
          AdminNoticeType.overdue,
          'Overdue rent: $name',
          '${money(b.outstandingBalance)} outstanding · $roomLabel · due ${DateFormat('MMM dd, yyyy').format(b.dueDate)}',
          4,
          b.paymentDate ?? b.dueDate,
        ));
      case BillState.awaiting:
        out.add(AdminNotice(
          'payment-awaiting-${b.id}-${b.proofSubmittedAt?.millisecondsSinceEpoch ?? 0}',
          AdminNoticeType.payment,
          'Payment proof from $name',
          '${money(b.outstandingBalance)} outstanding · $roomLabel · ${b.state.label}',
          4,
          b.proofSubmittedAt ?? b.paymentDate ?? b.dueDate,
        ));
      case BillState.due:
      case BillState.gracePeriod:
      case BillState.partiallyPaid:
        out.add(AdminNotice(
          'payment-${b.state.name}-${b.id}',
          AdminNoticeType.payment,
          'Pending payment from $name',
          '${money(b.outstandingBalance)} outstanding · $roomLabel · ${b.state.label}',
          4,
          b.paymentDate ?? b.proofSubmittedAt ?? b.dueDate,
        ));
    }
  }

  for (final m in repairs) {
    if (m.status != 'pending' && m.status != 'pending_admin_verification') {
      continue;
    }
    final text = m.description.isEmpty ? m.category : m.description;
    final summary = text.length > 70 ? '${text.substring(0, 70)}…' : text;
    final isVerification = m.status == 'pending_admin_verification';
    out.add(AdminNotice(
      'maintenance-${m.status}-${m.id}',
      AdminNoticeType.maintenance,
      isVerification
          ? 'Maintenance awaiting verification'
          : 'New maintenance request',
      summary,
      5,
      isVerification ? (m.completionSubmittedAt ?? m.createdAt) : m.createdAt,
    ));
  }

  for (final app in applications) {
    if (app.status != 'pending') continue;
    final name = '${app.firstName} ${app.lastName}'.trim().isEmpty
        ? 'An applicant'
        : '${app.firstName} ${app.lastName}'.trim();
    final roomLabel = app.preferredRoomNumber.isNotEmpty
        ? formatAdminRoomLabel(app.preferredRoomNumber)
        : 'No room preference';
    out.add(AdminNotice(
      'guest-${app.id}',
      AdminNoticeType.guestApplication,
      'New guest application: $name',
      '$roomLabel · Pending review',
      8, // Guest Applications page index
      app.submittedAt,
    ));
  }

  out.sort((a, b) =>
      (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
  return out.take(limit).toList();
}
