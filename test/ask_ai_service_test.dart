import 'package:dormease/core/models.dart';
import 'package:dormease/tenant/ask_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const user = AppUser(
    uid: 'tenant-1',
    username: 'tenant@example.com',
    fullName: 'QA Tenant',
    role: 'tenant',
    mustChangePassword: false,
  );

  test('explains payment history using the existing Tenant navigation', () {
    final answer = AskAiService.answer(
      'Where can I see my payment history?',
      user: user,
      bills: const [],
    );

    expect(answer, contains('History > Payments'));
    expect(answer, contains('your own account'));
  });

  test('does not guess a balance when the billing stream is unavailable', () {
    final answer = AskAiService.answer(
      'How much is my rent?',
      user: user,
      bills: const [],
      billingDataUnavailable: true,
    );

    expect(answer, contains('cannot confirm your amount'));
    expect(answer, isNot(contains('no bill')));
  });

  test('refuses requests for another tenant payment data', () {
    final answer = AskAiService.answer(
      'Can I see another tenant payment?',
      user: user,
      bills: const [],
    );

    expect(answer, contains('No.'));
    expect(answer, contains('private'));
  });
}
