import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/core/billing_period.dart';

void main() {
  group('billingPeriodMonth', () {
    test('uses the saved individual billing period start', () {
      expect(
        billingPeriodMonth(
          periodStart: '2026-11-27',
          legacyMonth: '2026-12',
          dueDate: DateTime(2026, 12, 1),
        ),
        DateTime(2026, 11),
      );
    });

    test('uses the legacy billing month when due date differs', () {
      expect(
        billingPeriodMonth(
          legacyMonth: '2026-10',
          dueDate: DateTime(2026, 11, 1),
        ),
        DateTime(2026, 10),
      );
    });

    test('falls back to due date when cycle fields are missing or invalid', () {
      expect(
        billingPeriodMonth(
          periodStart: 'invalid',
          legacyMonth: '2026-13',
          dueDate: DateTime(2026, 11, 1),
        ),
        DateTime(2026, 11),
      );
    });
  });
}
