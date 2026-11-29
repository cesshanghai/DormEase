import 'package:dormease/admin/admin_widgets.dart';
import 'package:dormease/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Staff search field reflects an external clear action',
      (tester) async {
    final controller = TextEditingController(text: 'Caretaker');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SearchBox(
            hint: 'Search staff',
            controller: controller,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('Caretaker'), findsOneWidget);
    controller.clear();
    await tester.pump();

    expect(find.text('Caretaker'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
