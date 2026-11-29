import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:dormease/admin/cancel_bill_dialog.dart';
import 'package:dormease/core/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Bill _bill() => Bill(
      id: 'qa-bill',
      tenantId: 'qa-tenant',
      tenantName: 'QA Tenant',
      roomNumber: 'QA-101',
      month: '2026-11',
      status: 'pending',
      amount: 1500,
      lateFee: 0,
      dueDate: DateTime(2026, 11, 27),
      hasProof: false,
    );

Future<void> _openDialog(
  WidgetTester tester, {
  required Future<({bool cancelled, bool alreadyCancelled})> Function(String)
      onSubmit,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showDialog<
              ({
                bool cancelled,
                bool alreadyCancelled,
              })>(
            context: context,
            builder: (_) => CancelBillDialog(
              bill: _bill(),
              onSubmit: onSubmit,
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('reason validates reactively, counts and enforces 500 chars',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openDialog(
      tester,
      onSubmit: (_) async => (cancelled: true, alreadyCancelled: false),
    );

    expect(find.textContaining('QA Tenant ·'), findsOneWidget);
    expect(find.text('Cancel bill'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.ancestor(
              of: find.text('Cancel bill'),
              matching: find.byType(FilledButton),
            ))
            .onPressed,
        isNull);

    final field = find.byType(TextField);
    await tester.enterText(field, '   ');
    await tester.pump();
    expect(find.text('3/500'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.ancestor(
              of: find.text('Cancel bill'),
              matching: find.byType(FilledButton),
            ))
            .onPressed,
        isNull);

    await tester.enterText(field, 'Valid QA reason');
    await tester.pump();
    expect(find.text('15/500'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.ancestor(
              of: find.text('Cancel bill'),
              matching: find.byType(FilledButton),
            ))
            .onPressed,
        isNotNull);

    await tester.enterText(field, 'x' * 510);
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text.length, 500);
    expect(find.text('500/500'), findsOneWidget);
  });

  testWidgets('cancel dismisses cleanly and reopening resets the reason',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _openDialog(
      tester,
      onSubmit: (_) async => (cancelled: true, alreadyCancelled: false),
    );
    await tester.enterText(find.byType(TextField), 'Discard this reason');
    await tester.pump();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel bill?'), findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(find.text('0/500'), findsOneWidget);
  });

  testWidgets('failed submit remains retryable and duplicate taps are blocked',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var calls = 0;
    final gate = Completer<({bool cancelled, bool alreadyCancelled})>();
    await _openDialog(tester, onSubmit: (_) async {
      calls++;
      if (calls == 1) {
        throw FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'Bill has existing payment activity.',
        );
      }
      return gate.future;
    });
    await tester.enterText(find.byType(TextField), 'Validated QA reason');
    await tester.pump();
    await tester.tap(find.text('Cancel bill'));
    await tester.pumpAndSettle();
    expect(find.text('Bill has existing payment activity.'), findsOneWidget);
    expect(find.text('Cancel bill?'), findsOneWidget);

    await tester.tap(find.text('Cancel bill'));
    await tester.pump();
    await tester.tap(find.text('Cancelling...'));
    await tester.pump();
    expect(calls, 2);

    gate.complete((cancelled: true, alreadyCancelled: false));
    await tester.pumpAndSettle();
    expect(find.text('Cancel bill?'), findsNothing);
  });

  testWidgets('barrier and Escape dismiss without submitting', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var submits = 0;
    await _openDialog(
      tester,
      onSubmit: (_) async {
        submits++;
        return (cancelled: true, alreadyCancelled: false);
      },
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Cancel bill?'), findsNothing);
    expect(submits, 0);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Cancel bill?'), findsNothing);
    expect(submits, 0);
  });
}
