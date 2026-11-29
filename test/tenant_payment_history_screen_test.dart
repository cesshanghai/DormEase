import 'package:dormease/core/models.dart';
import 'package:dormease/tenant/history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('payment history error keeps a retry action available',
      (tester) async {
    var retries = 0;
    const user = AppUser(
      uid: 'tenant-1',
      username: 'tenant@example.com',
      fullName: 'QA Tenant',
      role: 'tenant',
      mustChangePassword: false,
    );

    await tester.pumpWidget(MaterialApp(
      home: HistoryScreen(
        user: user,
        bills: const [],
        paymentError: true,
        onRetryPayments: () => retries++,
      ),
    ));

    expect(find.text('Payment history is temporarily unavailable'),
        findsOneWidget);
    expect(find.text('No bills yet. Your admin will generate your monthly bill.'),
        findsNothing);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });
}
