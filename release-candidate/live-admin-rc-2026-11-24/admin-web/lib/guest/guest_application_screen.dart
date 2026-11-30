import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart';

import '../core/services/db.dart';
import '../core/input_validation.dart';
import '../core/theme.dart';
import 'guest_application_validation.dart';
import 'guest_submission_id.dart';

class GuestApplicationScreen extends StatefulWidget {
  const GuestApplicationScreen({super.key});

  @override
  State<GuestApplicationScreen> createState() => _GuestApplicationScreenState();
}

class _GuestApplicationScreenState extends State<GuestApplicationScreen> {
  final _submissionId = GuestSubmissionIdSession();
  late final Future<String> _submissionIdReady;
  final _form = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _email = TextEditingController();
  final _contact = TextEditingController();
  final _address = TextEditingController();
  final _emergencyName = TextEditingController();
  final _emergencyNumber = TextEditingController();
  String _relationship = '';
  bool _busy = false;
  bool _submitted = false;
  String? _error;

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

  @override
  void initState() {
    super.initState();
    _submissionIdReady = _submissionId.ready();
  }

  @override
  void dispose() {
    for (final c in [
      _fullName,
      _email,
      _contact,
      _address,
      _emergencyName,
      _emergencyNumber,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Db.submitGuestApplication(
        submissionId: await _submissionIdReady,
        fullName: _fullName.text.trim(),
        email: _email.text.trim().toLowerCase(),
        contactNumber:
            InputValidation.normalizePhilippineMobile(_contact.text)!,
        address: _address.text,
        emergencyName: _emergencyName.text,
        emergencyRelationship: _relationship,
        emergencyNumber: _emergencyNumber.text,
      );
      await _submissionId.complete();
      if (mounted) setState(() => _submitted = true);
    } on FirebaseFunctionsException catch (e, stackTrace) {
      if (kDebugMode) {
        debugPrint(
            'Guest application callable failed (${e.code}): ${e.message}');
        debugPrintStack(stackTrace: stackTrace);
      }
      if (mounted) {
        setState(() => _error = e.code == 'resource-exhausted'
            ? 'Too many applications were sent from this connection. Please try again later.'
            : 'We could not submit your application. Please try again or contact the dorm office.');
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

  Widget _field({
    required String label,
    required TextEditingController controller,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    int maxLines = 1,
    String? hint,
  }) =>
      TextFormField(
        controller: controller,
        validator: validator,
        keyboardType: keyboardType,
        maxLines: maxLines,
        textCapitalization: label == 'Email address'
            ? TextCapitalization.none
            : TextCapitalization.words,
        decoration: _decoration(label, hint: hint),
      );

  Widget _success() => Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Color(0xFFEAF7EF),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check, color: Color(0xFF25834A), size: 32),
          ),
          const SizedBox(height: 18),
          const Text(
            'Application submitted',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          const Text(
            'Your application is pending Admin review. Submitting this form does not create an account or approve a move-in. The dorm office will contact you using the information provided.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.55, color: Colors.black54),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                      : Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Guest Application',
                                style: TextStyle(
                                    fontSize: 24, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Share your contact details with the dorm office. No account is created until an Admin confirms your actual move-in.',
                                style: TextStyle(
                                    color: Colors.black54, height: 1.5),
                              ),
                              const SizedBox(height: 22),
                              _field(
                                label: 'Full name',
                                controller: _fullName,
                                validator: (v) =>
                                    GuestApplicationValidation.fullName(
                                        v ?? ''),
                              ),
                              const SizedBox(height: 14),
                              _field(
                                label: 'Email address',
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                validator: (v) =>
                                    GuestApplicationValidation.email(v ?? ''),
                              ),
                              const SizedBox(height: 14),
                              _field(
                                label: 'Contact number',
                                controller: _contact,
                                keyboardType: TextInputType.phone,
                                validator: (v) => GuestApplicationValidation
                                    .requiredContactNumber(v ?? ''),
                              ),
                              const SizedBox(height: 14),
                              _field(
                                label: 'Address (optional)',
                                controller: _address,
                                maxLines: 3,
                                validator: (v) =>
                                    GuestApplicationValidation.optionalText(
                                        v ?? '', 'Address'),
                              ),
                              const SizedBox(height: 20),
                              const Text('Emergency contact (optional)',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 12),
                              _field(
                                label: 'Full name',
                                controller: _emergencyName,
                                validator: (v) =>
                                    GuestApplicationValidation.emergencyContact(
                                      name: v ?? '',
                                      relationship: _relationship,
                                      number: _emergencyNumber.text,
                                    ) ??
                                    GuestApplicationValidation.optionalText(
                                        v ?? '', 'Name',
                                        max: 120),
                              ),
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                initialValue: _relationship.isEmpty
                                    ? null
                                    : _relationship,
                                decoration:
                                    _decoration('Relationship (optional)'),
                                validator: (value) =>
                                    GuestApplicationValidation.emergencyContact(
                                  name: _emergencyName.text,
                                  relationship: value ?? '',
                                  number: _emergencyNumber.text,
                                ),
                                items: [
                                  const DropdownMenuItem<String>(
                                      value: '', child: Text('Not specified')),
                                  for (final item in _relationships)
                                    DropdownMenuItem<String>(
                                        value: item, child: Text(item)),
                                ],
                                onChanged: (value) =>
                                    setState(() => _relationship = value ?? ''),
                              ),
                              const SizedBox(height: 14),
                              _field(
                                label: 'Contact number',
                                controller: _emergencyNumber,
                                keyboardType: TextInputType.phone,
                                validator: (v) =>
                                    GuestApplicationValidation.emergencyContact(
                                  name: _emergencyName.text,
                                  relationship: _relationship,
                                  number: v ?? '',
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 14),
                                Text(_error!,
                                    style: const TextStyle(
                                        color: Color(0xFFB42318))),
                              ],
                              const SizedBox(height: 22),
                              FilledButton.icon(
                                onPressed: _busy ? null : _submit,
                                style: FilledButton.styleFrom(
                                  backgroundColor: kMaroon,
                                  minimumSize: const Size.fromHeight(48),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: _busy
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white),
                                      )
                                    : const Icon(Icons.send_outlined),
                                label: Text(_busy
                                    ? 'Submitting…'
                                    : 'Submit application'),
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'Application information is visible only to DormEase Administrators.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.black45, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
