import 'package:dormease/admin/guest_application_email_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sent invitation shows provider acceptance and resend only',
      (tester) async {
    var resent = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GuestApplicationEmailStatus(
          status: 'sent',
          email: 'resident@example.test',
          sentAt: DateTime(2026, 11, 29, 10),
          busy: false,
          onRetry: () {},
          onResend: () => resent = true,
        ),
      ),
    ));

    expect(
        find.text(
            'Invitation request accepted by the email provider for resident@example.test. Inbox delivery is not confirmed.'),
        findsOneWidget);
    expect(find.textContaining('Accepted by provider'), findsOneWidget);
    await tester.tap(find.text('Resend Approval Email'));
    expect(resent, isTrue);
    expect(find.text('Copy confirmation link manually'), findsNothing);
    expect(find.text('Fallback option'), findsNothing);
  });

  testWidgets('test override status does not claim the applicant was emailed',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: GuestApplicationEmailStatus(
          status: 'sent',
          email: 'applicant@example.test',
          busy: false,
          testOverrideUsed: true,
          onRetry: _noop,
          onResend: _noop,
        ),
      ),
    ));

    expect(
      find.text(
        'TEST email request accepted by the provider for the configured local test inbox. The applicant was not emailed.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('applicant@example.test'), findsNothing);
  });

  testWidgets('failed and unconfigured invitations offer a safe resend action',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          GuestApplicationEmailStatus(
            status: 'failed',
            email: 'resident@example.test',
            busy: false,
            failureMessage:
                'Resend rejected the sender. Verify the sender address and its domain in Resend.',
            onRetry: _noop,
            onResend: _noop,
          ),
          GuestApplicationEmailStatus(
            status: 'not_configured',
            email: 'resident@example.test',
            busy: false,
            onRetry: _noop,
            onResend: _noop,
          ),
        ]),
      ),
    ));

    expect(
        find.text(
            'Resend rejected the sender. Verify the sender address and its domain in Resend.'),
        findsOneWidget);
    expect(
        find.text('Email service configuration is missing. No email was sent.'),
        findsOneWidget);
    expect(find.text('Resend Approval Email'), findsNWidgets(2));
    expect(find.text('Copy confirmation link manually'), findsNothing);
  });

  testWidgets(
      'emulator delivery guard states explain the block and allow retry',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          GuestApplicationEmailStatus(
            status: 'disabled',
            email: 'resident@example.test',
            busy: false,
            onRetry: _noop,
            onResend: _noop,
          ),
          GuestApplicationEmailStatus(
            status: 'blocked',
            email: 'resident@example.test',
            busy: false,
            onRetry: _noop,
            onResend: _noop,
          ),
        ]),
      ),
    ));

    expect(find.text('Local email delivery is disabled. No email was sent.'),
        findsOneWidget);
    expect(
        find.text(
            'Blocked by the local test recipient allowlist. No email was sent.'),
        findsOneWidget);
    expect(find.text('Resend Approval Email'), findsNWidgets(2));
  });
}

void _noop() {}
