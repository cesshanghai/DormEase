import 'package:flutter_test/flutter_test.dart';

import 'package:dormease/core/widgets.dart';

void main() {
  test('money formats amounts as Philippine pesos', () {
    expect(money(1250), '₱1,250.00');
  });
}
