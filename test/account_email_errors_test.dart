import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/admin/account_email_errors.dart';

void main() {
  test('Tenant duplicate account marker shows actionable single-role guidance',
      () {
    final message = adminAccountEmailConflictMessage(
      code: 'already-exists',
      details: 'email-already-registered',
    );

    expect(message, contains('Email Already Registered'));
    expect(
        message,
        contains(
            'Tenant and Staff accounts must use separate email addresses'));
    expect(message, contains('enter a different email address'));
  });

  test('Staff provisioning explains compatible Staff linking only', () {
    final message = adminAccountEmailConflictMessage(
      code: 'already-exists',
      details: 'email-already-registered',
      staffProvisioning: true,
    );

    expect(message, contains('Link compatible Staff account'));
    expect(message, contains('Tenant and Admin accounts cannot be linked'));
  });

  test('role conflict is clear and does not offer linking', () {
    final message = adminAccountEmailConflictMessage(
      code: 'already-exists',
      details: 'email-role-conflict',
      staffProvisioning: true,
    );

    expect(message, contains('Email Already Registered'));
    expect(message, contains('different email address'));
    expect(message, isNot(contains('Link compatible')));
  });

  test('network and unrelated errors are not mislabeled as duplicate email',
      () {
    expect(
      adminAccountEmailConflictMessage(
        code: 'unavailable',
        details: 'email-already-registered',
        staffProvisioning: true,
      ),
      isNull,
    );
    expect(
      adminAccountEmailConflictMessage(
        code: 'already-exists',
        details: null,
      ),
      isNull,
    );
  });

  test(
      'staffAccountSetupErrorMessage never exposes internal [0] or raw internal',
      () {
    for (final raw in ['internal', 'internal [0]', '[0]', '', null]) {
      final msg = staffAccountSetupErrorMessage(
        code: 'internal',
        message: raw,
      );
      expect(msg.toLowerCase(), isNot(contains('internal [0]')));
      expect(msg, isNot(contains('[0]')));
      expect(msg, contains('Could not verify or link the Staff account'));
    }

    final unknownMsg = staffAccountSetupErrorMessage(
      code: 'unknown',
      message: 'internal [0]',
    );
    expect(unknownMsg, isNot(contains('[0]')));
    expect(unknownMsg, contains('Could not verify or link the Staff account'));
  });

  test('staffAccountSetupErrorMessage preserves actionable backend messages',
      () {
    expect(
      staffAccountSetupErrorMessage(
        code: 'not-found',
        message:
            'No existing Firebase Authentication account was found for that email.',
      ),
      contains('No existing Firebase Authentication account'),
    );
    expect(
      staffAccountSetupErrorMessage(code: 'permission-denied'),
      contains('Administrator'),
    );
    expect(
      staffAccountSetupErrorMessage(
        code: 'already-exists',
        details: 'email-role-conflict',
      ),
      contains('Email Already Registered'),
    );
  });

  test('password setup email failures use safe actionable copy', () {
    expect(
      staffPasswordSetupEmailErrorMessage(
        code: 'internal',
        message: 'internal [0]',
      ),
      contains('could not be sent'),
    );
    expect(
      staffPasswordSetupEmailErrorMessage(code: 'network-request-failed'),
      contains('Check the connection'),
    );
    expect(
      staffPasswordSetupEmailErrorMessage(code: 'too-many-requests'),
      contains('Wait a moment'),
    );
  });
}
