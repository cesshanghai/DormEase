import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/widgets.dart';

class UploadProofScreen extends StatefulWidget {
  final Bill bill;
  const UploadProofScreen({super.key, required this.bill});
  @override
  State<UploadProofScreen> createState() => _UploadProofScreenState();
}

class _UploadProofScreenState extends State<UploadProofScreen> {
  Uint8List? _bytes;
  bool _busy = false;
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
    final file = await ImagePicker()
        .pickImage(source: source, maxWidth: 1600, imageQuality: 80);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    setState(() {
      _bytes = bytes;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_bytes == null) {
      setState(() => _error = 'Please add a screenshot of your GCash payment.');
      return;
    }
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        amount > widget.bill.outstandingBalance) {
      setState(() => _error =
          'Enter a valid amount no greater than the outstanding balance.');
      return;
    }
    if (amount * 100 != (amount * 100).roundToDouble()) {
      setState(() => _error = 'Enter no more than two decimal places.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final url = await CloudinaryService.uploadImage(_bytes!,
          folder: 'dormease/proofs');
      await Db.uploadProof(widget.bill.id, url, amount);
      if (!mounted) return;
      Navigator.pop(context);
      toast(
          context, 'Proof submitted. The front desk will verify your payment.');
    } on FirebaseException catch (e) {
      setState(() => _error = e.code == 'permission-denied'
          ? 'Walang kailangang bayaran ngayon.'
          : 'Upload failed. Please try again.');
    } catch (e) {
      setState(() => _error = e.toString().contains('not configured')
          ? 'Cloudinary is not set up yet. Ask the developer to edit lib/core/config.dart.'
          : 'Upload failed. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Proof of Payment')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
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
                              fontSize: 13, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                StatePill(b.state),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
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
                    child:
                        Image.memory(_bytes!, height: 260, fit: BoxFit.contain),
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
                        onPressed: () => _pick(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined, size: 18),
                        label: const Text('Camera'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pick(ImageSource.gallery),
                        icon: const Icon(Icons.image_outlined, size: 18),
                        label: const Text('Gallery'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _busy ? null : _submit,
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
    );
  }
}
