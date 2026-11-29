import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models.dart';
import '../core/input_validation.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class UploadProofScreen extends StatefulWidget {
  final Bill bill;
  const UploadProofScreen({super.key, required this.bill});
  @override
  State<UploadProofScreen> createState() => _UploadProofScreenState();
}

class _UploadProofScreenState extends State<UploadProofScreen> {
  Uint8List? _bytes;
  String? _uploadedProofUrl;
  bool _busy = false;
  bool _picking = false;
  String? _error;
  late final TextEditingController _amount;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(
      text: widget.bill.outstandingBalance.toStringAsFixed(2),
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    if (_picking || _busy) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await ImagePicker()
          .pickImage(source: source, maxWidth: 1600, imageQuality: 80);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _uploadedProofUrl = null;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        final sourceName = source == ImageSource.camera ? 'camera' : 'gallery';
        setState(() => _error =
            'Could not open the $sourceName. Check permission and try again.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || _picking) return;
    if (_bytes == null) {
      setState(() => _error = 'Please add a screenshot of your GCash payment.');
      return;
    }
    final amount = InputValidation.positiveMoneyAmount(_amount.text);
    if (amount == null || amount > widget.bill.outstandingBalance) {
      setState(() => _error =
          'Enter a valid amount no greater than the outstanding balance.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final cachedUrl = _uploadedProofUrl;
      await Db.validatePaymentProof(
        widget.bill.id,
        amount,
      );
      final proofUrl = cachedUrl ??
          await CloudinaryService.uploadImage(_bytes!,
              folder: 'dormease/proofs');
      if (cachedUrl == null && mounted) {
        setState(() => _uploadedProofUrl = proofUrl);
      }
      await Db.uploadProof(widget.bill.id, proofUrl, amount);
      if (!mounted) return;
      Navigator.pop(context);
      toast(
          context, 'Proof submitted. The front desk will verify your payment.');
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(() => _error = switch (e.code) {
              'unauthenticated' =>
                'Your session expired. Sign in again and retry.',
              'permission-denied' =>
                'This account cannot submit proof for this bill. Contact the dorm Admin.',
              'not-found' =>
                'This bill is no longer available. Refresh your bill history.',
              'already-exists' =>
                'A proof for this bill is already awaiting Admin review.',
              'failed-precondition' =>
                e.message ?? 'The bill balance changed. Refresh and try again.',
              _ => 'Could not submit payment proof. Please try again.',
            });
      }
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'permission-denied'
            ? 'This account cannot access payment proof for this bill. Refresh your bill history or contact the dorm Admin.'
            : 'Upload failed. Please try again.');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().contains('not configured')
            ? 'Cloudinary is not set up yet. Ask the developer to edit lib/core/config.dart.'
            : 'Upload failed. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Proof of Payment')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppCard(
                child: LayoutBuilder(builder: (context, constraints) {
                  final details = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Rent amount',
                          style:
                              TextStyle(fontSize: 12, color: Colors.black54)),
                      Text(money(b.amount),
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.w700)),
                      Text('Due ${fmtDate(b.dueDate)}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                      Text('Late fee: ${money(b.lateFee)}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                      Text('Rent remaining: ${money(b.rentOutstanding)}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                      Text(
                          'Late fees remaining: ${money(b.lateFeeOutstanding)}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black54)),
                      Text('Outstanding: ${money(b.outstandingBalance)}',
                          style: const TextStyle(
                              fontSize: 14,
                              color: kMaroonDark,
                              fontWeight: FontWeight.w700)),
                    ],
                  );
                  if (constraints.maxWidth < 390) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        details,
                        const SizedBox(height: 12),
                        StatePill(b.state)
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: details),
                      const SizedBox(width: 10),
                      StatePill(b.state),
                    ],
                  );
                }),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Amount paid (PHP)',
                  helperText:
                      'A partial payment is allowed. The Admin will verify this amount.',
                  prefixText: '₱ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              const Text('Screenshot showing the payment you are submitting',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              AppCard(
                child: Column(
                  children: [
                    if (_bytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(_bytes!,
                            height: 260, fit: BoxFit.contain),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 36),
                        child: Icon(Icons.receipt_long_outlined,
                            size: 48, color: Colors.black26),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _picking || _busy
                                ? null
                                : () => _pick(ImageSource.camera),
                            icon: const Icon(Icons.photo_camera_outlined,
                                size: 18),
                            label: const Text('Camera'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _picking || _busy
                                ? null
                                : () => _pick(ImageSource.gallery),
                            icon: const Icon(Icons.image_outlined, size: 18),
                            label: const Text('Gallery'),
                          ),
                        ),
                      ],
                    ),
                    if (_picking) ...[
                      const SizedBox(height: 10),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: kErrorSurface,
                    borderRadius: BorderRadius.circular(DmRadius.control),
                    border: Border.all(color: kError.withValues(alpha: .18)),
                  ),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline,
                            size: 18, color: kError),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(_error!,
                                style: const TextStyle(
                                    color: kError, height: 1.35))),
                      ]),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy || _picking ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('Send proof'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
