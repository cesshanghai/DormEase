import 'package:dormease/core/models.dart';
import 'package:dormease/core/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('long awaiting payment status wraps within a narrow badge',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 108,
            child: StatePill(BillState.awaiting),
          ),
        ),
      ),
    ));

    expect(find.text('Awaiting verification'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
