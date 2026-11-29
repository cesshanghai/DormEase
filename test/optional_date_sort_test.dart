import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('optional-date sorting keeps legacy records after dated records', () {
    final records = <(String, DateTime?)>[
      ('legacy', null),
      ('older', DateTime(2025)),
      ('newer', DateTime(2026)),
    ];

    sortByOptionalDateDescending(records, (record) => record.$2);

    expect(records.map((record) => record.$1), ['newer', 'older', 'legacy']);
  });

  test('Firestore dates accept legacy ISO strings and Timestamp values', () {
    final expected = DateTime(2026, 11, 23);

    expect(parseFirestoreDate('2026-11-23'), expected);
    expect(parseFirestoreDate(expected), expected);
    expect(parseFirestoreDate(Timestamp.fromDate(expected)), expected);
    expect(parseFirestoreDate('not-a-date'), isNull);
  });
}
