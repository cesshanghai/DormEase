import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/services/auth_service.dart';
import '../core/widgets.dart';

typedef ChangePasswordSubmit = Future<void> Function(
  String currentPassword,
  String newPassword,
);

/// Dedicated Change Password dialog for Staff Profile.
/// Reauthenticates the current Firebase user before updating the password.
class StaffChangePasswordDialog extends StatefulWidget {
  final ChangePasswordSubmit? onSubmit;

  const StaffChangePasswordDialog({super.key, this.onSubmit});

  @override
  State<StaffChangePasswordDialog> createState() =>
      _StaffChangePasswordDialogState();
}

class _StaffChangePasswordDialogState extends State<StaffChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  bool _busy = false;
  bool _showCurrent = false;
  bool _showNext = false;
  bool _showConfirm = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String _authErrorMessage(FirebaseAuthException error) {
    return switch (error.code) {
      'wrong-password' || 'invalid-credential' =>
        'Your current password is incorrect.',
      'weak-password' =>
        'Choose a stronger password (at least 8 characters).',
      'requires-recent-login' =>
        'Please sign in again before changing your password.',
      _ => 'Could not change the password (${error.code}).',
    };
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_current.text.isEmpty) {
      setState(() => _error = 'Enter your current password.');
      return;
    }
    if (_next.text.length < 8) {
      setState(() => _error = 'New password must be at least 8 characters.');
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() => _error = 'The new passwords do not match.');
      return;
    }
    if (_next.text == _current.text) {
      setState(() =>
          _error = 'Choose a password different from the current one.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final submit = widget.onSubmit ?? AuthService.changePasswordWithCurrent;
      await submit(_current.text, _next.text);
      _current.clear();
      _next.clear();
      _confirm.clear();
      if (!mounted) return;
      Navigator.pop(context);
      toast(context, 'Password updated.');
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(() => _error = _authErrorMessage(error));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _passwordField({
    required String label,
    required TextEditingController controller,
    required bool visible,
    required VoidCallback onToggle,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          enabled: !_busy,
          obscureText: !visible,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            suffixIcon: IconButton(
              tooltip: visible ? 'Hide password' : 'Show password',
              onPressed: _busy ? null : onToggle,
              icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
            ),
          ),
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _passwordField(
              label: 'Current password',
              controller: _current,
              visible: _showCurrent,
              onToggle: () => setState(() => _showCurrent = !_showCurrent),
            ),
            _passwordField(
              label: 'New password',
              controller: _next,
              visible: _showNext,
              onToggle: () => setState(() => _showNext = !_showNext),
            ),
            _passwordField(
              label: 'Confirm new password',
              controller: _confirm,
              visible: _showConfirm,
              onToggle: () => setState(() => _showConfirm = !_showConfirm),
            ),
            if (_error != null)
              Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 13),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(110, 42)),
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
