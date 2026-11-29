import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../portal_access.dart';
import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets.dart' show infoDialog, toast;

// Colors for the admin login (same look as the Laravel version).
const _kPageDark = kMaroonDark;
const _kPageDarker = Color(0xFF9D2A39);
const _kPanelA = kMaroon;
const _kPanelB = kMaroonDark;
const _kPink = kBrandRedLight;
const _kBtnA = kBrandRedLight;
const _kBtnB = kMaroon;
const _kGreen = Color(0xFF10B981);
const _kTenantBtn = kMaroon;
const _kTenantBorder = kMaroon;

class LoginScreen extends StatefulWidget {
  final Portal portal;
  final VoidCallback? onChooseAnotherPortal;
  const LoginScreen({
    super.key,
    required this.portal,
    this.onChooseAnotherPortal,
  });
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  bool _remember = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final isAdmin = widget.portal == Portal.admin;
    final isMobilePortal = widget.portal != Portal.admin;
    if (_user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = !isAdmin
          ? 'Enter your email and password.'
          : 'Enter your username (or email) and password.');
      return;
    }
    if (isMobilePortal && !_user.text.contains('@')) {
      setState(() => _error = 'Enter the email address registered for you.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // "Keep me signed in": on the website, remember the login only if it is ticked.
      if (kIsWeb) {
        await FirebaseAuth.instance.setPersistence(
            _remember ? Persistence.LOCAL : Persistence.SESSION);
      }
      await AuthService.signIn(_user.text, _pass.text);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.code == 'network-request-failed'
          ? 'No internet connection.'
          : (e.code == 'invalid-credential' ||
                  e.code == 'user-not-found' ||
                  e.code == 'wrong-password' ||
                  e.code == 'invalid-email')
              ? (!isAdmin
                  ? 'Invalid email or password.'
                  : 'Invalid username or password.')
              : e.code == 'too-many-requests'
                  ? 'Too many attempts. Please wait a few minutes and try again.'
                  : 'Could not sign in right now. Please try again.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final id = _user.text.trim();
    if (!id.contains('@')) {
      setState(() => _error =
          'Type your email in the box above first, then tap "Forgot password?".');
      return;
    }
    try {
      await AuthService.sendResetEmail(id);
      if (!mounted) return;
      setState(() => _error = null);
      toast(context,
          'If this email is registered, Firebase accepted a reset request. Check your inbox and spam folder.');
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.code) {
            'network-request-failed' => 'No internet connection.',
            'invalid-email' => 'Enter a valid email address.',
            'too-many-requests' =>
              'Too many attempts. Please wait a few minutes and try again.',
            _ => 'Could not send the reset email. Please try again.',
          });
    } catch (_) {
      if (!mounted) return;
      setState(
          () => _error = 'Could not send the reset email. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.portal == Portal.admin) return _adminLayout();
    if (widget.portal == Portal.staff) return _staffLayout();
    return _tenantLayout();
  }

  // ───────────────────────── ADMIN (website) ─────────────────────────

  Widget _adminLayout() {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_kPageDark, _kPageDarker]),
        ),
        child: LayoutBuilder(builder: (context, cons) {
          final wide = cons.maxWidth >= 860;
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                width: wide ? 900 : 460,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 40,
                        offset: Offset(0, 16))
                  ],
                ),
                child: wide
                    ? IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: _adminBrandPanel()),
                            Expanded(child: _adminForm()),
                          ],
                        ),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [_adminForm()]),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _adminBrandPanel() {
    return Container(
      constraints: const BoxConstraints(minHeight: 560),
      padding: const EdgeInsets.all(40),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_kPanelA, _kPanelB]),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.apartment_outlined,
                    color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              const Text('DormEase',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                            color: _kGreen, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    const Text('Portal Active',
                        style: TextStyle(color: Colors.white, fontSize: 11.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 30),
          Row(
            children: [
              Icon(Icons.location_on_outlined,
                  size: 14, color: Colors.white.withValues(alpha: 0.7)),
              const SizedBox(width: 6),
              Text('All-Female Boarding Portal',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 12)),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'A simpler, smarter way to run a dormitory.',
            style: TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w700,
                height: 1.2),
          ),
          const Spacer(),
          const SizedBox(height: 40),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.lock_outline, size: 15, color: Colors.white),
                    SizedBox(width: 8),
                    Text('Secure Closed Network',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 14)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Admin accounts are created and managed by the system owner. Public registration is locked.',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 12.5,
                      height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _fieldDeco(String hint, IconData? icon,
      {Widget? suffix,
      Color border = const Color(0xFFE5E5E5),
      Color focus = _kPanelA}) {
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: c, width: w));
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Colors.black38),
      prefixIcon:
          icon == null ? null : Icon(icon, size: 19, color: Colors.black45),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white,
      contentPadding:
          EdgeInsets.symmetric(vertical: 16, horizontal: icon == null ? 16 : 0),
      border: b(border),
      enabledBorder: b(border),
      focusedBorder: b(focus, 1.6),
    );
  }

  Widget _adminForm() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 32, 40, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                      color: _kGreen, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              const Text('Portal Operational',
                  style: TextStyle(fontSize: 12, color: Colors.black54)),
              const Spacer(),
              const Icon(Icons.verified_user_outlined,
                  size: 14, color: Colors.black45),
              const SizedBox(width: 4),
              const Text('SSL 256-Bit Standard',
                  style: TextStyle(fontSize: 12, color: Colors.black45)),
            ],
          ),
          const SizedBox(height: 34),
          const Text('Sign In',
              style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1A1A1A))),
          const SizedBox(height: 6),
          const Text(
            'Enter your administrator credentials to manage the dormitory portal',
            style: TextStyle(color: Colors.black54, height: 1.4),
          ),
          const SizedBox(height: 24),
          const Text('Username or Email',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          const SizedBox(height: 8),
          TextField(
            controller: _user,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: _fieldDeco('admin@dormease.ph', Icons.person_outline),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              const Text('Password',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              const Spacer(),
              InkWell(
                onTap: _forgot,
                child: const Text('Forgot password?',
                    style: TextStyle(
                        color: _kPink,
                        fontSize: 13,
                        fontWeight: FontWeight.w500)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _pass,
            obscureText: _hide,
            onSubmitted: (_) => _submit(),
            decoration: _fieldDeco(
              '••••••••',
              Icons.lock_outline,
              suffix: IconButton(
                icon: Icon(
                    _hide
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 20,
                    color: Colors.black54),
                onPressed: () => setState(() => _hide = !_hide),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: Checkbox(
                  value: _remember,
                  activeColor: _kPanelA,
                  onChanged: (v) => setState(() => _remember = v ?? false),
                ),
              ),
              const SizedBox(width: 8),
              const Text('Keep me signed in', style: TextStyle(fontSize: 13.5)),
              const Spacer(),
              const Text('Shared devices discouraged',
                  style: TextStyle(fontSize: 11.5, color: Colors.black38)),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!,
                style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [_kBtnA, _kBtnB]),
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x33C93C63),
                      blurRadius: 14,
                      offset: Offset(0, 6))
                ],
              ),
              child: ElevatedButton(
                onPressed: _busy ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  disabledBackgroundColor: Colors.transparent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Sign In to DormEase',
                              style: TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 15)),
                          SizedBox(width: 8),
                          Icon(Icons.arrow_forward, size: 18),
                        ],
                      ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF0F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFBD5DC)),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.info_outline, size: 16, color: _kPink),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                          fontSize: 12.5, color: Colors.black54, height: 1.45),
                      children: [
                        TextSpan(
                            text: 'Administrator access only. ',
                            style: TextStyle(
                                color: Color(0xFFBE123C),
                                fontWeight: FontWeight.w700)),
                        TextSpan(
                          text:
                              "This portal is restricted to authorized dorm staff. If you can't sign in, contact the system owner to reset your credentials.",
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── TENANT (phone) ─────────────────────────

  Future<void> _help() => infoDialog(
        context,
        'Need help signing in?',
        widget.portal == Portal.staff
            ? 'Please contact the dorm administrator or front desk. They can confirm the email linked to your Staff account and request a password setup email.'
            : 'Please contact the dorm front desk or your dorm administrator. They can confirm the email registered for you and request a password setup email.',
      );

  Future<void> _forgotTenant() => showDialog<void>(
        context: context,
        builder: (_) => _ForgotPasswordDialog(
            initialEmail: _user.text.contains('@') ? _user.text.trim() : ''),
      );

  Widget _staffLayout() {
    return Scaffold(
      backgroundColor: kBg,
      body: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth >= 860) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                width: 900,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x22000000),
                      blurRadius: 30,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _staffBrandPanel()),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(48, 44, 48, 44),
                          child: _tenantForm(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return Container(
          color: Colors.white,
          child: SingleChildScrollView(
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(28, 70, 28, 36),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [kMaroonDark, kBrandRedLight],
                    ),
                    borderRadius:
                        BorderRadius.vertical(bottom: Radius.circular(28)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _tenantLogoRow(),
                      const SizedBox(height: 22),
                      Text('Staff Portal',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: .65),
                              fontSize: 13)),
                      const SizedBox(height: 8),
                      const Text(
                        'Your work starts here.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        'Manage assigned maintenance work and dorm updates.',
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: .78),
                            height: 1.45),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
                  child: _tenantForm(),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _staffBrandPanel() {
    return Container(
      constraints: const BoxConstraints(minHeight: 525),
      padding: const EdgeInsets.all(40),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kMaroonDark, kBrandRedLight],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tenantLogoRow(),
          const SizedBox(height: 34),
          Text('Staff Portal',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: .65), fontSize: 13)),
          const SizedBox(height: 12),
          const Text(
            'Your work starts here.',
            style: TextStyle(
                color: Colors.white, fontSize: 32, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            'Manage assigned maintenance work and dorm updates.',
            style: TextStyle(
                color: Colors.white.withValues(alpha: .78), height: 1.45),
          ),
          const Spacer(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: .1)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Welcome back',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                  'Sign in with the email linked to your Staff account.',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: .72),
                      fontSize: 13,
                      height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tenantLayout() {
    return Scaffold(
      backgroundColor: kBg,
      body: LayoutBuilder(builder: (context, cons) {
        // Wide screen (browser preview): two-panel card. Phone: header on top, form below.
        if (cons.maxWidth >= 860) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Container(
                width: 900,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 30,
                        offset: Offset(0, 12))
                  ],
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: _tenantBrandPanel()),
                      Expanded(
                          child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(48, 44, 48, 44),
                              child: _tenantForm())),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return Container(
          color: Colors.white,
          child: SingleChildScrollView(
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(28, 70, 28, 36),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [kMaroonDark, kBrandRedLight]),
                    borderRadius:
                        BorderRadius.vertical(bottom: Radius.circular(28)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _tenantLogoRow(),
                      const SizedBox(height: 22),
                      Text('Tenant Portal',
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.6),
                              fontSize: 13)),
                      const SizedBox(height: 8),
                      const Text(
                        'Manage your rent, requests, and stay in one place.',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            height: 1.25),
                      ),
                    ],
                  ),
                ),
                Padding(
                    padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
                    child: _tenantForm()),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _tenantLogoRow() {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.apartment_outlined,
              color: Color(0xFFFFB3C6), size: 20),
        ),
        const SizedBox(width: 10),
        const Text('DormEase',
            style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _tenantBrandPanel() {
    return Container(
      constraints: const BoxConstraints(minHeight: 525),
      padding: const EdgeInsets.all(40),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [kMaroonDark, kBrandRedLight]),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tenantLogoRow(),
          const SizedBox(height: 34),
          Text('Tenant Portal',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6), fontSize: 13)),
          const SizedBox(height: 12),
          const Text(
            'Manage your rent, requests, and stay in one place.',
            style: TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w700,
                height: 1.2),
          ),
          const Spacer(),
          const SizedBox(height: 40),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Welcome Back',
                    style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                  'Log in with the email and password provided by your dorm administrator.',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 13,
                      height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tenantForm() {
    final isStaff = widget.portal == Portal.staff;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onChooseAnotherPortal != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : widget.onChooseAnotherPortal,
              icon: const Icon(Icons.arrow_back, size: 17),
              label: const Text('Choose a portal'),
            ),
          ),
        Text(isStaff ? 'Welcome Back, Staff!' : 'Welcome Back!',
            style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1A1A1A))),
        const SizedBox(height: 6),
        Text(
            isStaff
                ? 'Sign in to continue to your assigned work.'
                : 'Sign in to access your DormEase Tenant portal.',
            style: TextStyle(color: Colors.black54)),
        const SizedBox(height: 28),
        const Text('Email',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        const SizedBox(height: 8),
        TextField(
          controller: _user,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          decoration: _fieldDeco('you@email.com', Icons.mail_outline,
              border: _kTenantBorder, focus: _kTenantBorder),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Text('Password',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const Spacer(),
            InkWell(
              onTap: _forgotTenant,
              child: const Text('Forgot password?',
                  style: TextStyle(
                      color: _kTenantBtn,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _pass,
          obscureText: _hide,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _submit(),
          decoration: _fieldDeco(
            'Enter your password',
            Icons.lock_outline,
            border: _kTenantBorder,
            focus: _kTenantBorder,
            suffix: IconButton(
              icon: Icon(
                  _hide
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                  color: Colors.black54),
              onPressed: () => setState(() => _hide = !_hide),
            ),
          ),
        ),
        // "Remember me" only matters in a browser; the phone app always stays signed in.
        if (kIsWeb) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: Checkbox(
                    value: _remember,
                    activeColor: _kTenantBtn,
                    onChanged: (v) => setState(() => _remember = v ?? false)),
              ),
              const SizedBox(width: 8),
              const Text('Remember me',
                  style: TextStyle(fontSize: 13, color: Colors.black54)),
            ],
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!,
              style: const TextStyle(color: Colors.red, fontSize: 13)),
        ],
        const SizedBox(height: 18),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: _kTenantBtn,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Sign In',
                          style: TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15)),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward, size: 18),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF0F2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFFBD5DC)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.info_outline, size: 16, color: _kPink),
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  isStaff
                      ? 'First time signing in? Your Admin will email you a secure link to create your password. Return here to sign in when setup is complete.'
                      : 'First time logging in? Your Admin will request a password setup email. Open its link to create your password, then return here to sign in. Already have a password? Sign in normally.',
                  style: TextStyle(
                      fontSize: 12.5, color: Colors.black54, height: 1.45),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Center(
          child: Column(
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.help_outline, size: 15, color: Colors.black45),
                  SizedBox(width: 6),
                  Text('Having trouble signing in?',
                      style: TextStyle(fontSize: 12.5, color: Colors.black45)),
                ],
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: _help,
                child: Text(
                    isStaff
                        ? 'Contact Admin / Front Desk'
                        : 'Contact Front Desk',
                    style: TextStyle(
                        color: _kTenantBtn,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Forgot password?" asks for the registered email and requests Firebase's reset link.
class _ForgotPasswordDialog extends StatefulWidget {
  final String initialEmail;
  const _ForgotPasswordDialog({required this.initialEmail});

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    if (!email.contains('@') || !email.contains('.')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthService.sendResetEmail(email);
      if (mounted) setState(() => _sent = true);
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = switch (e.code) {
            'invalid-email' => 'That email address is not valid.',
            'network-request-failed' => 'No internet connection.',
            'too-many-requests' =>
              'Too many requests. Please wait a few minutes and try again.',
            _ => 'Could not send the reset email. Please try again.',
          });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                    color: Color(0xFFFFE4EA), shape: BoxShape.circle),
                child: Icon(
                    _sent ? Icons.mark_email_read_outlined : Icons.lock_reset,
                    color: _kTenantBtn,
                    size: 28),
              ),
              const SizedBox(height: 14),
              Text(_sent ? 'Check your email' : 'Forgot your password?',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                _sent
                    ? 'If this email is registered, Firebase accepted a password reset request. Check your inbox and spam folder, use the link to set a new password, then return here to sign in.'
                    : 'Enter the email address registered with DormEase. We will request a password reset email; check your inbox and spam folder, then use its link to set a new password.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black54, height: 1.4),
              ),
              if (!_sent) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _email,
                  autofocus: true,
                  autocorrect: false,
                  keyboardType: TextInputType.emailAddress,
                  onSubmitted: (_) => _busy ? null : _send(),
                  decoration: InputDecoration(
                    hintText: 'you@email.com',
                    prefixIcon: const Icon(Icons.mail_outline, size: 19),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _kTenantBorder)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: _kTenantBorder)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(
                            color: _kTenantBorder, width: 1.6)),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                ],
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  if (!_sent) ...[
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          backgroundColor: const Color(0xFFF1F1F1),
                          foregroundColor: Colors.black87,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _busy ? null : () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        backgroundColor: _kTenantBtn,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _busy
                          ? null
                          : (_sent ? () => Navigator.pop(context) : _send),
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : Text(_sent ? 'Done' : 'Send reset link'),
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
