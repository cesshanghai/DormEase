import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models.dart';
import '../services/auth_service.dart';

/// Shown on a resident's first login: the temporary password must be replaced.
class ChangePasswordScreen extends StatefulWidget {
  final AppUser user;
  const ChangePasswordScreen({super.key, required this.user});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    if (_new.text.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }
    if (_new.text != _confirm.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.changePassword(_new.text);
    } on FirebaseAuthException catch (e) {
      setState(() => _error = e.code == 'requires-recent-login'
          ? 'Please sign out and sign in again, then retry.'
          : 'Could not change the password.');
    } catch (_) {
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Set your password'),
        actions: const [TextButton(onPressed: AuthService.signOut, child: Text('Sign out'))],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Hi ${widget.user.firstName}! Please replace your temporary password before continuing.'),
            const SizedBox(height: 20),
            TextField(controller: _new, obscureText: true, decoration: const InputDecoration(labelText: 'New password')),
            const SizedBox(height: 14),
            TextField(controller: _confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Confirm new password')),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save password'),
            ),
          ],
        ),
      ),
    );
  }
}
