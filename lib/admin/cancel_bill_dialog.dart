import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/widgets.dart';

class CancelBillDialog extends StatefulWidget {
  final Bill bill;
  final Future<({bool cancelled, bool alreadyCancelled})> Function(
      String reason) onSubmit;

  const CancelBillDialog({
    super.key,
    required this.bill,
    required this.onSubmit,
  });

  @override
  State<CancelBillDialog> createState() => _CancelBillDialogState();
}

class _CancelBillDialogState extends State<CancelBillDialog> {
  final _reason = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason.text.trim();
    if (_submitting || reason.isEmpty) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await widget.onSubmit(reason);
      if (mounted) Navigator.pop(context, result);
    } on TimeoutException {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error =
              'The request timed out. Verify the bill status before retrying; cancellation may have completed.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = error is FirebaseFunctionsException &&
                  (error.code == 'failed-precondition' ||
                      error.code == 'not-found' ||
                      error.code == 'permission-denied')
              ? (error.message ?? 'This bill could not be cancelled.')
              : 'Could not cancel this bill. Check the bill status and retry.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_submitting,
        child: Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFE4E6),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.block_outlined,
                            color: Color(0xFF9A3412)),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text('Cancel bill?',
                            style: TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${widget.bill.tenantName} · ${money(widget.bill.amount)} · due ${fmtDate(widget.bill.dueDate)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The bill remains in history as Cancelled, with your reason and Admin audit details. It will not be regenerated for this billing period. Future periods remain eligible. Bills with payment activity, a receipt, or submitted proof cannot be cancelled.',
                    style: TextStyle(height: 1.4, color: Color(0xFF4B5563)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _reason,
                    maxLength: 500,
                    maxLines: 2,
                    enabled: !_submitting,
                    decoration: const InputDecoration(
                      labelText: 'Cancellation reason',
                      hintText: 'Explain why this bill is being cancelled',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 4),
                    Text(_error!,
                        key: const ValueKey('cancel-bill-error'),
                        style: const TextStyle(color: Color(0xFFB91C1C))),
                  ],
                  const SizedBox(height: 18),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: _submitting
                            ? null
                            : () => Navigator.pop<
                                ({
                                  bool cancelled,
                                  bool alreadyCancelled,
                                })?>(context),
                        child: const Text('Cancel'),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _reason,
                        builder: (context, value, _) {
                          final canSubmit =
                              !_submitting && value.text.trim().isNotEmpty;
                          return FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF9A3412)),
                            onPressed: canSubmit ? _submit : null,
                            icon: _submitting
                                ? const SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.block_outlined, size: 17),
                            label: Text(
                                _submitting ? 'Cancelling...' : 'Cancel bill'),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
