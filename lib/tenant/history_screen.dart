import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'upload_proof_screen.dart';

/// One bill in a list (used on Home and in History).
class BillTile extends StatelessWidget {
  final Bill bill;
  final VoidCallback? onUploadProof;
  const BillTile({super.key, required this.bill, this.onUploadProof});

  @override
  Widget build(BuildContext context) {
    final b = bill;
    final statusText = b.isCancelled
        ? 'Bill cancelled by Admin'
        : b.isSettled
            ? '${b.paymentMethod ?? ''} · Paid ${b.paymentDate == null ? '' : fmtDate(b.paymentDate!)}'
            : b.state == BillState.needsReview
                ? 'Billing status needs Admin review'
                : b.state == BillState.upcoming
                    ? 'Upcoming · due ${fmtDate(b.dueDate)}'
                    : b.state == BillState.awaiting
                        ? 'Proof submitted · awaiting Admin verification'
                        : (b.rejectionReason?.trim().isNotEmpty ?? false)
                            ? 'Payment proof rejected'
                            : b.amountPaid > 0
                                ? 'Partial payment verified'
                                : 'Due ${fmtDate(b.dueDate)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fmtMonth(b.dueDate),
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black45)),
                      const SizedBox(height: 2),
                      Text(money(b.amount),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(statusText,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                      if (b.isCancelled &&
                          (b.cancellationReason?.trim().isNotEmpty ?? false))
                        Text('Reason: ${b.cancellationReason}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54)),
                      if (b.state == BillState.needsReview)
                        const Text(
                          'This amount is not confirmed as payable until the bill is reviewed.',
                          style: TextStyle(fontSize: 12, color: Colors.black54),
                        ),
                      if (b.state == BillState.awaiting)
                        Text(
                          '${b.proofAmount == null ? 'Proof amount not recorded' : 'Submitted ${money(b.proofAmount!)}'}'
                          '${b.proofSubmittedAt == null ? '' : ' · ${fmtDate(b.proofSubmittedAt!)}'}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54),
                        ),
                      if (!b.isSettled &&
                          !b.isCancelled &&
                          b.state != BillState.needsReview &&
                          b.overdueDays > 0)
                        Text('${b.overdueDays} days overdue',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFFD97706))),
                      if (b.state != BillState.needsReview && !b.isCancelled)
                        Text(
                            '${b.isSettled ? 'Late fee paid' : 'Late fee outstanding'}: '
                            '${money(b.isSettled ? b.lateFeePaid : b.lateFeeOutstanding)}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54)),
                      if (b.rejectionReason?.trim().isNotEmpty ?? false)
                        Text('Admin reason: ${b.rejectionReason}',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFFE11D48))),
                      Text(
                        b.isCancelled
                            ? 'Cancelled · no payment due'
                            : b.isSettled
                                ? 'Verified payment: ${money(b.verifiedPaymentAmount)}'
                                : b.state == BillState.needsReview
                                    ? 'Recorded balance: ${money(b.outstandingBalance)}'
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
            if (onUploadProof != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onUploadProof,
                  icon: const Icon(Icons.upload_outlined, size: 18),
                  label: const Text('Submit payment proof'),
                ),
              ),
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
  final bool paymentError;
  final VoidCallback? onRetryPayments;
  const HistoryScreen({
    super.key,
    required this.user,
    required this.bills,
    this.paymentError = false,
    this.onRetryPayments,
  });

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
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: _payments
                    ? (widget.paymentError
                        ? _PaymentHistoryError(onRetry: widget.onRetryPayments)
                        : bills.isEmpty
                            ? const _Empty(
                                icon: Icons.receipt_long_outlined,
                                text:
                                    'No bills yet. Your admin will generate your monthly bill.')
                            : ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 16, 16, 48),
                                children: [
                                  for (final b in bills)
                                    BillTile(
                                      bill: b,
                                      onUploadProof: b.canSubmitProof
                                          ? () => Navigator.push<void>(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      UploadProofScreen(
                                                          bill: b),
                                                ),
                                              )
                                          : null,
                                    ),
                                ],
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
                            return const Center(
                                child: CircularProgressIndicator());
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
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 32, color: kTextSecondary),
                  const SizedBox(height: 12),
                  Text(text,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(color: kTextSecondary, height: 1.4)),
                ],
              ),
            ),
          ),
        ),
      );
}

class _PaymentHistoryError extends StatelessWidget {
  final VoidCallback? onRetry;
  const _PaymentHistoryError({this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AppCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.receipt_long_outlined,
                      size: 32, color: kError),
                  const SizedBox(height: 12),
                  const Text('Payment history is temporarily unavailable',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text(
                    'Your bills could not be loaded. Your payment records have not been changed.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kTextSecondary, height: 1.4),
                  ),
                  if (onRetry != null) ...[
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}
