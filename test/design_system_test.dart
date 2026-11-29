import 'dart:ui' as ui;

import 'package:dormease/core/theme.dart';
import 'package:dormease/core/widgets.dart';
import 'package:dormease/admin/admin_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared theme uses the DormEase brand and semantic palette', () {
    final theme = buildTheme();

    expect(theme.colorScheme.primary, kMaroon);
    expect(theme.colorScheme.surface, kSurface);
    expect(theme.colorScheme.error, kError);
    expect(theme.cardTheme.elevation, 0);
    expect(theme.dialogTheme.backgroundColor, kSurface);
  });

  testWidgets('AppCard retains accessible tap behavior', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: AppCard(
            key: const ValueKey('interactive-card'),
            onTap: () => tapped = true,
            child: const Text('Open details'),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('interactive-card')));
    expect(tapped, isTrue);
    expect(
      tester
          .getSemantics(find.byType(InkWell))
          .getSemanticsData()
          .hasAction(ui.SemanticsAction.tap),
      isTrue,
    );
  });

  testWidgets('Admin page hero adapts to a phone-width viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              PageHero(
                eyebrow: 'Dorm management',
                title: 'Room inventory',
                subtitle: 'Review room availability and manage assigned beds.',
                action: HeroButton(
                  label: 'Add room',
                  icon: DormEaseIcons.rooms,
                  onPressed: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Room inventory'), findsOneWidget);
    expect(find.text('Add room'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Admin data card has a readable empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(
          body: DataCard(
            columns: ['Name', 'Status'],
            rows: [],
            empty: 'No matching residents.',
          ),
        ),
      ),
    );

    expect(find.text('No matching residents.'), findsOneWidget);
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard collections summary fits a narrow viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: CollectionsCard(bills: const [], onFullReport: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Monthly rental collections'), findsOneWidget);
    expect(find.text('No bills this month'), findsOneWidget);
    expect(find.text('Full report'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
