import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dormease/admin/payment_history_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('opens with loading, renders records, and closes',
      (tester) async {
    final result = Completer<List<Map<String, dynamic>>>();
    var requests = 0;
    await _openDialog(tester, () {
      requests++;
      return result.future;
    });

    expect(find.text('Payment history · Test Tenant'), findsOneWidget);
    expect(find.text('Loading payment history...'), findsOneWidget);
    expect(requests, 1);

    result.complete([
      {
        'amount': 1500.0,
        'rentAmount': 1500.0,
        'lateFeeAmount': 0.0,
        'method': 'GCash',
        'paymentDate': DateTime(2026, 11, 28),
        'notes': 'November rent',
      },
    ]);
    await tester.pumpAndSettle();

    expect(find.textContaining('GCash'), findsOneWidget);
    expect(find.textContaining('November rent'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentHistoryDialog), findsNothing);
  });

  testWidgets('shows an empty state for a successful empty result',
      (tester) async {
    await _openDialog(tester, () async => []);
    await tester.pumpAndSettle();

    expect(find.text('No itemized transactions'), findsOneWidget);
    expect(find.text('Could not load itemized payment records'), findsNothing);
  });

  testWidgets('shows read error and retry performs a fresh request',
      (tester) async {
    final retryResult = Completer<List<Map<String, dynamic>>>();
    var requests = 0;
    await _openDialog(tester, () {
      requests++;
      if (requests == 1) {
        return Future.error(
          FirebaseException(
              plugin: 'cloud_firestore', code: 'permission-denied'),
        );
      }
      return retryResult.future;
    });
    await tester.pumpAndSettle();

    expect(find.textContaining('permission-denied'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(requests, 2);
    expect(find.text('Loading payment history...'), findsOneWidget);

    retryResult.complete([
      {
        'amount': 250.0,
        'rentAmount': 250.0,
        'lateFeeAmount': 0.0,
        'method': 'Cash',
        'paymentDate': DateTime(2026, 11, 28),
      },
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Cash'), findsOneWidget);
    expect(requests, 2);
  });

  testWidgets('close dismisses while the initial request is loading',
      (tester) async {
    final result = Completer<List<Map<String, dynamic>>>();
    await _openDialog(tester, () => result.future);
    expect(find.text('Loading payment history...'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentHistoryDialog), findsNothing);
  });
}

Future<void> _openDialog(
  WidgetTester tester,
  Future<List<Map<String, dynamic>>> Function() loadHistory,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => PaymentHistoryDialog(
                tenantName: 'Test Tenant',
                loadHistory: loadHistory,
              ),
            ),
            child: const Text('Open history'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open history'));
  await tester.pump();
}
