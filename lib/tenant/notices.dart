import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/widgets.dart';

class Notice {
  final IconData icon;
  final Color bg, fg;
  final String title, body;
  final DateTime? time;
  const Notice({
    required this.icon,
    required this.bg,
    required this.fg,
    required this.title,
    required this.body,
    this.time,
  });
}

/// Notifications derived from the resident's own bills: admin reminders,
/// rejected proofs, and overdue bills. Newest first.
List<Notice> buildBillNotices(List<Bill> bills) {
  final out = <Notice>[];
  for (final b in bills.where((b) => !b.isPaid && !b.hasProof)) {
    if (b.reminderMessage != null && b.reminderSentAt != null) {
      out.add(Notice(
        icon: Icons.notifications_active_outlined,
        bg: const Color(0xFFFFF1F2),
        fg: const Color(0xFFE11D48),
        title: 'Payment reminder',
        body: b.reminderMessage!,
        time: b.reminderSentAt,
      ));
    }
    if (b.rejectionReason != null && b.rejectionReason!.isNotEmpty) {
      out.add(Notice(
        icon: Icons.error_outline,
        bg: const Color(0xFFFFE4E6),
        fg: const Color(0xFFE11D48),
        title: 'Payment proof rejected',
        body: '${b.rejectionReason} Please upload a new proof.',
        time: b.proofSubmittedAt,
      ));
    }
    if (b.state == BillState.overdue) {
      out.add(Notice(
        icon: Icons.schedule,
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFFD97706),
        title: 'Rent overdue',
        body:
            '${money(b.amount)} was due on ${fmtDate(b.dueDate)} (${b.daysLate} days late).',
        time: b.dueDate,
      ));
    }
  }
  out.sort(
      (a, b) => (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
  return out;
}
