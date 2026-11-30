import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

/// One bill in a list (used on Home and in History).
class BillTile extends StatelessWidget {
  final Bill bill;
  const BillTile({super.key, required this.bill});

  @override
  Widget build(BuildContext context) {
    final b = bill;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(fmtMonth(b.dueDate),
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black45)),
                  const SizedBox(height: 2),
                  Text(money(b.amount),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    b.isSettled
                        ? '${b.paymentMethod ?? ''} · Paid ${b.paymentDate == null ? '' : fmtDate(b.paymentDate!)}'
                        : 'Due ${fmtDate(b.dueDate)}',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  if (!b.isSettled && b.overdueDays > 0)
                    Text('${b.overdueDays} days overdue',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFFD97706))),
                  Text(
                      '${b.isSettled ? 'Late fee paid' : 'Late fee outstanding'}: '
                      '${money(b.isSettled ? b.lateFeePaid : b.lateFeeOutstanding)}',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black54)),
                  Text(
                    b.isSettled
                        ? 'Verified payment: ${money(b.verifiedPaymentAmount)}'
                        : 'Outstanding: ${money(b.outstandingBalance)}',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            StatePill(b.state),
          ],
        ),
      ),
    );
  }
}

/// History tab: payments and maintenance reports.
class HistoryScreen extends StatefulWidget {
  final AppUser user;
  final List<Bill> bills;
  const HistoryScreen({super.key, required this.user, required this.bills});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  bool _payments = true;

  @override
  Widget build(BuildContext context) {
    final bills = widget.bills.reversed.toList();
    return Scaffold(
      appBar: AppBar(
          title: const Text('History',
              style: TextStyle(fontWeight: FontWeight.w700))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                      value: true,
                      icon: Icon(Icons.receipt_long_outlined, size: 18),
                      label: Text('Payments')),
                  ButtonSegment(
                      value: false,
                      icon: Icon(Icons.build_outlined, size: 18),
                      label: Text('Reports')),
                ],
                selected: {_payments},
                onSelectionChanged: (v) => setState(() => _payments = v.first),
              ),
            ),
          ),
          Expanded(
            child: _payments
                ? (bills.isEmpty
                    ? const _Empty(
                        icon: Icons.receipt_long_outlined,
                        text:
                            'No bills yet. Your admin will generate your monthly bill.')
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
                        children: [for (final b in bills) BillTile(bill: b)],
                      ))
                : StreamBuilder<List<Maintenance>>(
                    stream: Db.tenantMaintenance(widget.user.uid),
                    builder: (context, snap) {
                      if (snap.hasError) {
                        return const _Empty(
                            icon: Icons.error_outline,
                            text: 'Could not load your reports.');
                      }
                      if (!snap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final list = snap.data!;
                      if (list.isEmpty) {
                        return const _Empty(
                            icon: Icons.build_outlined,
                            text:
                                'No reports yet. Tap the QR button to report an issue.');
                      }
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
                        children: [
                          for (final m in list) _ReportTile(report: m)
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ReportTile extends StatelessWidget {
  final Maintenance report;
  const _ReportTile({required this.report});

  @override
  Widget build(BuildContext context) {
    final m = report;
    final (bg, fg) = switch (m.status) {
      'resolved' => (const Color(0xFFE8F8F0), const Color(0xFF059669)),
      'in_progress' || 'assigned' || 'pending_admin_verification' => (
          const Color(0xFFE0F2FE),
          const Color(0xFF0284C7)
        ),
      'correction_requested' => (
          const Color(0xFFFFF1F2),
          const Color(0xFFE11D48)
        ),
      'pending' => (const Color(0xFFFEF3C7), const Color(0xFFD97706)),
      _ => (const Color(0xFFF3F4F6), const Color(0xFF6B7280)),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(m.category,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: kMaroonDark)),
                ),
                Pill(m.statusLabel, bg: bg, fg: fg),
              ],
            ),
            if (m.description.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(m.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Colors.black87)),
            ],
            const SizedBox(height: 6),
            Text(
              m.createdAt == null ? '' : 'Reported ${fmtDate(m.createdAt!)}',
              style: const TextStyle(fontSize: 12, color: Colors.black45),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Empty({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 44, color: Colors.black26),
              const SizedBox(height: 12),
              Text(text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54)),
            ],
          ),
        ),
      );
}
