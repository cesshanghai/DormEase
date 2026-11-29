import 'package:dormease/admin/settings_page.dart';
import 'package:dormease/core/models.dart';
import 'package:dormease/core/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _admin = AppUser(
  uid: 'admin-test',
  username: 'admin',
  fullName: 'DormEase Admin',
  role: 'admin',
  mustChangePassword: false,
);

void main() {
  testWidgets('settings uses section navigation on desktop', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: SettingsPage(user: _admin)),
      ),
    );

    expect(find.text('Settings sections'), findsOneWidget);
    expect(find.text('Personal information'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings retains compact navigation on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(body: SettingsPage(user: _admin)),
      ),
    );

    expect(find.byKey(const ValueKey('settings-tab-0')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings-tab-1')));
    await tester.pumpAndSettle();

    expect(find.text('Change password'), findsOneWidget);
    expect(find.text('Current password'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
