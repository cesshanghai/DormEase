import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/services/cloudinary_service.dart';
import '../core/models.dart';
import '../core/room_bed_integrity.dart';

const _kBorder = Color(0xFFE5E5E5);
const _kFocus = Color(0xFFB82435);
const _kBtnA = Color(0xFFD74A53);
const _kBtnB = Color(0xFF821D2A);

class RoomFormResult {
  final String roomNumber;
  final int capacity;
  final double monthlyRate;
  final String status;
  final String description;
  final List<String> amenities, galleryImageUrls;
  final String? coverImageUrl;
  const RoomFormResult({
    required this.roomNumber,
    required this.capacity,
    required this.monthlyRate,
    required this.status,
    required this.description,
    required this.amenities,
    required this.coverImageUrl,
    required this.galleryImageUrls,
  });
}

/// Shows the "Add Room" dialog, or "Edit Room" when [room] is given.
/// Returns null if the admin cancels.
/// [existingNumbers] = room numbers already used (lowercase), to block duplicates
/// (leave the room being edited out of this set).
/// [minCapacity] = fewest bedspaces protected by existing assignments.
Future<RoomFormResult?> showRoomDialog(BuildContext context,
    {required Set<String> existingNumbers,
    Room? room,
    int minCapacity = 1,
    List<String> reservedBedLabels = const []}) {
  return showDialog<RoomFormResult>(
    context: context,
    builder: (_) => _RoomDialog(
      existingNumbers: existingNumbers,
      room: room,
      minCapacity: minCapacity,
      reservedBedLabels: reservedBedLabels,
    ),
  );
}

Future<RoomFormResult?> showAddRoomDialog(BuildContext context,
        {required Set<String> existingNumbers}) =>
    showRoomDialog(context, existingNumbers: existingNumbers);

class _RoomDialog extends StatefulWidget {
  final Set<String> existingNumbers;
  final Room? room;
  final int minCapacity;
  final List<String> reservedBedLabels;
  const _RoomDialog(
      {required this.existingNumbers,
      this.room,
      this.minCapacity = 1,
      this.reservedBedLabels = const []});

  @override
  State<_RoomDialog> createState() => _RoomDialogState();
}

class _RoomDialogState extends State<_RoomDialog> {
  late final _number =
      TextEditingController(text: widget.room?.roomNumber ?? '');
  late final _capacity =
      TextEditingController(text: '${widget.room?.capacity ?? 2}');
  late final _rate = TextEditingController(
      text: widget.room == null ? '' : _fmtRate(widget.room!.monthlyRate));
  late final _description =
      TextEditingController(text: widget.room?.description ?? '');
  late final _amenities = TextEditingController(
      text: (widget.room?.amenities ?? const <String>[]).join('\n'));
  late final List<String> _gallery =
      List<String>.from(widget.room?.galleryImageUrls ?? const <String>[]);
  late String? _cover = widget.room?.coverImageUrl;
  bool _uploadingPhoto = false;
  String? _publicInfoError;
  // "Occupied" is worked out from the tenants, so only these two can be chosen.
  late String? _status = widget.room == null
      ? 'available'
      : (widget.room!.status == 'available' ||
              widget.room!.status == 'maintenance'
          ? widget.room!.status
          : null);

  bool get _editing => widget.room != null;

  static String _fmtRate(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  String? _numberError, _capacityError, _rateError, _statusError;

  @override
  void dispose() {
    _number.dispose();
    _capacity.dispose();
    _rate.dispose();
    _description.dispose();
    _amenities.dispose();
    super.dispose();
  }

  void _submit() {
    if (_uploadingPhoto) return;
    final number = _number.text.trim();
    final capacity = int.tryParse(_capacity.text.trim());
    final rate = double.tryParse(_rate.text.trim());
    final amenities = _amenities.text
        .split('\n')
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false);

    setState(() {
      _publicInfoError = _editing &&
              (amenities.length > 12 ||
                  amenities.any((item) => item.length > 60))
          ? 'Use up to 12 amenities, with no more than 60 characters each.'
          : null;
      _numberError = number.isEmpty
          ? 'Room number is required.'
          : widget.existingNumbers.contains(number.toLowerCase())
              ? 'This room number already exists.'
              : null;
      final minBeds = widget.minCapacity < 1 ? 1 : widget.minCapacity;
      final capacityChanged = capacity != widget.room?.capacity;
      if (capacity == null || capacity < 1) {
        _capacityError = 'Enter at least 1 individual bedspace.';
      } else if (capacity.isOdd && (widget.room == null || capacityChanged)) {
        _capacityError =
            'Standard double-deck rooms need an even capacity so every bunk has Upper and Lower positions.';
      } else if (capacity < minBeds) {
        _capacityError =
            'This room has $minBeds protected bedspace assignment(s). Reassign them first.';
      } else if (widget.reservedBedLabels
          .any((bed) => canonicalBedLabel(capacity, bed) == null)) {
        _capacityError =
            'This capacity would remove a reserved bed label. Reassign that bed first.';
      } else {
        _capacityError = null;
      }
      _rateError =
          (rate == null || rate < 0) ? 'Enter the monthly rate.' : null;
      _statusError = _status == null ? 'Choose a room status.' : null;
    });
    if (_numberError != null ||
        _capacityError != null ||
        _rateError != null ||
        _statusError != null ||
        _publicInfoError != null) {
      return;
    }

    Navigator.pop(
      context,
      RoomFormResult(
        roomNumber: number,
        capacity: capacity!,
        monthlyRate: rate!,
        status: _status!,
        // Public room details are stored with the room and updated through
        // the same Admin-authorized manageRoom callable.
        description: _description.text.trim(),
        amenities: amenities,
        coverImageUrl: _cover,
        galleryImageUrls: List.unmodifiable(_gallery),
      ),
    );
  }

  Future<void> _addPhoto() async {
    if (_uploadingPhoto || _gallery.length >= 8) return;
    setState(() => _uploadingPhoto = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 82,
        maxWidth: 1800,
      );
      if (file == null || !mounted) return;
      final url = await CloudinaryService.uploadImage(
        await file.readAsBytes(),
        folder: 'dormease/rooms',
        filename: file.name,
      );
      if (!mounted) return;
      setState(() {
        if (!_gallery.contains(url)) _gallery.add(url);
        _cover ??= url;
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not upload room photo: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  void _removePhoto(String url) => setState(() {
        _gallery.remove(url);
        if (_cover == url) _cover = _gallery.firstOrNull;
      });

  InputDecoration _deco({String? hint, String? error}) {
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Colors.black38),
      errorText: error,
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: b(_kBorder),
      enabledBorder: b(_kBorder),
      focusedBorder: b(_kFocus, 1.6),
      errorBorder: b(Colors.red),
      focusedErrorBorder: b(Colors.red, 1.6),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: Color(0xFF1A1A1A))),
      );

  @override
  Widget build(BuildContext context) {
    // The dialog itself is capped at 448px, leaving less width for its form
    // actions than the viewport suggests. Stack actions on tablet/narrow web
    // widths too, and let the existing scroll view handle short viewports.
    final compact = MediaQuery.sizeOf(context).width < 560 ||
        MediaQuery.textScalerOf(context).scale(14) > 16;
    final cancelButton = SizedBox(
      height: 44,
      child: OutlinedButton(
        onPressed: () => Navigator.pop(context),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.black54,
          side: const BorderSide(color: _kBorder),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child:
            const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w500)),
      ),
    );
    final saveButton = SizedBox(
      height: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [_kBtnA, _kBtnB]),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ElevatedButton(
          onPressed: _uploadingPhoto ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            foregroundColor: Colors.white,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(_editing ? 'Save Changes' : 'Add Room',
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ),
    );
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 20,
        vertical: 20,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 448),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            compact ? 18 : 28,
            28,
            compact ? 18 : 28,
            24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_editing ? 'Edit Room' : 'Add Room',
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1A1A1A))),
              const SizedBox(height: 6),
              Text(
                  _editing
                      ? 'Update the details of room ${widget.room!.roomNumber}.'
                      : 'Register a new room to the dormitory inventory.',
                  style: const TextStyle(color: Colors.black54, fontSize: 14)),
              const SizedBox(height: 22),
              _label('Room Number'),
              TextField(
                controller: _number,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: _deco(hint: 'e.g. R-101', error: _numberError),
              ),
              const SizedBox(height: 16),
              _label('Individual Bedspaces'),
              TextField(
                controller: _capacity,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: _deco(
                  hint: '6 spaces = 3 bunks (upper + lower)',
                  error: _capacityError,
                ),
              ),
              const SizedBox(height: 16),
              _label('Monthly Rate (₱)'),
              TextField(
                controller: _rate,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))
                ],
                onSubmitted: (_) => _submit(),
                decoration: _deco(hint: '1500', error: _rateError),
              ),
              const SizedBox(height: 16),
              _label('Status'),
              DropdownButtonFormField<String>(
                initialValue: _status,
                isExpanded: true,
                hint: const Text('Select a status'),
                decoration: _deco(error: _statusError),
                borderRadius: BorderRadius.circular(10),
                items: const [
                  DropdownMenuItem(
                      value: 'available', child: Text('Available')),
                  DropdownMenuItem(
                      value: 'maintenance', child: Text('Maintenance')),
                ],
                onChanged: (v) => setState(() {
                  _status = v;
                  _statusError = null;
                }),
              ),
              if (_editing) ...[
                const SizedBox(height: 20),
                _label('Public room description'),
                TextField(
                  controller: _description,
                  maxLines: 3,
                  maxLength: 2000,
                  decoration: _deco(hint: 'Describe the room for applicants.'),
                ),
                const SizedBox(height: 10),
                _label('Amenities (one per line)'),
                TextField(
                  controller: _amenities,
                  maxLines: 3,
                  decoration: _deco(hint: 'Wi-Fi\nStudy desk\nCloset'),
                ),
                if (_publicInfoError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_publicInfoError!,
                        style:
                            const TextStyle(color: Colors.red, fontSize: 12)),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: _label('Room photos (up to 8)')),
                    TextButton.icon(
                      onPressed: _uploadingPhoto ? null : _addPhoto,
                      icon: _uploadingPhoto
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.add_photo_alternate_outlined),
                      label: Text(_uploadingPhoto ? 'Uploading' : 'Add photo'),
                    ),
                  ],
                ),
                if (_gallery.isEmpty)
                  const Text(
                      'No room photos yet. A neutral placeholder is shown publicly.',
                      style: TextStyle(color: Colors.black54, fontSize: 12))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final url in _gallery)
                        SizedBox(
                          width: 112,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                onTap: () => setState(() => _cover = url),
                                child: AspectRatio(
                                  aspectRatio: 1.2,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.network(url,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const ColoredBox(
                                                  color: Color(0xFFF1F1F1),
                                                  child: Icon(Icons
                                                      .broken_image_outlined))),
                                      if (_cover == url)
                                        const Align(
                                          alignment: Alignment.topLeft,
                                          child: Padding(
                                            padding: EdgeInsets.all(4),
                                            child: Chip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text('Cover'),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => _removePhoto(url),
                                child: const Text('Remove'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                const Text(
                    'Removing a photo removes it from this room; the hosted image may remain in Cloudinary.',
                    style: TextStyle(color: Colors.black45, fontSize: 11)),
              ],
              const SizedBox(height: 24),
              if (compact)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    cancelButton,
                    const SizedBox(height: 8),
                    saveButton,
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(child: cancelButton),
                    const SizedBox(width: 12),
                    Expanded(child: saveButton),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
