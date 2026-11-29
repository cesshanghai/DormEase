import 'package:dormease/core/payment_error_message.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('preserves the backend reason for an already-used payment request ID', () {
    expect(
      manualPaymentErrorMessage(
        'already-exists',
        'This payment request ID was already used with different details. Refresh before trying again.',
      ),
      'This payment request ID was already used with different details. Refresh before trying again.',
    );
  });

  test('does not describe a request conflict as an already-paid bill', () {
    expect(
      manualPaymentErrorMessage('already-exists', null),
      contains('transaction ID'),
    );
  });

  test('keeps permission errors clear without exposing backend internals', () {
    expect(
      manualPaymentErrorMessage('permission-denied', 'internal detail'),
      'You are not allowed to record payments.',
    );
  });
}
