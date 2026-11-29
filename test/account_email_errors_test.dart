import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/admin/account_email_errors.dart';

void main() {
  test('Tenant duplicate account marker shows actionable single-role guidance', () {
    final message = adminAccountEmailConflictMessage(
      code: 'already-exists',
      details: 'email-already-registered',
    );

    expect(message, contains('Email Already Registered'));
    expect(message, contains('Tenant and Staff accounts must use separate email addresses'));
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

  test('network and unrelated errors are not mislabeled as duplicate email', () {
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
}
