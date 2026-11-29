import 'package:dormease/core/portal_access.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('selected Tenant portal accepts only Tenant role', () {
    expect(mobilePortalMatchesRole('tenant', 'tenant'), isTrue);
    expect(mobilePortalMatchesRole('tenant', 'staff'), isFalse);
    expect(mobilePortalMatchesRole('tenant', 'admin'), isFalse);
  });

  test('selected Staff portal accepts only Staff role', () {
    expect(mobilePortalMatchesRole('staff', 'staff'), isTrue);
    expect(mobilePortalMatchesRole('staff', 'tenant'), isFalse);
    expect(mobilePortalMatchesRole('staff', 'admin'), isFalse);
  });

  test('restored session allows known mobile roles only', () {
    expect(mobilePortalMatchesRole(null, 'tenant'), isTrue);
    expect(mobilePortalMatchesRole(null, 'staff'), isTrue);
    expect(mobilePortalMatchesRole(null, 'admin'), isFalse);
    expect(mobilePortalMatchesRole(null, 'unknown'), isFalse);
  });
}
