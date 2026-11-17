import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/auth_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_ui.dart';
import 'admin_widgets.dart';
import 'signature_pad.dart';

class SettingsPage extends StatefulWidget {
  final AppUser user;
  const SettingsPage({super.key, required this.user});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _tab = 0; // 0 profile, 1 password, 2 receipt signature
  String? _flash;
  Timer? _flashTimer;

  // profile
  late final TextEditingController _name =
      TextEditingController(text: widget.user.fullName);
  late final TextEditingController _contact =
      TextEditingController(text: widget.user.contactNumber ?? '');
  late final TextEditingController _usernameView =
      TextEditingController(text: widget.user.username);
  final _accountType = TextEditingController(text: 'Administrator');
  bool _savingProfile = false;
  String? _profileError;

  // password
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _showCurrent = false, _showNew = false, _showConfirm = false;
  bool _savingPassword = false;
  String? _passwordError;

  // signature
  final _pad = SignaturePadController();
  bool _savingSignature = false;
  String? _signatureError;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _contact, _current, _new, _confirm]) {
      c.addListener(_refresh);
    }
    _pad.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    for (final c in [
      _name,
      _contact,
      _usernameView,
      _accountType,
      _current,
      _new,
      _confirm
    ]) {
      c.dispose();
    }
    _pad.dispose();
    super.dispose();
  }

  void _showFlash(String m) {
    _flashTimer?.cancel();
    setState(() => _flash = m);
    _flashTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  // ------------------------------------------------------------ actions
  bool get _profileDirty =>
      _name.text.trim() != widget.user.fullName ||
      _contact.text.trim() != (widget.user.contactNumber ?? '');

  Future<void> _saveProfile() async {
    final name = _name.text.trim();
    final contact = _contact.text.trim();
    if (name.isEmpty) {
      return setState(() => _profileError = 'Enter your full name.');
    }
    if (contact.isNotEmpty &&
        !RegExp(r'^[0-9+\-\s()]{7,}$').hasMatch(contact)) {
      return setState(() => _profileError = 'Enter a valid contact number.');
    }
    setState(() {
      _savingProfile = true;
      _profileError = null;
    });
    try {
      await Db.updateAdminProfile(widget.user.uid,
          fullName: name, contactNumber: contact);
      if (mounted) _showFlash('Profile updated.');
    } catch (_) {
      if (mounted) {
        setState(() =>
            _profileError = 'Could not save your profile. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  bool get _passwordReady =>
      _current.text.isNotEmpty &&
      _new.text.isNotEmpty &&
      _confirm.text.isNotEmpty;

  Future<void> _changePassword() async {
    if (_new.text.length < 8) {
      return setState(
          () => _passwordError = 'New password must be at least 8 characters.');
    }
    if (_new.text != _confirm.text) {
      return setState(() => _passwordError = 'Passwords do not match.');
    }
    setState(() {
      _savingPassword = true;
      _passwordError = null;
    });
    try {
      await AuthService.changePasswordWithCurrent(_current.text, _new.text);
      _current.clear();
      _new.clear();
      _confirm.clear();
      if (mounted) _showFlash('Password updated.');
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() => _passwordError =
            (e.code == 'wrong-password' || e.code == 'invalid-credential')
                ? 'Your current password is incorrect.'
                : 'Could not change the password (${e.code}).');
      }
    } catch (_) {
      if (mounted) {
        setState(
            () => _passwordError = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _savingPassword = false);
    }
  }

  Future<void> _saveSignature() async {
    if (_pad.isEmpty) return;
    setState(() {
      _savingSignature = true;
      _signatureError = null;
    });
    try {
      await Db.setAdminSignature(
          widget.user.uid, SignatureData(List.of(_pad.strokes)).toJson());
      _pad.clear();
      if (mounted) {
        _showFlash('Signature saved. It now appears on official receipts.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _signatureError =
            'Could not save the signature. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _savingSignature = false);
    }
  }

  Future<void> _removeSignature() async {
    final ok = await confirmDialog(
      context,
      title: 'Remove signature?',
      message:
          'Official receipts will show a blank line above "Authorized Signature" until you save a new one.',
      yes: 'Remove',
      danger: true,
    );
    if (!ok) return;
    try {
      await Db.setAdminSignature(widget.user.uid, null);
      if (mounted) _showFlash('Signature removed.');
    } catch (_) {
      if (mounted) toast(context, 'Could not remove the signature.');
    }
  }

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(32),
      children: [
        if (_flash != null)
          FlashBanner(_flash!, onClose: () => setState(() => _flash = null)),
        const PageHero(
          eyebrow: 'System',
          title: 'Settings',
          subtitle:
              'Manage your account, password and the signature on official receipts.',
        ),
        Center(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _tabPill(0, 'Profile', Icons.person_outline),
              _tabPill(1, 'Password', Icons.vpn_key_outlined),
              _tabPill(2, 'Receipt signature', Icons.edit_outlined),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: switch (_tab) {
              0 => _profileCard(),
              1 => _passwordCard(),
              _ => _signatureCard(),
            },
          ),
        ),
      ],
    );
  }

  Widget _tabPill(int i, String label, IconData icon) {
    final on = _tab == i;
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: () => setState(() => _tab = i),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: on ? kMaroon : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: on ? kMaroon : const Color(0xFFD4D4D4)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: on ? Colors.white : Colors.black54),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: on ? Colors.white : Colors.black87)),
        ]),
      ),
    );
  }

  Widget _card(
      {required String title,
      required String subtitle,
      required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kLineColor)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle,
                  style:
                      const TextStyle(fontSize: 12.5, color: Colors.black54)),
            ]),
          ),
          const Divider(height: 1, color: kLineColor),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children),
          ),
        ],
      ),
    );
  }

  Widget _button(String label, VoidCallback? onPressed,
          {bool busy = false, double width = 150}) =>
      Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
            width: width,
            child: GradientButton(
                label: label, height: 44, busy: busy, onPressed: onPressed)),
      );

  Widget _error(String? text) => text == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(text,
              style: const TextStyle(color: Colors.red, fontSize: 13)));

  // ------------------------------------------------------------ Profile
  Widget _profileCard() {
    return _card(
      title: 'Personal information',
      subtitle: 'This is how you appear in DormEase.',
      children: [
        LabeledField(
            'Full name',
            TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: fieldDecoration())),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LabeledField(
                'Username',
                TextField(
                    controller: _usernameView,
                    enabled: false,
                    decoration: fieldDecoration(enabled: false)),
                helper: 'You use this to log in.',
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: LabeledField(
                'Contact number',
                TextField(
                    controller: _contact,
                    keyboardType: TextInputType.phone,
                    decoration: fieldDecoration(hint: '09*********')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LabeledField(
          'Account type',
          TextField(
              controller: _accountType,
              enabled: false,
              decoration: fieldDecoration(enabled: false)),
          helper: 'Only an administrator can change this.',
        ),
        const SizedBox(height: 18),
        const Divider(height: 1, color: kLineColor),
        const SizedBox(height: 18),
        _error(_profileError),
        _button('Save changes',
            _savingProfile || !_profileDirty ? null : _saveProfile,
            busy: _savingProfile),
      ],
    );
  }

  // ------------------------------------------------------------ Password
  Widget _passwordField(
      TextEditingController c, bool visible, VoidCallback toggle) {
    return TextField(
      controller: c,
      obscureText: !visible,
      decoration: fieldDecoration(
        suffix: IconButton(
          icon: Icon(
              visible
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 18,
              color: Colors.black45),
          onPressed: toggle,
        ),
      ),
    );
  }

  Widget _passwordCard() {
    return _card(
      title: 'Change password',
      subtitle: 'Choose a new password for your account.',
      children: [
        LabeledField(
            'Current password',
            _passwordField(_current, _showCurrent,
                () => setState(() => _showCurrent = !_showCurrent))),
        const SizedBox(height: 16),
        LabeledField(
          'New password',
          _passwordField(
              _new, _showNew, () => setState(() => _showNew = !_showNew)),
          helper: 'Use at least 8 characters.',
        ),
        const SizedBox(height: 16),
        LabeledField(
            'Confirm new password',
            _passwordField(_confirm, _showConfirm,
                () => setState(() => _showConfirm = !_showConfirm))),
        const SizedBox(height: 18),
        const Divider(height: 1, color: kLineColor),
        const SizedBox(height: 18),
        _error(_passwordError),
        _button('Update password',
            _savingPassword || !_passwordReady ? null : _changePassword,
            busy: _savingPassword, width: 170),
      ],
    );
  }

  // ------------------------------------------------------------ Receipt signature
  Widget _sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 11, color: Colors.black45, letterSpacing: 0.8)),
      );

  Widget _signatureCard() {
    final current = SignatureData.parse(widget.user.signature);
    return _card(
      title: 'Authorized signature',
      subtitle:
          'Sign in the box below. Your signature appears on every official receipt. You can redraw it anytime.',
      children: [
        _sectionLabel('CURRENT SIGNATURE'),
        Container(
          height: 84,
          decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kLineColor)),
          alignment: Alignment.center,
          child: current == null
              ? const Text('No signature saved yet.',
                  style: TextStyle(fontSize: 12.5, color: Colors.black38))
              : Padding(
                  padding: const EdgeInsets.all(6),
                  child: SignatureView(
                      data: current, height: 72, strokeDesign: 4)),
        ),
        const SizedBox(height: 18),
        _sectionLabel('NEW SIGNATURE'),
        SignaturePad(controller: _pad),
        const SizedBox(height: 8),
        InkWell(
          onTap: _pad.isEmpty ? null : _pad.clear,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.cleaning_services_outlined,
                size: 14,
                color: _pad.isEmpty ? Colors.black26 : Colors.black54),
            const SizedBox(width: 6),
            Text('Clear signature',
                style: TextStyle(
                    fontSize: 12,
                    color: _pad.isEmpty ? Colors.black26 : Colors.black54)),
          ]),
        ),
        const SizedBox(height: 16),
        const Divider(height: 1, color: kLineColor),
        const SizedBox(height: 16),
        _error(_signatureError),
        Row(
          children: [
            SizedBox(
                width: 160,
                child: GradientButton(
                    label: 'Save signature',
                    height: 44,
                    busy: _savingSignature,
                    onPressed: _savingSignature || _pad.isEmpty
                        ? null
                        : _saveSignature)),
            const Spacer(),
            if (current != null)
              TextButton.icon(
                onPressed: _removeSignature,
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFE11D48)),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Remove current',
                    style: TextStyle(fontSize: 12.5)),
              ),
          ],
        ),
      ],
    );
  }
}
