import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/widgets.dart';

class Notice {
  final String id;
  final IconData icon;
  final Color bg, fg;
  final String title, body;
  final DateTime? time;
  final int? destinationTab;

  const Notice({
    this.id = '',
    required this.icon,
    required this.bg,
    required this.fg,
    required this.title,
    required this.body,
    this.time,
    this.destinationTab,
  });
}

/// Session-scoped read-state store keyed by tenant UID so read state persists
/// across screen navigations without leaking between tenant accounts.
class TenantNotificationReadStore extends ChangeNotifier {
  static final Map<String, TenantNotificationReadStore> _byUid = {};

  static TenantNotificationReadStore forUser(String uid) =>
      _byUid.putIfAbsent(uid, () => TenantNotificationReadStore._());

  TenantNotificationReadStore._();

  final Set<String> _readIds = <String>{};

  bool isRead(String id) => id.isNotEmpty && _readIds.contains(id);

  int unreadCount(List<Notice> items) =>
      items.where((item) => item.id.isNotEmpty && !_readIds.contains(item.id)).length;

  void markRead(String id) {
    if (id.isNotEmpty && _readIds.add(id)) {
      notifyListeners();
    }
  }

  void markAllRead(Iterable<String> ids) {
    final before = _readIds.length;
    _readIds.addAll(ids.where((id) => id.isNotEmpty));
    if (_readIds.length != before) {
      notifyListeners();
    }
  }
}

/// Notifications derived from the resident's own bills and activity. Newest
/// first.
String reminderForCurrentRoom(Bill bill, String? currentRoomNumber) {
  final reminder = bill.reminderMessage ?? '';
  final previousRoom = bill.roomNumber.trim();
  final currentRoom = currentRoomNumber?.trim() ?? '';
  if (reminder.isEmpty ||
      previousRoom.isEmpty ||
      currentRoom.isEmpty ||
      previousRoom == currentRoom) {
    return reminder;
  }
  // Admin reminders use this exact room phrase. Replace only that snapshot
  // segment for display; the bill and its financial/audit history stay intact.
  return reminder.replaceFirst('for $previousRoom ', 'for $currentRoom ');
}

List<Notice> buildBillNotices(
  List<Bill> bills, {
  String? currentRoomNumber,
}) {
  final out = <Notice>[];
  for (final b in bills.where((bill) =>
      bill.state == BillState.awaiting && bill.proofSubmittedAt != null)) {
    final submittedAt = b.proofSubmittedAt!;
    final submittedAmount = b.proofAmount == null
        ? 'Payment proof'
        : 'Payment proof for ${money(b.proofAmount!)}';
    out.add(Notice(
      id: 'bill-proof-submitted-${b.id}-${submittedAt.millisecondsSinceEpoch}',
      icon: Icons.receipt_long_outlined,
      bg: const Color(0xFFFFF7ED),
      fg: const Color(0xFFC2410C),
      title: 'Payment proof submitted',
      body:
          '$submittedAmount for ${b.month} is awaiting Admin verification. It is not counted as paid yet.',
      time: submittedAt,
      destinationTab: 1,
    ));
  }
  for (final b in bills.where((bill) =>
      bill.paymentDate != null && bill.amountPaid > 0 && !bill.isCancelled)) {
    final paymentDate = b.paymentDate!;
    final remaining = b.outstandingBalance > 0
        ? ' ${money(b.outstandingBalance)} remains on the bill.'
        : ' The bill is paid.';
    out.add(Notice(
      id: 'bill-payment-${b.id}-${paymentDate.millisecondsSinceEpoch}-${b.amountPaid.toStringAsFixed(2)}',
      icon: Icons.check_circle_outline,
      bg: const Color(0xFFECFDF5),
      fg: const Color(0xFF047857),
      title: b.isSettled ? 'Payment verified' : 'Payment recorded',
      body:
          '${b.month}: ${money(b.amountPaid)} verified to date.$remaining',
      time: paymentDate,
      destinationTab: 1,
    ));
  }
  for (final b in bills.where((b) => b.state == BillState.needsReview)) {
    out.add(Notice(
      id: 'bill-review-${b.id}',
      icon: Icons.help_outline,
      bg: const Color(0xFFE5E7EB),
      fg: const Color(0xFF4B5563),
      title: 'Billing status needs review',
      body:
          'The bill status cannot be confirmed. Contact the dorm admin before paying.',
      time: b.dueDate,
      destinationTab: 1,
    ));
  }
  for (final b in bills.where((b) =>
      !b.isSettled &&
      !b.isCancelled &&
      !b.hasProof &&
      b.state != BillState.needsReview)) {
    if (b.reminderMessage != null && b.reminderSentAt != null) {
      out.add(Notice(
        id: 'bill-reminder-${b.id}-${b.reminderSentAt!.millisecondsSinceEpoch}',
        icon: Icons.notifications_active_outlined,
        bg: const Color(0xFFFFF1F2),
        fg: const Color(0xFFE11D48),
        title: 'Payment reminder',
        body: reminderForCurrentRoom(b, currentRoomNumber),
        time: b.reminderSentAt,
        destinationTab: 1,
      ));
    }
    if (b.rejectionReason != null && b.rejectionReason!.isNotEmpty) {
      out.add(Notice(
        id: 'bill-rejected-${b.id}-${b.proofSubmittedAt?.millisecondsSinceEpoch ?? 0}',
        icon: Icons.error_outline,
        bg: const Color(0xFFFFE4E6),
        fg: const Color(0xFFE11D48),
        title: 'Payment proof rejected',
        body: '${b.rejectionReason} Please upload a new proof.',
        time: b.proofSubmittedAt,
        destinationTab: 1,
      ));
    }
    if (b.state == BillState.overdue ||
        b.state == BillState.overduePartiallyPaid) {
      out.add(Notice(
        id: 'bill-overdue-${b.id}',
        icon: Icons.schedule,
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFFD97706),
        title: 'Rent overdue',
        body:
            '${money(b.outstandingBalance)} remains due since ${fmtDate(b.dueDate)} (${b.daysLate} days late).',
        time: b.dueDate,
        destinationTab: 1,
      ));
    } else if (b.state == BillState.gracePeriod) {
      out.add(Notice(
        id: 'bill-grace-${b.id}',
        icon: Icons.schedule_outlined,
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFFD97706),
        title: 'Rent grace period',
        body:
            '${money(b.outstandingBalance)} remains due. No late fee applies during the 7-day grace period.',
        time: b.dueDate,
        destinationTab: 1,
      ));
    }
  }
  out.sort(
      (a, b) => (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
  return out;
}

/// Current lifecycle state is derived from each tenant-owned maintenance
/// record. The timestamps are written by the existing Admin/Staff callables.
List<Notice> buildMaintenanceNotices(List<Maintenance> requests) {
  final notices = <Notice>[];
  for (final request in requests) {
    final (title, body, time) = switch (request.status) {
      'pending' => (
          'Maintenance request received',
          'Your ${request.category} request has been received.',
          request.createdAt,
        ),
      'assigned' => (
          'Maintenance staff assigned',
          'Staff has been assigned to your ${request.category} request.',
          request.assignedAt ?? request.createdAt,
        ),
      'in_progress' => (
          'Maintenance work started',
          'Work has started on your ${request.category} request.',
          request.workStartedAt ?? request.createdAt,
        ),
      'pending_admin_verification' => (
          'Maintenance work submitted for review',
          'The completed ${request.category} work is awaiting Admin review.',
          request.completionSubmittedAt ?? request.createdAt,
        ),
      'correction_requested' => (
          'Maintenance correction requested',
          request.adminFeedback?.trim().isNotEmpty == true
              ? request.adminFeedback!.trim()
              : 'Admin requested a correction to your ${request.category} request.',
          request.reviewedAt ?? request.createdAt,
        ),
      'resolved' => (
          'Maintenance request resolved',
          'Your ${request.category} request has been reviewed and resolved.',
          request.resolvedAt ?? request.createdAt,
        ),
      _ => (null, null, null),
    };
    if (title == null || body == null) continue;
    notices.add(Notice(
      id: 'maintenance-${request.id}-${request.status}',
      icon: Icons.build_outlined,
      bg: request.status == 'correction_requested'
          ? const Color(0xFFFFF1F2)
          : const Color(0xFFE0F2FE),
      fg: request.status == 'correction_requested'
          ? const Color(0xFFE11D48)
          : const Color(0xFF0284C7),
      title: title,
      body: body,
      time: time,
      destinationTab: 1,
    ));
  }
  return notices;
}

/// Combines whichever tenant notification feeds loaded successfully. A failed
/// feed is represented by null so it cannot hide results from the other feed.
List<Notice> buildTenantNotifications({
  List<Bill>? bills,
  List<Announcement>? announcements,
  List<Maintenance>? maintenance,
  String? currentRoomNumber,
}) {
  final raw = <Notice>[
    if (bills != null)
      ...buildBillNotices(bills, currentRoomNumber: currentRoomNumber),
    if (maintenance != null) ...buildMaintenanceNotices(maintenance),
    for (final announcement
        in (announcements ?? const <Announcement>[]).take(10))
      Notice(
        id: 'announcement-${announcement.id}',
        icon: Icons.campaign_outlined,
        bg: const Color(0xFFF1F5F9),
        fg: const Color(0xFF334155),
        title: announcement.title,
        body: announcement.message,
        time: announcement.postedAt,
        destinationTab: 0,
      ),
  ];
  final seenIds = <String>{};
  final notices = <Notice>[];
  for (final notice in raw) {
    if (notice.id.isEmpty || seenIds.add(notice.id)) {
      notices.add(notice);
    }
  }
  notices.sort(
      (a, b) => (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
  return notices;
}
