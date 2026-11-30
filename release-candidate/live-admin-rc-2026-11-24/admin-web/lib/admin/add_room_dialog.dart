import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/room_bed_integrity.dart';

const _kBorder = Color(0xFFE5E5E5);
const _kFocus = Color(0xFF862846);
const _kBtnA = Color(0xFFB83A5E);
const _kBtnB = Color(0xFF86173A);

class RoomFormResult {
  final String roomNumber;
  final int capacity;
  final double monthlyRate;
  final String status;
  const RoomFormResult({
    required this.roomNumber,
    required this.capacity,
    required this.monthlyRate,
    required this.status,
  });
}

/// Shows the "Add Room" dialog, or "Edit Room" when [room] is given.
/// Returns null if the admin cancels.
/// [existingNumbers] = room numbers already used (lowercase), to block duplicates
/// (leave the room being edited out of this set).
/// [minCapacity] = fewest beds allowed (the number of tenants already in the room).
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
    super.dispose();
  }

  void _submit() {
    final number = _number.text.trim();
    final capacity = int.tryParse(_capacity.text.trim());
    final rate = double.tryParse(_rate.text.trim());

    setState(() {
      _numberError = number.isEmpty
          ? 'Room number is required.'
          : widget.existingNumbers.contains(number.toLowerCase())
              ? 'This room number already exists.'
              : null;
      final minBeds = widget.minCapacity < 1 ? 1 : widget.minCapacity;
      _capacityError = (capacity == null || capacity < 1)
          ? 'Enter at least 1 bed.'
          : capacity < minBeds
              ? 'This room has $minBeds active, pending, or temporarily-away assignment(s). Reassign them first.'
              : widget.reservedBedLabels
                      .any((bed) => canonicalBedLabel(capacity, bed) == null)
                  ? 'This capacity would remove a reserved bed label. Reassign that bed first.'
                  : null;
      _rateError =
          (rate == null || rate < 0) ? 'Enter the monthly rate.' : null;
      _statusError = _status == null ? 'Choose a room status.' : null;
    });
    if (_numberError != null ||
        _capacityError != null ||
        _rateError != null ||
        _statusError != null) {
      return;
    }

    Navigator.pop(
      context,
      RoomFormResult(
          roomNumber: number,
          capacity: capacity!,
          monthlyRate: rate!,
          status: _status!),
    );
  }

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
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 448),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 24),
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
              _label('Bed Capacity'),
              TextField(
                controller: _capacity,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: _deco(error: _capacityError),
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
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.black54,
                          side: const BorderSide(color: _kBorder),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Cancel',
                            style: TextStyle(fontWeight: FontWeight.w500)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 44,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient:
                              const LinearGradient(colors: [_kBtnA, _kBtnB]),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ElevatedButton(
                          onPressed: _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(_editing ? 'Save Changes' : 'Add Room',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
