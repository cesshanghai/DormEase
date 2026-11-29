import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/core/input_validation.dart';

void main() {
  test('accepts positive amounts with up to two decimal places', () {
    expect(InputValidation.positiveMoneyAmount('1.15'), 1.15);
    expect(InputValidation.positiveMoneyAmount('.50'), 0.50);
    expect(InputValidation.positiveMoneyAmount('2500'), 2500);
  });

  test('rejects invalid, non-positive, and over-precision amounts', () {
    for (final value in [
      '',
      '0',
      '0.00',
      '-1.00',
      '1.005',
      '1,000.00',
      'NaN',
      '1e2',
    ]) {
      expect(InputValidation.positiveMoneyAmount(value), isNull, reason: value);
    }
  });
}
