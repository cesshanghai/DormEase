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
  final bool showDetails;
  const BillTile({
    super.key,
    required this.bill,
    this.onUploadProof,
    this.showDetails = false,
  });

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
            if (showDetails &&
                b.proofUrl != null &&
                _isSafeImageUrl(b.proofUrl)) ...[
              const SizedBox(height: 10),
              _EvidencePreview(
                label: 'Submitted payment proof',
                date: b.proofSubmittedAt,
                imageUrl: b.proofUrl!,
              ),
            ] else if (showDetails && b.hasProof) ...[
              const SizedBox(height: 8),
              const Text(
                'Payment proof was submitted, but its image is unavailable.',
                style: TextStyle(fontSize: 12, color: kTextSecondary),
              ),
            ],
            if (showDetails)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => _showPaymentDetails(context, b),
                  icon: const Icon(Icons.receipt_long_outlined, size: 17),
                  label: const Text('View bill details'),
                ),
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
                                      showDetails: true,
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
                                    'No reports yet. Tap Report below to report an issue.');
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
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Colors.black87)),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _MetaLabel(
                    icon: Icons.confirmation_number_outlined, text: m.ticket),
                _MetaLabel(
                  icon: Icons.meeting_room_outlined,
                  text: 'Room ${m.roomNumber}',
                ),
                if (m.createdAt != null)
                  _MetaLabel(
                    icon: Icons.schedule_outlined,
                    text: 'Reported ${fmtDate(m.createdAt!)}',
                  ),
              ],
            ),
            if (m.photoUrl != null && _isSafeImageUrl(m.photoUrl)) ...[
              const SizedBox(height: 10),
              _EvidencePreview(
                label: 'Your submitted photo',
                imageUrl: m.photoUrl!,
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _showReportDetails(context, m),
                icon: const Icon(Icons.visibility_outlined, size: 17),
                label: const Text('View report details'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaLabel extends StatelessWidget {
  final IconData icon;
  final String text;
  const _MetaLabel({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: kTextSecondary),
          const SizedBox(width: 4),
          Text(text,
              style: const TextStyle(fontSize: 12, color: kTextSecondary)),
        ],
      );
}

class _EvidencePreview extends StatelessWidget {
  final String label;
  final String imageUrl;
  final DateTime? date;
  const _EvidencePreview({
    required this.label,
    required this.imageUrl,
    this.date,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showEvidenceImage(context, imageUrl, label),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 88,
                height: 64,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, progress) =>
                      progress == null
                          ? child
                          : const ColoredBox(
                              color: kBrandTint,
                              child: Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2),
                                ),
                              ),
                            ),
                  errorBuilder: (_, __, ___) => const ColoredBox(
                    color: kBrandTint,
                    child: Icon(Icons.broken_image_outlined, color: kMaroon),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  if (date != null) ...[
                    const SizedBox(height: 2),
                    Text('Uploaded ${fmtDate(date!)}',
                        style: const TextStyle(
                            fontSize: 11, color: kTextSecondary)),
                  ],
                  const SizedBox(height: 2),
                  const Text('Tap to view full image',
                      style: TextStyle(fontSize: 11, color: kMaroon)),
                ],
              ),
            ),
          ],
        ),
      );
}

bool _isSafeImageUrl(String? value) {
  if (value == null || value.trim().isEmpty) return false;
  final uri = Uri.tryParse(value.trim());
  return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
}

void _showEvidenceImage(BuildContext context, String url, String title) {
  showDialog<void>(
    context: context,
    builder: (context) {
      final size = MediaQuery.sizeOf(context);
      return Dialog(
        child: SizedBox(
          width: size.width < 768 ? size.width - 48 : 720,
          height: size.height * .78,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      tooltip: 'Close image',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: InteractiveViewer(
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Center(
                      child: Text('This uploaded image is unavailable.'),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
    },
  );
}

void _showPaymentDetails(BuildContext context, Bill bill) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${fmtMonth(bill.dueDate)} bill details'),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              StatePill(bill.state),
              const SizedBox(height: 12),
              _DetailLine('Rent amount', money(bill.amount)),
              _DetailLine('Rent paid', money(bill.rentPaid)),
              _DetailLine('Rent remaining', money(bill.rentOutstanding)),
              _DetailLine('Late fee', money(bill.lateFee)),
              _DetailLine('Late fee paid', money(bill.lateFeePaid)),
              _DetailLine(
                  'Late fee remaining', money(bill.lateFeeOutstanding)),
              _DetailLine('Total outstanding', money(bill.outstandingBalance)),
              _DetailLine('Due date', fmtDate(bill.dueDate)),
              if (bill.periodStart?.trim().isNotEmpty == true ||
                  bill.periodEnd?.trim().isNotEmpty == true)
                _DetailLine(
                  'Billing period',
                  '${bill.periodStart ?? '—'} – ${bill.periodEnd ?? '—'}',
                ),
              if (bill.paymentDate != null)
                _DetailLine('Payment recorded', fmtDate(bill.paymentDate!)),
              if (bill.paymentMethod?.trim().isNotEmpty == true)
                _DetailLine('Payment method', bill.paymentMethod!.trim()),
              if (bill.proofSubmittedAt != null)
                _DetailLine(
                    'Proof submitted', fmtDate(bill.proofSubmittedAt!)),
              if (bill.proofAmount != null)
                _DetailLine('Submitted amount', money(bill.proofAmount!)),
              if (bill.rejectionReason?.trim().isNotEmpty == true)
                _DetailLine('Admin feedback', bill.rejectionReason!.trim()),
              if (bill.cancellationReason?.trim().isNotEmpty == true)
                _DetailLine('Cancellation reason',
                    bill.cancellationReason!.trim()),
              if (bill.proofUrl != null && _isSafeImageUrl(bill.proofUrl)) ...[
                const SizedBox(height: 12),
                _EvidencePreview(
                  label: 'Submitted payment proof',
                  date: bill.proofSubmittedAt,
                  imageUrl: bill.proofUrl!,
                ),
              ] else if (bill.hasProof) ...[
                const SizedBox(height: 8),
                const Text('The uploaded proof image is unavailable.',
                    style: TextStyle(color: kTextSecondary)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    ),
  );
}

void _showReportDetails(BuildContext context, Maintenance report) {
  final m = report;
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${m.category} report'),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Ticket ${m.ticket}',
                  style: const TextStyle(
                      color: kTextSecondary, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              _DetailLine('Status', m.statusLabel),
              _DetailLine('Room', m.roomNumber),
              if (m.createdAt != null)
                _DetailLine('Reported', fmtDate(m.createdAt!)),
              if (m.assignedName?.trim().isNotEmpty == true)
                _DetailLine('Assigned staff', m.assignedName!.trim()),
              const SizedBox(height: 10),
              const Text('Description',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(m.description.trim().isEmpty
                  ? 'No description was provided.'
                  : m.description.trim()),
              if (m.adminFeedback?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 12),
                _DetailLine('Admin feedback', m.adminFeedback!.trim()),
              ],
              if (m.completionNotes?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 8),
                _DetailLine('Work update', m.completionNotes!.trim()),
              ],
              if (m.assignedAt != null)
                _DetailLine('Staff assigned', fmtDate(m.assignedAt!)),
              if (m.workStartedAt != null)
                _DetailLine('Work started', fmtDate(m.workStartedAt!)),
              if (m.completionSubmittedAt != null)
                _DetailLine(
                    'Work submitted', fmtDate(m.completionSubmittedAt!)),
              if (m.reviewedAt != null)
                _DetailLine('Admin reviewed', fmtDate(m.reviewedAt!)),
              if (m.resolvedAt != null)
                _DetailLine('Resolved', fmtDate(m.resolvedAt!)),
              if (m.photoUrl != null && _isSafeImageUrl(m.photoUrl)) ...[
                const SizedBox(height: 14),
                _EvidencePreview(
                    label: 'Your submitted photo', imageUrl: m.photoUrl!),
              ],
              if (m.completionPhotoUrl != null &&
                  _isSafeImageUrl(m.completionPhotoUrl)) ...[
                const SizedBox(height: 10),
                _EvidencePreview(
                    label: 'Completion photo',
                    imageUrl: m.completionPhotoUrl!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    ),
  );
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;
  const _DetailLine(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: RichText(
          text: TextSpan(
            style: DefaultTextStyle.of(context).style,
            children: [
              TextSpan(
                text: '$label: ',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              TextSpan(text: value),
            ],
          ),
        ),
      );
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
