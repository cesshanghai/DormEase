import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/input_validation.dart';
import '../core/public_room.dart';
import '../core/services/db.dart';
import '../core/services/psgc_service.dart';
import '../core/theme.dart';
import '../tenant/dorm_rules.dart';
import 'guest_application_validation.dart';
import 'guest_submission_id.dart';

class GuestApplicationScreen extends StatefulWidget {
  final String? initialRoomId;

  const GuestApplicationScreen({super.key, this.initialRoomId});

  @override
  State<GuestApplicationScreen> createState() => _GuestApplicationScreenState();
}

class _GuestApplicationScreenState extends State<GuestApplicationScreen> {
  final _submissionId = GuestSubmissionIdSession();
  late final Future<String> _submissionIdReady;
  late Future<List<PublicRoom>> _roomsFuture;
  final _form = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _middleName = TextEditingController();
  final _lastName = TextEditingController();
  final _email = TextEditingController();
  final _contact = TextEditingController();
  final _street = TextEditingController();
  final _emergencyName = TextEditingController();
  final _emergencyNumber = TextEditingController();

  List<PsgcItem> _provinces = [];
  List<PsgcItem> _cities = [];
  List<PsgcItem> _barangays = [];
  PsgcItem? _province;
  PsgcItem? _city;
  PsgcItem? _barangay;
  bool _loadingProvinces = true;
  bool _loadingCities = false;
  bool _loadingBarangays = false;
  String? _addressError;

  String? _gender;
  String? _relationship;
  String? _preferredRoomId;
  String? _preferredPosition;
  DateTime? _dateOfBirth;
  bool _acceptedRules = false;
  bool _busy = false;
  bool _submitted = false;
  String? _error;
  String? _rulesError;
  int _cityRequest = 0;
  int _barangayRequest = 0;

  static const _relationships = [
    'Mother',
    'Father',
    'Guardian',
    'Sibling',
    'Spouse',
    'Relative',
    'Friend',
    'Other',
  ];
  static const _genders = {
    'female': 'Female',
    'male': 'Male',
    'prefer_not_to_say': 'Prefer not to say',
  };

  @override
  void initState() {
    super.initState();
    _submissionIdReady = _submissionId.ready();
    _roomsFuture = PublicRoomService.list();
    _loadProvinces();
    _preferredRoomId = widget.initialRoomId;
  }

  @override
  void dispose() {
    for (final controller in [
      _firstName,
      _middleName,
      _lastName,
      _email,
      _contact,
      _street,
      _emergencyName,
      _emergencyNumber,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadProvinces() async {
    try {
      final provinces = await PsgcService.provinces();
      if (!mounted) return;
      setState(() {
        _provinces = provinces;
        _loadingProvinces = false;
        _addressError = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingProvinces = false;
        _addressError =
            'Could not load the address list. Check your connection and retry.';
      });
    }
  }

  Future<void> _retryAddressLoad() async {
    final province = _province;
    final city = _city;
    if (province == null) {
      await _loadProvinces();
      return;
    }
    if (city == null) {
      await _pickProvince(province.code);
      return;
    }
    await _pickCity(city.code);
  }

  Future<void> _pickProvince(String? code) async {
    final selected = _provinces.where((item) => item.code == code).firstOrNull;
    if (selected == null) return;
    final request = ++_cityRequest;
    ++_barangayRequest;
    setState(() {
      _province = selected;
      _city = null;
      _barangay = null;
      _cities = [];
      _barangays = [];
      _loadingCities = true;
      _loadingBarangays = false;
      _addressError = null;
    });
    try {
      final cities = await PsgcService.cities(selected);
      if (!mounted || request != _cityRequest) return;
      setState(() {
        _cities = cities;
        _loadingCities = false;
      });
    } catch (_) {
      if (!mounted || request != _cityRequest) return;
      setState(() {
        _loadingCities = false;
        _addressError =
            'Could not load cities. Retry or choose another province.';
      });
    }
  }

  Future<void> _pickCity(String? code) async {
    final selected = _cities.where((item) => item.code == code).firstOrNull;
    if (selected == null) return;
    final request = ++_barangayRequest;
    setState(() {
      _city = selected;
      _barangay = null;
      _barangays = [];
      _loadingBarangays = true;
      _addressError = null;
    });
    try {
      final barangays = await PsgcService.barangays(selected);
      if (!mounted || request != _barangayRequest) return;
      setState(() {
        _barangays = barangays;
        _loadingBarangays = false;
      });
    } catch (_) {
      if (!mounted || request != _barangayRequest) return;
      setState(() {
        _loadingBarangays = false;
        _addressError =
            'Could not load barangays. Choose another city or retry.';
      });
    }
  }

  PublicRoom? _selectedRoom(List<PublicRoom> rooms) {
    for (final room in rooms) {
      if (room.id == _preferredRoomId) return room;
    }
    return null;
  }

  Future<void> _submit(List<PublicRoom> rooms) async {
    if (_busy || _submitted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final valid = _form.currentState?.validate() ?? false;
    final room = _selectedRoom(rooms);
    final selectedPosition = _preferredPosition;
    if (room != null &&
        selectedPosition != null &&
        (!room.canSelectPreference ||
            !room.hasAvailablePosition(selectedPosition))) {
      setState(() => _error =
          'Availability changed or is not verified. Select another available room and position.');
      return;
    }
    if (!valid) return;
    if (!_acceptedRules) {
      setState(() =>
          _rulesError = 'Read and accept the Rules & Regulations to continue.');
      return;
    }
    final contactNumber =
        InputValidation.normalizePhilippineMobile(_contact.text);
    final emergencyNumber =
        InputValidation.normalizePhilippineMobile(_emergencyNumber.text);
    final gender = _gender;
    final dateOfBirth = _dateOfBirth;
    final province = _province;
    final city = _city;
    final barangay = _barangay;
    final relationship = _relationship;
    if (contactNumber == null ||
        emergencyNumber == null ||
        room == null ||
        selectedPosition == null ||
        gender == null ||
        dateOfBirth == null ||
        province == null ||
        city == null ||
        barangay == null ||
        relationship == null) {
      setState(
          () => _error = 'Complete the required fields before submitting.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _rulesError = null;
    });
    try {
      await Db.submitGuestApplication(
        submissionId: await _submissionIdReady,
        firstName: _firstName.text.trim(),
        middleName: _middleName.text.trim(),
        lastName: _lastName.text.trim(),
        gender: gender,
        dateOfBirth: _formatDate(dateOfBirth),
        email: _email.text.trim().toLowerCase(),
        contactNumber: contactNumber,
        province: province.name,
        city: city.name,
        barangay: barangay.name,
        street: _street.text.trim(),
        emergencyName: _emergencyName.text.trim(),
        emergencyRelationship: relationship,
        emergencyNumber: emergencyNumber,
        preferredRoomId: room.id,
        preferredPosition: selectedPosition,
        acceptedRules: true,
        acceptedRulesVersion: DormRules.applicationVersion,
      );
      await _submissionId.complete();
      if (mounted) setState(() => _submitted = true);
    } on FirebaseFunctionsException catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
            'Guest application callable failed (${error.code}): ${error.message}');
        debugPrintStack(stackTrace: stackTrace);
      }
      if (mounted) {
        setState(() => _error = switch (error.code) {
              'resource-exhausted' =>
                'Too many applications were sent from this connection. Please try again later.',
              'failed-precondition' =>
                'The selected room or bed position is no longer available. Review the choices and try again.',
              'already-exists' =>
                'This submission key is linked to different application details. Please contact the dorm office to confirm whether your application was received before trying again.',
              _ =>
                'We could not submit your application. Please check your details and try again.',
            });
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Guest application submission failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
      if (mounted) {
        setState(() => _error =
            'We could not submit your application. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  InputDecoration _decoration(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: const Color(0xFFFAFAFA),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE5E5E5)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE5E5E5)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: kMaroon, width: 1.5),
        ),
      );

  Widget _textField({
    required String label,
    required TextEditingController controller,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    TextCapitalization capitalization = TextCapitalization.words,
    String? hint,
  }) =>
      TextFormField(
        controller: controller,
        validator: validator,
        keyboardType: keyboardType,
        textCapitalization: capitalization,
        decoration: _decoration(label, hint: hint),
      );

  Widget _sectionTitle(String number, String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xFFFFF1F2),
            foregroundColor: kMaroon,
            child: Text(number,
                style:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 11),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(subtitle,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ]),
          ),
        ]),
      );

  Widget _addressFields() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('province-${_provinces.length}'),
            initialValue: _province?.code,
            decoration: _decoration('Province *'),
            items: _provinces
                .map((item) => DropdownMenuItem(
                      value: item.code,
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            validator: (_) => GuestApplicationValidation.requiredAddressPart(
                _province?.name, 'province'),
            onChanged:
                _loadingProvinces || _provinces.isEmpty ? null : _pickProvince,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('city-${_province?.code}-${_cities.length}'),
            initialValue: _city?.code,
            decoration: _decoration('City / Municipality *'),
            items: _cities
                .map((item) => DropdownMenuItem(
                      value: item.code,
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            validator: (_) => GuestApplicationValidation.requiredAddressPart(
                _city?.name, 'city or municipality'),
            onChanged: _cities.isEmpty || _loadingCities ? null : _pickCity,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey('barangay-${_city?.code}-${_barangays.length}'),
            initialValue: _barangay?.code,
            decoration: _decoration('Barangay *'),
            items: _barangays
                .map((item) => DropdownMenuItem(
                      value: item.code,
                      child: Text(item.name, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            validator: (_) => GuestApplicationValidation.requiredAddressPart(
                _barangay?.name, 'barangay'),
            onChanged: _barangays.isEmpty || _loadingBarangays
                ? null
                : (code) => setState(() => _barangay =
                    _barangays.where((item) => item.code == code).firstOrNull),
          ),
          const SizedBox(height: 12),
          _textField(
            label: 'Street / Purok / House number (optional)',
            controller: _street,
            validator: (value) => GuestApplicationValidation.optionalText(
                value ?? '', 'Street / Purok / House number',
                max: 200),
            hint: 'House number, street, or purok',
          ),
          if (_loadingProvinces || _loadingCities || _loadingBarangays) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
          if (_addressError != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                  child: Text(_addressError!,
                      style: const TextStyle(
                          color: Color(0xFFB42318), fontSize: 12))),
              TextButton(
                  onPressed: _retryAddressLoad, child: const Text('Retry')),
            ]),
          ],
        ],
      );

  Widget _dateOfBirthField() => FormField<DateTime>(
        initialValue: _dateOfBirth,
        validator: (value) => GuestApplicationValidation.dateOfBirth(value),
        builder: (field) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _busy
              ? null
              : () async {
                  final today = DateTime.now();
                  final value = await showDatePicker(
                    context: context,
                    initialDate: _dateOfBirth ??
                        DateTime(today.year - 18, today.month, today.day),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(today.year, today.month, today.day),
                    helpText: 'Select date of birth',
                  );
                  if (value == null || !mounted) return;
                  setState(() => _dateOfBirth = value);
                  field.didChange(value);
                },
          child: InputDecorator(
            decoration: _decoration('Date of birth *').copyWith(
              errorText: field.errorText,
              suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
            ),
            child: Text(_dateOfBirth == null
                ? 'Select date'
                : DateFormat('MMMM d, yyyy').format(_dateOfBirth!)),
          ),
        ),
      );

  Widget _roomPreference(List<PublicRoom> rooms) {
    final currentRoom = _selectedRoom(rooms);
    final selectablePositions = currentRoom == null
        ? const <String>[]
        : ['upper', 'lower']
            .where(currentRoom.hasAvailablePosition)
            .toList(growable: false);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
        key: ValueKey('room-${_preferredRoomId ?? 'none'}'),
        initialValue: rooms.any((room) => room.id == _preferredRoomId)
            ? _preferredRoomId
            : null,
        decoration: _decoration('Preferred room *'),
        items: rooms
            .map((room) => DropdownMenuItem(
                  value: room.id,
                  child: Text(
                    '${room.roomNumber} — ${_roomAvailabilityLabel(room)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ))
            .toList(),
        validator: (_) {
          if (currentRoom == null) return 'Choose a room.';
          if (!currentRoom.canSelectPreference) {
            return 'This room has no verified selectable inventory. Choose another room.';
          }
          if (currentRoom.availableCount == 0) {
            return 'This room has no available bedspaces. Choose another room.';
          }
          return null;
        },
        onChanged: _busy
            ? null
            : (value) => setState(() {
                  _preferredRoomId = value;
                  _preferredPosition = null;
                }),
      ),
      if (widget.initialRoomId != null &&
          currentRoom?.id == widget.initialRoomId)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
              'Preselected from your room QR. You can choose another room.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
        ),
      if (currentRoom != null && !currentRoom.canSelectPreference)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
              'Availability is not verified for this room. It cannot be submitted as a preference.',
              style: TextStyle(fontSize: 12, color: Color(0xFF9A5700))),
        ),
      if (currentRoom != null && currentRoom.canSelectPreference)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7F8),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFF3D9E0)),
          ),
          child: Row(
            children: [
              if (currentRoom.coverImageUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.network(
                    currentRoom.coverImageUrl!,
                    width: 56,
                    height: 56,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      width: 56,
                      height: 56,
                      child: Icon(Icons.meeting_room_outlined),
                    ),
                  ),
                ),
              if (currentRoom.coverImageUrl != null) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Selected room: ${currentRoom.roomNumber}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                        '${currentRoom.capacity} bedspaces · ${currentRoom.activeTenantCount} active tenants'),
                    Text(currentRoom.monthlyRate == null
                        ? 'Rate unavailable'
                        : '₱${NumberFormat('#,##0.00').format(currentRoom.monthlyRate)} / month'),
                    Text('${currentRoom.availableCount} bedspaces available'),
                  ],
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: ValueKey('position-${_preferredRoomId ?? 'none'}'),
        initialValue: selectablePositions.contains(_preferredPosition)
            ? _preferredPosition
            : null,
        decoration: _decoration('Preferred bunk position *'),
        items: selectablePositions
            .map((position) => DropdownMenuItem(
                  value: position,
                  child: Text(position == 'upper' ? 'Upper' : 'Lower'),
                ))
            .toList(),
        validator: (_) {
          if (_preferredPosition == null) return 'Choose Upper or Lower.';
          if (currentRoom == null ||
              !currentRoom.canSelectPreference ||
              !currentRoom.hasAvailablePosition(_preferredPosition!)) {
            return 'That position has no verified available space in this room.';
          }
          return null;
        },
        onChanged: selectablePositions.isEmpty || _busy
            ? null
            : (value) => setState(() => _preferredPosition = value),
      ),
      if (currentRoom != null && currentRoom.canSelectPreference)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${currentRoom.availableCount} available bedspaces · this is a preference only, not a reservation.',
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ),
    ]);
  }

  String _roomAvailabilityLabel(PublicRoom room) {
    if (!room.inventoryInitialized) return 'availability not set up';
    if (!room.availabilityReliable) return 'availability under review';
    if (room.status == 'maintenance') return 'under maintenance';
    if (!room.canSelectPreference) return 'not selectable';
    return '${room.availableCount} bedspaces available';
  }

  Widget _rulesSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 240,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              border: Border.all(color: const Color(0xFFE5E5E5)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Scrollbar(
              child: ListView.separated(
                itemCount: DormRules.applicationRules.length,
                separatorBuilder: (_, __) => const Divider(height: 24),
                itemBuilder: (context, index) {
                  final rule = DormRules.applicationRules[index];
                  final heading = rule.en.split('\n').first.replaceAll(':', '');
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(heading,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(rule.en,
                          style: const TextStyle(height: 1.5, fontSize: 13)),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Content review notice: this is the Rules & Regulations text currently available in DormEase. Please confirm the current approved copy with management; the rent and late-payment wording should be verified before relying on it.',
            style:
                TextStyle(color: Color(0xFF805400), fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _acceptedRules,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title:
                const Text('I have read and agree to the Rules & Regulations.'),
            subtitle: _rulesError == null
                ? null
                : Text(_rulesError!,
                    style: const TextStyle(color: Color(0xFFB42318))),
            onChanged: _busy
                ? null
                : (value) => setState(() {
                      _acceptedRules = value == true;
                      _rulesError = null;
                    }),
          ),
        ],
      );

  Widget _success() => Column(
        children: [
          const CircleAvatar(
            radius: 32,
            backgroundColor: Color(0xFFEAF7EF),
            child: Icon(Icons.check, color: Color(0xFF25834A), size: 32),
          ),
          const SizedBox(height: 18),
          const Text('Application submitted',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          const Text(
            'Your application is pending Admin review. Your room and bunk preference is not a reservation. This submission does not create an account, approve a move-in, or create a bill. The dorm office will contact you using the details provided.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.55, color: Colors.black54),
          ),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: () => Navigator.maybePop(context),
            child: const Text('Back to rooms'),
          ),
        ],
      );

  Widget _buildForm(List<PublicRoom> rooms) {
    final selectedRoom = _selectedRoom(rooms);
    return AbsorbPointer(
      absorbing: _busy,
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Tenant Application',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            const Text(
              'Submit an application for Admin review. A room preference does not reserve a bedspace or create a tenant account.',
              style: TextStyle(color: Colors.black54, height: 1.5),
            ),
            _sectionTitle('1', 'Room & bunk preference',
                'Choose an available room and Upper or Lower. This is not a reservation.'),
            _roomPreference(rooms),
            if (selectedRoom?.monthlyRate != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${selectedRoom!.roomNumber} · ${NumberFormat.currency(locale: 'en_PH', symbol: '₱').format(selectedRoom.monthlyRate)} / month',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
            _sectionTitle('2', 'Personal information',
                'Enter the applicant’s legal name and contact details.'),
            _textField(
              label: 'First name *',
              controller: _firstName,
              validator: (value) => GuestApplicationValidation.requiredName(
                  value ?? '', 'first name'),
            ),
            const SizedBox(height: 12),
            _textField(
              label: 'Middle name (optional)',
              controller: _middleName,
              validator: (value) =>
                  GuestApplicationValidation.optionalName(value ?? ''),
            ),
            const SizedBox(height: 12),
            _textField(
              label: 'Last name *',
              controller: _lastName,
              validator: (value) => GuestApplicationValidation.requiredName(
                  value ?? '', 'last name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _gender,
              decoration: _decoration('Gender *'),
              items: _genders.entries
                  .map((entry) => DropdownMenuItem(
                      value: entry.key, child: Text(entry.value)))
                  .toList(),
              validator: GuestApplicationValidation.gender,
              onChanged:
                  _busy ? null : (value) => setState(() => _gender = value),
            ),
            const SizedBox(height: 12),
            _dateOfBirthField(),
            const SizedBox(height: 12),
            _textField(
              label: 'Mobile number *',
              controller: _contact,
              keyboardType: TextInputType.phone,
              capitalization: TextCapitalization.none,
              hint: '09XXXXXXXXX',
              validator: (value) =>
                  GuestApplicationValidation.requiredContactNumber(value ?? ''),
            ),
            const SizedBox(height: 12),
            _textField(
              label: 'Email address *',
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              capitalization: TextCapitalization.none,
              validator: (value) =>
                  GuestApplicationValidation.email(value ?? ''),
            ),
            _sectionTitle('3', 'Permanent address',
                'Select Province, City / Municipality, and Barangay.'),
            _addressFields(),
            _sectionTitle('4', 'Emergency contact',
                'Provide one person the dorm office can contact if needed.'),
            _textField(
              label: 'Full name *',
              controller: _emergencyName,
              validator: (value) =>
                  GuestApplicationValidation.emergencyName(value ?? ''),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _relationship,
              decoration: _decoration('Relationship *'),
              items: _relationships
                  .map((value) =>
                      DropdownMenuItem(value: value, child: Text(value)))
                  .toList(),
              validator: GuestApplicationValidation.emergencyRelationship,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _relationship = value),
            ),
            const SizedBox(height: 12),
            _textField(
              label: 'Mobile / phone number *',
              controller: _emergencyNumber,
              keyboardType: TextInputType.phone,
              capitalization: TextCapitalization.none,
              hint: '09XXXXXXXXX',
              validator: (value) =>
                  GuestApplicationValidation.requiredContactNumber(value ?? ''),
            ),
            _sectionTitle('5', 'Rules & Regulations',
                'Scroll through the existing DormEase rules before accepting.'),
            _rulesSection(),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : () => _submit(rooms),
              style: FilledButton.styleFrom(
                backgroundColor: kMaroon,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11)),
              ),
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_outlined),
              label: Text(_busy ? 'Submitting…' : 'Submit application'),
            ),
            const SizedBox(height: 10),
            const Text(
              'Applications are visible to DormEase Administrators for review. No account or reservation is created by this form.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black45, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF7F6F6),
        appBar: AppBar(
          title: const Text('DormEase'),
          backgroundColor: Colors.white,
          foregroundColor: kMaroon,
          elevation: 0,
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Card(
                  color: Colors.white,
                  elevation: 1,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: _submitted
                        ? _success()
                        : FutureBuilder<List<PublicRoom>>(
                            future: _roomsFuture,
                            builder: (context, snapshot) {
                              if (snapshot.hasError) {
                                return Column(children: [
                                  const Text(
                                      'Room choices could not be loaded. No application was submitted.'),
                                  TextButton.icon(
                                    onPressed: () => setState(() =>
                                        _roomsFuture =
                                            PublicRoomService.list()),
                                    icon: const Icon(Icons.refresh),
                                    label: const Text('Retry'),
                                  ),
                                ]);
                              }
                              if (!snapshot.hasData) {
                                return const Padding(
                                  padding: EdgeInsets.all(36),
                                  child: Center(
                                      child: CircularProgressIndicator()),
                                );
                              }
                              if (snapshot.data!.isEmpty) {
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.meeting_room_outlined,
                                        size: 36, color: Colors.black45),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'There are no rooms available for applications right now.',
                                      textAlign: TextAlign.center,
                                    ),
                                    TextButton.icon(
                                      onPressed: () => setState(() =>
                                          _roomsFuture =
                                              PublicRoomService.list()),
                                      icon: const Icon(Icons.refresh),
                                      label: const Text('Check again'),
                                    ),
                                  ],
                                );
                              }
                              return _buildForm(snapshot.data!);
                            },
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
