import 'package:dormease/admin/guest_application_email_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sent invitation shows recipient, timestamp, resend and fallback',
      (tester) async {
    var resent = false;
    var copied = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GuestApplicationEmailStatus(
          status: 'sent',
          email: 'resident@example.test',
          sentAt: DateTime(2026, 11, 29, 10),
          busy: false,
          onRetry: () {},
          onResend: () => resent = true,
          onCopyLink: () => copied = true,
        ),
      ),
    ));

    expect(find.text('Confirmation invitation sent to resident@example.test'),
        findsOneWidget);
    expect(find.text('Sent Nov 29, 2026 · 10:00 AM'), findsOneWidget);
    await tester.tap(find.text('Resend invitation'));
    await tester.tap(find.text('Copy confirmation link manually'));
    expect(resent, isTrue);
    expect(copied, isTrue);
    expect(find.text('Copying a link does not send an email.'), findsOneWidget);
  });

  testWidgets('failed invitation offers retry but not-configured does not',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          GuestApplicationEmailStatus(
            status: 'failed',
            email: 'resident@example.test',
            busy: false,
            onCopyLink: _noop,
            onRetry: _noop,
            onResend: _noop,
          ),
          GuestApplicationEmailStatus(
            status: 'not_configured',
            email: 'resident@example.test',
            busy: false,
            onCopyLink: _noop,
            onRetry: _noop,
            onResend: _noop,
          ),
        ]),
      ),
    ));

    expect(
        find.text('Invitation email could not be delivered.'), findsOneWidget);
    expect(find.text('Email service is not configured. No email was sent.'),
        findsOneWidget);
    expect(find.text('Retry sending invitation'), findsOneWidget);
    expect(find.text('Resend invitation'), findsNothing);
  });
}

void _noop() {}
