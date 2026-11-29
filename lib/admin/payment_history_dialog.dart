import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class PaymentHistoryDialog extends StatefulWidget {
  final String tenantName;
  final Future<List<Map<String, dynamic>>> Function() loadHistory;
  final void Function(Object error)? onReadError;

  const PaymentHistoryDialog({
    super.key,
    required this.tenantName,
    required this.loadHistory,
    this.onReadError,
  });

  @override
  State<PaymentHistoryDialog> createState() => _PaymentHistoryDialogState();
}

class _PaymentHistoryDialogState extends State<PaymentHistoryDialog> {
  List<Map<String, dynamic>>? _payments;
  String? _errorCode;
  bool _loading = true;
  bool _requestInFlight = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    if (_payments != null || _errorCode != null) {
      setState(() {
        _loading = true;
        _errorCode = null;
      });
    }
    try {
      final result = await widget.loadHistory();
      if (!mounted) return;
      setState(() {
        _payments = result;
        _errorCode = null;
      });
    } catch (error) {
      widget.onReadError?.call(error);
      if (!mounted) return;
      setState(() {
        _payments = null;
        _errorCode = error is FirebaseException ? error.code : null;
      });
    } finally {
      _requestInFlight = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = min(520.0, screen.width * .88);
    final contentHeight = _payments?.isNotEmpty == true
        ? min(380.0, screen.height * .55)
        : min(180.0, screen.height * .28);

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Payment history · ${widget.tenantName}',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              SizedBox(
                height: contentHeight,
                child: _content(),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(height: 12),
            Text('Loading payment history...'),
          ],
        ),
      );
    }
    if (_errorCode != null || _payments == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.receipt_long_outlined,
                size: 34, color: Colors.black38),
            const SizedBox(height: 8),
            Text(
              _errorCode == null
                  ? 'Could not load itemized payment records. Please retry.'
                  : 'Could not load itemized payment records (${_errorCode!}). Please retry.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: kMaroon),
              onPressed: _requestInFlight ? null : _load,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (_payments!.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_outlined, size: 38, color: Colors.black38),
            SizedBox(height: 10),
            Text('No itemized transactions',
                style: TextStyle(fontWeight: FontWeight.w700)),
            SizedBox(height: 5),
            Text(
              'This bill has no payment entries recorded. Its bill and balance details remain available in Payments.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black54, height: 1.35),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _payments!.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) {
        final payment = _payments![index];
        final paidAt = parseFirestoreDate(payment['paymentDate']);
        final amount = firestoreNumber(payment['amount']);
        final rent = firestoreNumber(payment['rentAmount']);
        final fee = firestoreNumber(payment['lateFeeAmount']);
        final notes = firestoreOptionalString(payment['notes']);
        final method = firestoreString(payment['method'], fallback: 'Payment');
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 6),
          leading: const CircleAvatar(
            backgroundColor: Color(0xFFE8F8F0),
            child: Icon(Icons.check_rounded, color: Color(0xFF059669)),
          ),
          title: Text('${money(amount)} · $method',
              style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            '${paidAt == null ? 'Date unavailable' : fmtDate(paidAt)}\n'
            'Rent: ${money(rent)} · Late fee: ${money(fee)}'
            '${notes?.trim().isNotEmpty == true ? '\n$notes' : ''}',
          ),
          isThreeLine: true,
        );
      },
    );
  }
}
