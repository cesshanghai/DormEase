import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/auth_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'notifications_screen.dart';
import 'tenant_utils.dart';

/// Profile tab: the resident's details, change password, sign out.
class ProfileScreen extends StatelessWidget {
  final AppUser user;
  final Tenant? tenant;
  const ProfileScreen({super.key, required this.user, required this.tenant});

  @override
  Widget build(BuildContext context) {
    final t = tenant;
    final email = FirebaseAuth.instance.currentUser?.email ?? user.username;
    final shownLogin = email.endsWith('@dormease.app') ? user.username : email;
    final address = t?.addressLine ?? '';

    return Scaffold(
      appBar: AppBar(
          title: const Text('Profile',
              style: TextStyle(fontWeight: FontWeight.w700))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            children: [
              AppCard(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    InitialsAvatar(user.fullName, size: 56),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(user.fullName,
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(shownLogin,
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.black54)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SectionTitle('Your details'),
              AppCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Column(
                  children: [
                    _Row(
                        Icons.phone_outlined,
                        'Contact number',
                        (user.contactNumber ?? t?.contactNumber ?? '').isEmpty
                            ? '-'
                            : (user.contactNumber ?? t?.contactNumber)!),
                    _Row(
                        Icons.meeting_room_outlined,
                        'Room',
                        t?.roomId == null
                            ? 'No room yet'
                            : '${roomLabel(t!.roomNumber)}${(t.bedNumber ?? '').isEmpty ? '' : ' · Bed ${t.bedNumber}'}'),
                    _Row(Icons.location_on_outlined, 'Address',
                        address.isEmpty ? '-' : address),
                    if (t != null && t.hasEmergency)
                      _Row(Icons.contact_phone_outlined, 'Emergency contact',
                          '${t.emergencyName}${t.emergencyRelationship.isEmpty ? '' : ' (${t.emergencyRelationship})'}\n${t.emergencyNumber}',
                          last: true),
                  ],
                ),
              ),
              const SectionTitle('Account'),
              AppCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _Action(
                      icon: Icons.notifications_none,
                      label: 'Notifications',
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => NotificationsScreen(
                                  user: user,
                                  currentRoomNumber: tenant?.roomNumber))),
                    ),
                    const Divider(height: 1),
                    _Action(
                      icon: Icons.lock_outline,
                      label: 'Change password',
                      onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => const _ChangePasswordDialog()),
                    ),
                    const Divider(height: 1),
                    _Action(
                      icon: Icons.logout,
                      label: 'Sign out',
                      color: const Color(0xFFE11D48),
                      onTap: () async {
                        final ok = await confirmDialog(context,
                            title: 'Sign out?',
                            message: 'You will need to sign in again.',
                            yes: 'Sign out');
                        if (ok) AuthService.signOut();
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String label, value;
  final bool last;
  const _Row(this.icon, this.label, this.value, {this.last = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
          border: last
              ? null
              : const Border(bottom: BorderSide(color: Color(0xFFF0F0F0)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: kMaroon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style:
                        const TextStyle(fontSize: 11.5, color: Colors.black45)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  const _Action(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.color});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: color ?? kMaroon),
      title: Text(label,
          style: TextStyle(fontWeight: FontWeight.w600, color: color)),
      trailing: const Icon(Icons.chevron_right, color: Colors.black38),
      onTap: onTap,
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_current.text.isEmpty) {
      return setState(() => _error = 'Enter your current password.');
    }
    if (_next.text.length < 8) {
      return setState(
          () => _error = 'New password must be at least 8 characters.');
    }
    if (_next.text != _confirm.text) {
      return setState(() => _error = 'The new passwords do not match.');
    }
    if (_next.text == _current.text) {
      return setState(
          () => _error = 'Choose a password different from the current one.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.changePasswordWithCurrent(_current.text, _next.text);
      if (!mounted) return;
      Navigator.pop(context);
      toast(context, 'Password updated.');
    } on FirebaseAuthException catch (e) {
      setState(() => _error =
          (e.code == 'wrong-password' || e.code == 'invalid-credential')
              ? 'Your current password is incorrect.'
              : 'Could not change the password (${e.code}).');
    } catch (_) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, TextEditingController c) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          obscureText: true,
          decoration: InputDecoration(labelText: label, isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('Change password'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _field('Current password', _current),
            _field('New password', _next),
            _field('Confirm new password', _confirm),
            if (_error != null)
              Text(_error!,
                  style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(110, 42)),
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : const Text('Save'),
        ),
      ],
    );
  }
}
