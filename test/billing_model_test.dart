import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/core/models.dart';

Bill bill({
  int overdueDays = 0,
  double rentPaid = 0,
  double lateFee = 0,
  double lateFeePaid = 0,
  bool hasProof = false,
  String status = 'pending',
  DateTime? dueDate,
  String? periodStart,
}) =>
    Bill(
      id: 'bill',
      tenantId: 'tenant',
      tenantName: 'Synthetic Tenant',
      roomNumber: 'QA-101',
      month: '2026-11',
      status: status,
      periodStart: periodStart,
      amount: 1000,
      rentPaid: rentPaid,
      lateFee: lateFee,
      lateFeePaid: lateFeePaid,
      overdueDays: overdueDays,
      dueDate: dueDate ?? DateTime(2026, 11, 5),
      hasProof: hasProof,
    );

void main() {
  test('bill status distinguishes due, grace, penalties, and partial payment',
      () {
    expect(bill().state, BillState.due);
    expect(bill(overdueDays: 1).state, BillState.gracePeriod);
    expect(bill(overdueDays: 7).state, BillState.gracePeriod);
    expect(bill(overdueDays: 8, lateFee: 50).state, BillState.overdue);
    expect(bill(rentPaid: 200).state, BillState.partiallyPaid);
    expect(bill(overdueDays: 8, rentPaid: 200, lateFee: 50).state,
        BillState.overduePartiallyPaid);
    expect(bill(hasProof: true).state, BillState.awaiting);
  });

  test('bill balance separates rent paid, rent due, fees, and paid total', () {
    final partial = bill(rentPaid: 600, lateFee: 100, lateFeePaid: 25);
    expect(partial.rentOutstanding, 400);
    expect(partial.lateFeeOutstanding, 75);
    expect(partial.amountPaid, 625);
    expect(partial.outstandingBalance, 475);

    final settled = bill(
      rentPaid: 1000,
      lateFee: 100,
      lateFeePaid: 100,
      status: 'paid',
    );
    expect(settled.state, BillState.paid);
    expect(settled.outstandingBalance, 0);
  });

  test('settlement state is consistent when the remaining balance reaches zero',
      () {
    final paidByBalance = bill(rentPaid: 1000, lateFee: 50, lateFeePaid: 50);
    final partiallyPaid = bill(rentPaid: 900, lateFee: 50);

    expect(paidByBalance.isPaid, isFalse,
        reason: 'The stored server status remains separately observable.');
    expect(paidByBalance.isSettled, isTrue);
    expect(paidByBalance.state, BillState.paid);
    expect(partiallyPaid.isSettled, isFalse);
    expect(openBill([paidByBalance, partiallyPaid])?.id, partiallyPaid.id);
  });

  test('unsupported bill statuses require review and cannot be marked paid',
      () {
    final unknownWithZeroBalance = bill(
      rentPaid: 1000,
      status: 'unknown',
    );
    final unknownWithBalance = bill(status: 'unknown');

    expect(unknownWithZeroBalance.isSettled, isFalse);
    expect(unknownWithZeroBalance.state, BillState.needsReview);
    expect(unknownWithBalance.state, BillState.needsReview);
    expect(unknownWithBalance.canSubmitProof, isFalse);
  });

  test('payment proof is offered only for open supported bill states', () {
    expect(bill().canSubmitProof, isTrue);
    expect(bill(status: 'partially_paid').canSubmitProof, isTrue);
    expect(bill(hasProof: true).canSubmitProof, isFalse);
    expect(bill(status: 'paid').canSubmitProof, isFalse);
    expect(bill(status: 'unknown').canSubmitProof, isFalse);
  });

  test(
      'future periods are upcoming and cancellation is retained but not payable',
      () {
    final futureDate = DateTime.now().add(const Duration(days: 3));
    final future = bill(
      dueDate: futureDate,
      periodStart:
          '${futureDate.year}-${futureDate.month.toString().padLeft(2, '0')}-${futureDate.day.toString().padLeft(2, '0')}',
    );
    final cancelled = bill(status: 'cancelled', rentPaid: 0);

    expect(future.state, BillState.upcoming);
    expect(future.canSubmitProof, isTrue);
    expect(cancelled.isCancelled, isTrue);
    expect(cancelled.state, BillState.cancelled);
    expect(cancelled.outstandingBalance, 0);
    expect(cancelled.canSubmitProof, isFalse);
    expect(openBill([cancelled]), isNull);
  });
}
