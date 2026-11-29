import 'package:dormease/core/portal_access.dart';
import 'package:dormease/core/screens/portal_selection_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Tenant card selects the Tenant portal', (tester) async {
    Portal? selected;
    await tester.pumpWidget(MaterialApp(
      home: PortalSelectionScreen(onSelected: (portal) => selected = portal),
    ));

    await tester.tap(find.text('Tenant Portal'));
    expect(selected, Portal.tenant);
  });

  testWidgets('Staff card selects the Staff portal', (tester) async {
    Portal? selected;
    await tester.pumpWidget(MaterialApp(
      home: PortalSelectionScreen(onSelected: (portal) => selected = portal),
    ));

    await tester.tap(find.text('Staff Portal'));
    expect(selected, Portal.staff);
  });

  testWidgets('portal chooser presents both options on a narrow viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: PortalSelectionScreen(onSelected: (_) {}),
    ));

    expect(find.text('Tenant Portal'), findsOneWidget);
    expect(find.text('Staff Portal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
