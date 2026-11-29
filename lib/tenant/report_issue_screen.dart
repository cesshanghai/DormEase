import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models.dart';
import '../core/services/classifier.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'tenant_utils.dart';

class ReportIssueScreen extends StatefulWidget {
  final Tenant tenant;
  const ReportIssueScreen({super.key, required this.tenant});
  @override
  State<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

class _ReportIssueScreenState extends State<ReportIssueScreen> {
  final _desc = TextEditingController();
  Uint8List? _bytes;
  String? _category;
  String? _suggested;
  bool _manual = false; // true once the resident picks a category herself
  bool _busy = false;
  bool _picking = false;
  String? _error;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _desc.dispose();
    super.dispose();
  }

  void _onDescription(String text) {
    if (_manual) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted) return;
      final c = text.trim().length < 10 ? null : detectCategory(text);
      setState(() {
        _category = c;
        _suggested = c;
      });
    });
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
      setState(() => _bytes = bytes);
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
      return setState(() => _error = 'Please add a photo of the issue.');
    }
    if (_desc.text.trim().isEmpty) {
      return setState(() => _error = 'Please describe the issue.');
    }
    if (_category == null) {
      return setState(() => _error = 'Please choose a category.');
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    // Tracks which step is running so the error message tells us where it failed.
    String step = 'upload';
    try {
      final photoUrl = await CloudinaryService.uploadImage(_bytes!,
          folder: 'dormease/issues');
      debugPrint('UPLOAD OK: $photoUrl');

      step = 'save';
      final ticket = await Db.submitMaintenance(
        tenant: widget.tenant,
        category: _category!,
        aiSuggested: _suggested,
        description: _desc.text.trim(),
        photoUrl: photoUrl,
      );
      debugPrint('SAVE OK: ticket=$ticket');

      if (!mounted) return;
      await infoDialog(context, 'Report submitted!',
          'Ticket number: $ticket\nYour dorm admin will review it and update you on the progress.');
      if (mounted) Navigator.pop(context);
    } catch (e, st) {
      debugPrint('SUBMIT ERROR (step: $step): $e');
      debugPrintStack(stackTrace: st);
      if (mounted) {
        setState(() {
          _error = step == 'upload'
              ? 'The photo could not be uploaded. Check your connection and try again.'
              : 'Your report could not be saved. Please try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report an Issue')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: kMaroon, borderRadius: BorderRadius.circular(14)),
                child: Row(
                  children: [
                    const Icon(Icons.meeting_room_outlined,
                        color: Colors.white),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Reporting issue for ${roomLabel(widget.tenant.roomNumber)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SectionTitle('1. Photo of the issue'),
              AppCard(
                child: Column(
                  children: [
                    if (_bytes != null)
                      ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(_bytes!,
                              height: 200, fit: BoxFit.contain))
                    else
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Icon(Icons.photo_camera_outlined,
                            size: 44, color: Colors.black26),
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
              const SectionTitle('2. Describe the problem'),
              TextField(
                controller: _desc,
                maxLines: 3,
                maxLength: 300,
                onChanged: _onDescription,
                decoration: const InputDecoration(
                  hintText:
                      'e.g. The bathroom faucet is continuously dripping.',
                ),
              ),
              Row(
                children: [
                  const Text('What does this look like?',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const Spacer(),
                  if (_suggested != null && _category == _suggested && !_manual)
                    const Pill('Auto-detected',
                        bg: Color(0xFFFFE4E6), fg: kMaroon),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in maintenanceCategories)
                    ChoiceChip(
                      label: Text(c),
                      selected: _category == c,
                      selectedColor: kMaroon,
                      labelStyle: TextStyle(
                          color:
                              _category == c ? Colors.white : Colors.black87),
                      checkmarkColor: Colors.white,
                      onSelected: (_) => setState(() {
                        _manual = true;
                        _category = c;
                        _error = null;
                      }),
                    ),
                ],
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
                    : const Text('Submit Report'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
