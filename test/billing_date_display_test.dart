import 'package:dormease/core/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('billing dates display in the Manila calendar date', () {
    final manilaMidnight = DateTime.utc(2026, 10, 31, 16);
    final equivalentUtcValue = DateTime.utc(2026, 11, 1);

    expect(fmtDate(manilaMidnight), 'Nov 01, 2026');
    expect(fmtDate(equivalentUtcValue), 'Nov 01, 2026');
    expect(fmtMonth(manilaMidnight), 'November 2026');
  });
}
