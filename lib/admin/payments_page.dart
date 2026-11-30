import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/billing_period.dart';
import '../core/input_validation.dart';
import '../core/models.dart';
import '../core/payment_error_message.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_ui.dart';
import 'admin_widgets.dart';
import 'cancel_bill_dialog.dart';
import 'payment_history_dialog.dart';
import 'receipt_dialog.dart';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
bool _sameMonth(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month;
bool _paidLate(Bill b) => b.isSettled && b.overdueDays > 7;
String _amt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

class PaymentsPage extends StatefulWidget {
  final AppUser admin;
  const PaymentsPage({super.key, required this.admin});
  @override
  State<PaymentsPage> createState() => _PaymentsPageState();
}

class _PaymentsPageState extends State<PaymentsPage> {
  static const _pageSize = 8;

  String _filter = 'all'; // all | due | overdue | awaiting | paid
  String _search = '';
  int _page = 0;
  late DateTime _view; // table + stats month
  bool _generating = false;
  bool _refreshingLateFees = false;
  ({
    int created,
    int skipped,
    List<Map<String, String>> exceptions,
    int cancelled,
    String month,
  })? _cycleResult;
  String? _cycleError;
  final ScrollController _tableScroll = ScrollController();
  final Set<String> _busyBillActions = {};
  final Set<String> _loadingPaymentHistory = {};

  Future<void> _refreshLateFees() async {
    if (!mounted || _refreshingLateFees) return;
    _refreshingLateFees = true;
    try {
      await Db.refreshLateFees();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Could not refresh late fees. Displayed bill balances may be out of date.',
            ),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () {
                _refreshLateFees();
              },
            ),
          ),
        );
      }
    } finally {
      _refreshingLateFees = false;
    }
  }

  Future<void> _runBillAction(Bill bill, Future<void> Function() action,
      {required String success, required String failure}) async {
    if (!mounted || !_busyBillActions.add(bill.id)) return;
    setState(() {});
    try {
      await action();
      if (mounted) toast(context, success);
    } catch (_) {
      if (mounted) toast(context, failure);
    } finally {
      _busyBillActions.remove(bill.id);
      if (mounted) setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _view = DateTime(now.year, now.month);
    _refreshLateFees();
  }

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  Future<DateTime?> _pickDay(DateTime initial, {String? help}) =>
      showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(2024),
        lastDate: DateTime(2036),
        helpText: help,
      );

  Future<void> _pickView() async {
    final d = await _pickDay(_view, help: 'Pick any day in the month to show');
    if (d != null) {
      setState(() {
        _view = DateTime(d.year, d.month);
        _page = 0;
      });
    }
  }

  Future<void> _generate() async {
    if (_generating) return;
    setState(() {
      _generating = true;
      _cycleError = null;
    });
    try {
      final month = '${_view.year}-${_view.month.toString().padLeft(2, '0')}';
      final preview = await Db.previewTenantBillingCycles(month);
      if (!mounted) return;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (_) => _BillingCyclePreviewDialog(
          month: month,
          preview: preview,
        ),
      );
      if (confirm != true || !mounted) return;
      final generated = await Db.generateTenantBillingCycles(
        targetMonth: month,
        previewFingerprint: preview['fingerprint'] as String,
      );
      if (mounted) {
        final rawExceptions =
            (generated['exceptionDetails'] as List? ?? const [])
                .whereType<Map>()
                .map((item) => <String, String>{
                      'tenantName': item['tenantName']?.toString() ?? 'Tenant',
                      'reason': item['reason']?.toString() ?? 'Needs review.',
                    })
                .toList();
        setState(() => _cycleResult = (
              created: (generated['created'] as num).toInt(),
              skipped: (generated['skipped'] as num).toInt(),
              exceptions: rawExceptions,
              cancelled: (generated['cancelledPeriods'] as num? ?? 0).toInt(),
              month: month,
            ));
      }
    } on FirebaseFunctionsException catch (error) {
      if (mounted) {
        setState(() => _cycleError = error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'Billing cycle check failed (${error.code}). Please retry.');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() => _cycleError =
            'Billing preview or generation timed out. Refresh the page before retrying.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _cycleError =
            'Billing cycle check failed. Check the connection and retry.');
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _openPayment(List<Tenant> tenants, List<Bill> bills,
      {Bill? existing}) async {
    final List<Room> rooms;
    try {
      rooms = await Db.rooms().first;
    } catch (_) {
      if (mounted) toast(context, 'Could not load rooms for this payment.');
      return;
    }
    if (!mounted) return;
    if (existing != null && !tenants.any((t) => t.id == existing.tenantId)) {
      toast(context, 'Tenant record not found.');
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ManualPaymentDialog(
        tenants: tenants,
        bills: bills,
        rooms: rooms,
        existing: existing,
      ),
    );
    if (saved == true && mounted) {
      toast(context, 'Payment recorded and marked as Paid.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Bill>>(
      stream: Db.allBills(),
      builder: (context, snap) {
        return StreamBuilder<List<Tenant>>(
          stream: Db.tenants(),
          builder: (context, tSnap) {
            if (snap.hasError || tSnap.hasError) {
              return const Center(child: Text('Could not load payments.'));
            }
            if (!snap.hasData || !tSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = snap.data!;
            final tenants = tSnap.data!;
            final byId = {for (final t in tenants) t.id: t};

            // ---- period (month shown in the table and the stat cards)
            final period = all
                .where((bill) => _sameMonth(
                      billingPeriodMonth(
                        periodStart: bill.periodStart,
                        legacyMonth: bill.month,
                        dueDate: bill.dueDate,
                      ),
                      _view,
                    ))
                .toList();
            final billablePeriod =
                period.where((bill) => !bill.isCancelled).toList();
            final tenantsWithBillsInView =
                billablePeriod.map((bill) => bill.tenantId).toSet();
            final activeTenantCount =
                tenants.where((tenant) => tenant.status == 'active').length;
            final activeWithoutBillInView = tenants
                .where((tenant) =>
                    tenant.status == 'active' &&
                    !tenantsWithBillsInView.contains(tenant.id))
                .length;
            final target = billablePeriod.fold<double>(
                0, (s, b) => s + b.amount + b.lateFee);
            final collected = billablePeriod.fold<double>(
                0, (s, b) => s + b.verifiedPaymentAmount);
            final pct = target <= 0
                ? 0
                : (collected / target * 100).round().clamp(0, 100);
            final awaiting = billablePeriod
                .where((b) => b.state == BillState.awaiting)
                .toList();
            final overdue = billablePeriod
                .where((b) =>
                    b.state == BillState.overdue ||
                    b.state == BillState.overduePartiallyPaid)
                .toList();
            final needsReview = billablePeriod
                .where((b) => b.state == BillState.needsReview)
                .toList();
            final paidLate = billablePeriod.where(_paidLate).toList();
            double sumOf(List<Bill> l) =>
                l.fold<double>(0, (s, b) => s + b.outstandingBalance);

            // ---- filter + page
            final q = _search.trim().toLowerCase();
            final shown = period.where((b) {
              final okState = _filter == 'all' || b.state.name == _filter;
              final currentRoom = byId[b.tenantId]?.roomNumber ?? b.roomNumber;
              final okSearch = q.isEmpty ||
                  b.tenantName.toLowerCase().contains(q) ||
                  currentRoom.toLowerCase().contains(q);
              return okState && okSearch;
            }).toList();
            final pages = max(1, (shown.length / _pageSize).ceil());
            final page = min(_page, pages - 1);
            final slice = shown.skip(page * _pageSize).take(_pageSize).toList();

            return ListView(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 700 ? 16 : 24,
              ),
              children: [
                PageHero(
                  eyebrowIcon: DormEaseIcons.payments,
                  eyebrow: 'Finance & Collections',
                  title: 'Payments Management',
                  subtitle:
                      'Track tenant rental collections, verify payment receipts, and reconcile accounts.',
                  action: HeroButton(
                    label: 'Record Manual Payment',
                    icon: Icons.add,
                    onPressed: () => _openPayment(tenants, all),
                  ),
                ),
                _billingCard(),
                const SizedBox(height: 16),
                _stats(
                  collected: collected,
                  pct: pct,
                  awaiting: awaiting,
                  awaitingSum: sumOf(awaiting),
                  overdue: overdue,
                  overdueSum: sumOf(overdue),
                  needsReview: needsReview,
                  needsReviewSum: sumOf(needsReview),
                  paidLate: paidLate,
                  lateTotal: sumOf(overdue) +
                      paidLate.fold<double>(0,
                          (total, bill) => total + bill.verifiedPaymentAmount),
                ),
                if (activeWithoutBillInView > 0) ...[
                  const SizedBox(height: 12),
                  _BillingCoverageNote(
                    missingCount: activeWithoutBillInView,
                    activeCount: activeTenantCount,
                    month: fmtMonth(_view),
                  ),
                ],
                if (_cycleResult case final result?) ...[
                  const SizedBox(height: 12),
                  _BillingCycleResultBanner(
                    result: result,
                    onDismiss: () => setState(() => _cycleResult = null),
                  ),
                ],
                if (_cycleError case final message?) ...[
                  const SizedBox(height: 12),
                  _BillingCycleErrorBanner(
                    message: message,
                    busy: _generating,
                    onRetry: _generate,
                    onDismiss: () => setState(() => _cycleError = null),
                  ),
                ],
                const SizedBox(height: 18),
                _filters(),
                const SizedBox(height: 14),
                _table(slice, shown.length, page, pages, byId, tenants, all),
              ],
            );
          },
        );
      },
    );
  }

  // ------------------------------------------------------------------ Monthly Billing card
  Widget _billingCard() {
    final intro = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: kPinkBg,
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(Icons.edit_calendar_outlined,
              color: kMaroon, size: 20),
        ),
        const SizedBox(width: 14),
        const Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Monthly Billing',
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15.5,
                      color: kTextPrimary)),
              SizedBox(height: 2),
              Text(
                'Each Active tenant is billed on their official move-in anniversary. Period dates are saved on each bill.',
                style: TextStyle(fontSize: 13, color: kTextSecondary),
              ),
            ],
          ),
        ),
      ],
    );
    final controls = FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: kMaroonDark,
        foregroundColor: Colors.white,
        minimumSize: const Size(184, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      onPressed: _generating ? null : _generate,
      icon: _generating
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            )
          : const Icon(Icons.event_repeat_outlined, size: 18),
      label: Text(_generating ? 'Checking...' : 'Run Cycle Check'),
    );
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(
        builder: (context, cons) => cons.maxWidth > 900
            ? Row(children: [
                Expanded(child: intro),
                const SizedBox(width: 16),
                controls
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [intro, const SizedBox(height: 14), controls]),
      ),
    );
  }

  // ------------------------------------------------------------------ stat cards
  Widget _stats({
    required double collected,
    required int pct,
    required List<Bill> awaiting,
    required double awaitingSum,
    required List<Bill> overdue,
    required double overdueSum,
    required List<Bill> needsReview,
    required double needsReviewSum,
    required List<Bill> paidLate,
    required double lateTotal,
  }) {
    final cards = <Widget>[
      _StatCard(
        label: 'Total collected',
        value: money(collected),
        icon: Icons.account_balance_wallet_outlined,
        iconBg: const Color(0xFFECFDF5),
        iconFg: const Color(0xFF059669),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
                value: pct / 100,
                minHeight: 6,
                backgroundColor: const Color(0xFFF1F1F1),
                color: kMaroon),
          ),
          const SizedBox(height: 8),
          Text('Monthly Target $pct%',
              style: const TextStyle(
                  fontSize: 12.5,
                  color: kTextSecondary,
                  fontWeight: FontWeight.w500)),
        ]),
      ),
      _StatCard(
        label: 'Pending verification',
        value: money(awaitingSum),
        icon: Icons.fact_check_outlined,
        iconBg: const Color(0xFFFEF3C7),
        iconFg: const Color(0xFFD97706),
        child: _MiniChip('${awaiting.length} transactions pending',
            const Color(0xFFFEF3C7), const Color(0xFFB45309)),
      ),
      _StatCard(
        label: 'Late payments',
        value: money(lateTotal),
        icon: Icons.schedule_outlined,
        iconBg: const Color(0xFFFFE4E6),
        iconFg: const Color(0xFFE11D48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _MiniChip(
                '${overdue.length} unpaid past due · ${money(overdueSum)}',
                const Color(0xFFFFE4E6),
                const Color(0xFFBE123C)),
            const SizedBox(height: 6),
            _MiniChip('${paidLate.length} paid late', const Color(0xFFFEF3C7),
                const Color(0xFFB45309)),
          ],
        ),
      ),
      if (needsReview.isNotEmpty)
        _StatCard(
          label: 'Needs review',
          value: money(needsReviewSum),
          icon: Icons.warning_amber_outlined,
          iconBg: const Color(0xFFF3F4F6),
          iconFg: const Color(0xFF4B5563),
          child: _MiniChip(
            '${needsReview.length} unsupported bill status${needsReview.length == 1 ? '' : 'es'}',
            const Color(0xFFE5E7EB),
            const Color(0xFF374151),
          ),
        ),
      _StatCard(
        label: 'Billing period',
        value: fmtMonth(_view),
        icon: Icons.calendar_month_outlined,
        iconBg: kPinkBg,
        iconFg: kMaroon,
        child: const Text('Showing bills by their saved due date',
            style: TextStyle(fontSize: 12.5, color: kTextSecondary)),
      ),
    ];
    return LayoutBuilder(builder: (context, cons) {
      const gap = 14.0;
      final perRow = cons.maxWidth >= 1100
          ? (cards.length == 4 ? 4 : 3)
          : (cons.maxWidth >= 600 ? 2 : 1);
      final rows = <Widget>[];
      for (var i = 0; i < cards.length; i += perRow) {
        final slice = cards.skip(i).take(perRow).toList();
        rows.add(
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < slice.length; j++) ...[
                  if (j > 0) const SizedBox(width: gap),
                  Expanded(child: slice[j]),
                ],
                for (var k = slice.length; k < perRow; k++) ...[
                  const SizedBox(width: gap),
                  const Expanded(child: SizedBox.shrink()),
                ],
              ],
            ),
          ),
        );
        if (i + perRow < cards.length) {
          rows.add(const SizedBox(height: gap));
        }
      }
      return Column(children: rows);
    });
  }

  // ------------------------------------------------------------------ filters
  Widget _filters() {
    final searchField = TextField(
      onChanged: (v) => setState(() {
        _search = v;
        _page = 0;
      }),
      decoration: InputDecoration(
        hintText: 'Search by tenant or room...',
        hintStyle: const TextStyle(fontSize: 13.5, color: kTextSecondary),
        prefixIcon: const Icon(Icons.search, size: 20, color: kTextSecondary),
        isDense: true,
        filled: true,
        fillColor: const Color(0xFFFAFAFA),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kBorder)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: kBorder)),
      ),
    );

    final statusFilter = FilterDropdown(
      value: _filter,
      items: const [
        DropdownMenuItem(value: 'all', child: Text('All Statuses')),
        DropdownMenuItem(value: 'upcoming', child: Text('Upcoming')),
        DropdownMenuItem(value: 'due', child: Text('Due')),
        DropdownMenuItem(value: 'gracePeriod', child: Text('Grace period')),
        DropdownMenuItem(value: 'partiallyPaid', child: Text('Partially paid')),
        DropdownMenuItem(value: 'overdue', child: Text('Overdue')),
        DropdownMenuItem(
            value: 'overduePartiallyPaid',
            child: Text('Overdue · Partially paid')),
        DropdownMenuItem(
            value: 'awaiting', child: Text('Awaiting verification')),
        DropdownMenuItem(value: 'paid', child: Text('Paid')),
        DropdownMenuItem(value: 'cancelled', child: Text('Cancelled')),
        DropdownMenuItem(value: 'needsReview', child: Text('Needs review')),
      ],
      onChanged: (v) => setState(() {
        _filter = v ?? 'all';
        _page = 0;
      }),
    );

    final periodButton = InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: _pickView,
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: const Color(0xFFFAFAFA),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kBorder),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.calendar_today_outlined, size: 16, color: kMaroon),
          const SizedBox(width: 9),
          Text(
            fmtMonth(_view),
            style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: kTextPrimary),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.keyboard_arrow_down,
              size: 18, color: kTextSecondary),
        ]),
      ),
    );

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, cons) {
          if (cons.maxWidth >= 780) {
            return Row(
              children: [
                Expanded(child: searchField),
                const SizedBox(width: 12),
                statusFilter,
                const SizedBox(width: 12),
                periodButton,
              ],
            );
          }
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(width: cons.maxWidth, child: searchField),
              statusFilter,
              periodButton,
            ],
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------------ table
  // Grouped column flex: tenant & room, bill summary, payment & due, status, proof, actions.
  // Narrow layouts scroll horizontally or switch to cards instead of compressing cells.
  static const _flex = [23, 25, 16, 15, 11, 14];

  Widget _table(List<Bill> slice, int total, int page, int pages,
      Map<String, Tenant> byId, List<Tenant> tenants, List<Bill> all) {
    Widget cell(int i, Widget child, {bool last = false}) => Expanded(
          flex: _flex[i],
          child: Padding(
            // Align the final header and its row controls on the same inset.
            padding: EdgeInsets.only(right: last ? 12 : 16),
            child: child,
          ),
        );
    Widget head(int i, String text, {bool right = false, bool last = false}) =>
        cell(
          i,
          Text(
            text.toUpperCase(),
            textAlign: right ? TextAlign.right : TextAlign.left,
            style: const TextStyle(
              fontSize: 12,
              color: kTextSecondary,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w700,
            ),
          ),
          last: last,
        );

    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: LayoutBuilder(
          builder: (context, cons) {
            if (cons.maxWidth < 960) {
              return Column(
                children: [
                  if (slice.isEmpty)
                    _emptyPaymentList(total: total)
                  else
                    for (final bill in slice)
                      _paymentCard(bill, byId[bill.tenantId], tenants, all),
                  _tableFooter(slice.length, total, page, pages),
                ],
              );
            }
            const minimumTableWidth = 1120.0;
            final width = max(cons.maxWidth, minimumTableWidth);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (cons.maxWidth < minimumTableWidth)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Row(
                      children: [
                        Icon(Icons.swap_horiz_rounded,
                            size: 16, color: kTextSecondary),
                        SizedBox(width: 6),
                        Text(
                          'Scroll horizontally to view all columns and actions',
                          style: TextStyle(fontSize: 12, color: kTextSecondary),
                        ),
                      ],
                    ),
                  ),
                Scrollbar(
                  controller: _tableScroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                    controller: _tableScroll,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          Container(
                            decoration: const BoxDecoration(
                              color: Color(0xFFF9FAFB),
                              border:
                                  Border(bottom: BorderSide(color: kBorder)),
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 14),
                            child: Row(children: [
                              head(0, 'Tenant & Room'),
                              head(1, 'Bill Summary'),
                              head(2, 'Payment & Due'),
                              head(3, 'Status'),
                              head(4, 'Proof'),
                              head(5, 'Actions', right: true, last: true),
                            ]),
                          ),
                          if (slice.isEmpty) _emptyPaymentList(total: total),
                          for (var i = 0; i < slice.length; i++)
                            _row(slice[i], cell, byId[slice[i].tenantId],
                                tenants, all,
                                isFirst: i == 0),
                        ],
                      ),
                    ),
                  ),
                ),
                _tableFooter(slice.length, total, page, pages),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _emptyPaymentList({required int total}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 44),
        child: Column(
          children: [
            const Icon(Icons.receipt_long_outlined,
                size: 30, color: Color(0xFF98A2B3)),
            const SizedBox(height: 10),
            Text(
              total == 0 && _search.trim().isEmpty && _filter == 'all'
                  ? 'No bills are due in ${fmtMonth(_view)}. Choose another billing period above to review earlier records.'
                  : 'No bills match the current search or filters.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: kTextSecondary, fontSize: 13.5),
            ),
          ],
        ),
      );

  Widget _tableFooter(int visible, int total, int page, int pages) => Container(
        decoration: const BoxDecoration(
          color: Color(0xFFFCFCFD),
          border: Border(top: BorderSide(color: kBorder)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 8,
          children: [
            Text('Showing $visible of $total payment${total == 1 ? '' : 's'}',
                style: const TextStyle(fontSize: 13, color: kTextSecondary)),
            PagerBar(
                page: page,
                pages: pages,
                onPage: (p) => setState(() => _page = p)),
          ],
        ),
      );

  Widget _paymentCard(
      Bill bill, Tenant? tenant, List<Tenant> tenants, List<Bill> all) {
    final room = _paymentRoomLabel(tenant?.roomNumber ?? bill.roomNumber);
    final contact = tenant?.contactNumber;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: kBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            InitialsAvatar(bill.tenantName, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(bill.tenantName,
                        style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: kTextPrimary)),
                    const SizedBox(height: 2),
                    Text(contact?.isNotEmpty == true ? contact! : bill.month,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12.5, color: kTextSecondary)),
                    const SizedBox(height: 8),
                    _status(bill),
                  ]),
            ),
            if (room != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: kPinkBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  room,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: kMaroonDark),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          _mobileBalanceSummary(bill),
          const SizedBox(height: 12),
          Wrap(spacing: 18, runSpacing: 8, children: [
            _paymentMeta('Due date', fmtDate(bill.dueDate)),
            _paymentMeta('Method', bill.paymentMethod ?? '—'),
            if (bill.periodStart != null && bill.periodEnd != null)
              _paymentMeta(
                  'Billing period', '${bill.periodStart} – ${bill.periodEnd}'),
            if (bill.overdueDays > 0)
              _paymentMeta('Overdue', '${bill.overdueDays} days'),
          ]),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _proof(bill, tenant)),
              _paymentActions(bill, tenants, all),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mobileBalanceSummary(Bill bill) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFAFAFA),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kBorder),
        ),
        child: Column(children: [
          Row(children: [
            Expanded(child: _balanceLine('Rent', money(bill.amount))),
            const SizedBox(width: 14),
            Expanded(child: _balanceLine('Paid', money(bill.rentPaid))),
          ]),
          const SizedBox(height: 8),
          _balanceLine('Rent balance', money(bill.rentOutstanding)),
          const SizedBox(height: 5),
          _balanceLine('Late fee remaining', money(bill.lateFeeOutstanding)),
          const Divider(height: 16),
          _balanceLine('Total outstanding', money(bill.outstandingBalance),
              prominent: true),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 4,
              runSpacing: 2,
              children: [
                _billSummaryAction(
                  icon: Icons.receipt_long_outlined,
                  label: 'View details',
                  onPressed: () => _showBillDetails(bill),
                ),
                _billSummaryAction(
                  icon: Icons.history,
                  label: _loadingPaymentHistory.contains(bill.id)
                      ? 'Loading history...'
                      : 'Payment history',
                  onPressed: _loadingPaymentHistory.contains(bill.id)
                      ? null
                      : () => _showPaymentHistory(bill),
                  loading: _loadingPaymentHistory.contains(bill.id),
                ),
              ],
            ),
          ),
        ]),
      );

  Widget _billSummaryAction({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool loading = false,
  }) =>
      TextButton.icon(
        onPressed: onPressed,
        icon: loading
            ? const SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(icon, size: 14),
        label: Text(label),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 28),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          textStyle:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      );

  Widget _balanceLine(String label, String amount, {bool prominent = false}) =>
      Row(children: [
        Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: prominent ? 13 : 12.5,
                    color: prominent ? kTextPrimary : kTextSecondary,
                    fontWeight:
                        prominent ? FontWeight.w700 : FontWeight.w500))),
        Text(amount,
            style: TextStyle(
                fontSize: prominent ? 15 : 12.5,
                fontWeight: FontWeight.w700,
                color: prominent ? kMaroonDark : kTextPrimary)),
      ]);

  Widget _paymentMeta(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(),
              style: const TextStyle(
                  fontSize: 10.5,
                  letterSpacing: .4,
                  color: kTextSecondary,
                  fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: kTextPrimary)),
        ],
      );

  Widget _paymentAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    final enabledColor = color ?? const Color(0xFF475467);
    final foreground =
        onPressed == null ? const Color(0xFFB8C0CC) : enabledColor;
    final borderColor = color == const Color(0xFF9A3412)
        ? const Color(0xFFFECACA)
        : const Color(0xFFE5E7EB);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        enabled: onPressed != null,
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(color: borderColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 17, color: foreground),
            ),
          ),
        ),
      ),
    );
  }

  Widget _paymentActions(Bill bill, List<Tenant> tenants, List<Bill> all) {
    final canPerformPaymentAction =
        bill.status == 'pending' || bill.status == 'partially_paid';
    final canCancel = bill.status == 'pending' &&
        !bill.hasProof &&
        bill.proofUrl == null &&
        bill.amountPaid == 0 &&
        bill.receiptNo == null;
    final canRemind = canPerformPaymentAction &&
        !bill.isSettled &&
        bill.state != BillState.awaiting;
    final actionBusy = _busyBillActions.contains(bill.id);
    VoidCallback? primaryAction;
    if (!actionBusy) {
      if (bill.state == BillState.needsReview) {
        if (bill.proofUrl != null) primaryAction = () => _review(bill);
      } else if (bill.state == BillState.awaiting) {
        primaryAction = () => _review(bill);
      } else if (bill.isSettled) {
        primaryAction = () => _showPaymentHistory(bill);
      } else if (canPerformPaymentAction) {
        primaryAction = () => _openPayment(tenants, all, existing: bill);
      }
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (actionBusy)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (canRemind)
          _paymentAction(
              icon: Icons.send_outlined,
              tooltip: 'Send reminder',
              color: const Color(0xFFD97706),
              onPressed: actionBusy ? null : () => _remind(bill)),
        _paymentAction(
          icon: bill.isSettled
              ? Icons.history_outlined
              : bill.state == BillState.awaiting
                  ? Icons.fact_check_outlined
                  : Icons.edit_outlined,
          tooltip: bill.state == BillState.awaiting
              ? 'Review proof'
              : bill.isSettled
                  ? 'View payment history'
                  : canPerformPaymentAction
                      ? 'Record payment'
                      : 'Review unsupported bill status',
          onPressed: primaryAction,
        ),
        if (canCancel)
          _paymentAction(
              icon: Icons.block_outlined,
              tooltip: 'Cancel bill',
              color: const Color(0xFF9A3412),
              onPressed: actionBusy ? null : () => _cancel(bill)),
      ],
    );
  }

  Widget _row(Bill b, Widget Function(int, Widget, {bool last}) cell, Tenant? t,
      List<Tenant> tenants, List<Bill> all,
      {bool isFirst = false}) {
    // Use the live tenant placement for the Payments table. The bill's room
    // remains an immutable snapshot for financial/history views.
    final currentRoom = _paymentRoomLabel(t?.roomNumber ?? b.roomNumber);
    final contact = t?.contactNumber;
    final hasOutstanding = b.outstandingBalance > 0;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: isFirst ? null : const Border(top: BorderSide(color: kBorder)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ── 0: TENANT & ROOM ─────────────────────────────────────────────
          cell(
            0,
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                InitialsAvatar(b.tenantName, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        b.tenantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        contact == null || contact.isEmpty ? b.month : contact,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: kTextSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Tooltip(
                        message: currentRoom ?? 'Room not recorded',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: currentRoom != null
                                ? kPinkBg
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            currentRoom ?? 'Room —',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: currentRoom != null
                                  ? kMaroonDark
                                  : kTextSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── 1: BILL SUMMARY ──────────────────────────────────────────────
          cell(
            1,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFAFAFA),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFEEEEEE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (b.state == BillState.needsReview)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text(
                        'This bill has an unsupported status. The proof is read-only here; resolve the bill data before verifying or rejecting it.',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Rent ${money(b.amount)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: kTextPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Paid ${money(b.rentPaid)}',
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF059669),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Rent balance: ${money(b.rentOutstanding)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: b.rentOutstanding > 0
                                ? const Color(0xFF9A3412)
                                : kTextSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Late fee: ${money(b.lateFeeOutstanding)}',
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 13,
                          color: b.lateFeeOutstanding > 0
                              ? const Color(0xFFD97706)
                              : kTextSecondary,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 5),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: hasOutstanding
                          ? const Color(0xFFFFF1F2)
                          : const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Total outstanding',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: kTextPrimary,
                            ),
                          ),
                        ),
                        Text(
                          money(b.outstandingBalance),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: hasOutstanding
                                ? kMaroonDark
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 2,
                    children: [
                      _billSummaryAction(
                        icon: Icons.receipt_long_outlined,
                        label: 'View details',
                        onPressed: () => _showBillDetails(b),
                      ),
                      _billSummaryAction(
                        icon: Icons.history,
                        label: _loadingPaymentHistory.contains(b.id)
                            ? 'Loading history...'
                            : 'Payment history',
                        onPressed: _loadingPaymentHistory.contains(b.id)
                            ? null
                            : () => _showPaymentHistory(b),
                        loading: _loadingPaymentHistory.contains(b.id),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // ── 2: PAYMENT & DUE ─────────────────────────────────────────────
          cell(
            2,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fmtDate(b.dueDate),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kTextPrimary,
                  ),
                ),
                if (b.overdueDays > 0) ...[
                  const SizedBox(height: 3),
                  Text(
                    '${b.overdueDays} day${b.overdueDays == 1 ? '' : 's'} overdue',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFD97706),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                b.paymentMethod == null
                    ? const Text(
                        'Method: —',
                        style: TextStyle(fontSize: 13, color: kTextSecondary),
                      )
                    : Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          b.paymentMethod!,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: kTextPrimary,
                          ),
                        ),
                      ),
              ],
            ),
          ),

          // ── 3: STATUS ────────────────────────────────────────────────────
          cell(3, _status(b)),

          // ── 4: PROOF ─────────────────────────────────────────────────────
          cell(4, _proof(b, t)),

          // ── 5: ACTIONS ───────────────────────────────────────────────────
          cell(
            5,
            Align(
              alignment: Alignment.centerRight,
              child: _paymentActions(b, tenants, all),
            ),
            last: true,
          ),
        ],
      ),
    );
  }

  Widget _status(Bill b) {
    String? caption;
    Color captionColor = kTextSecondary;
    if (b.state == BillState.upcoming) {
      caption = 'Due ${fmtDate(b.dueDate)}';
      captionColor = const Color(0xFF6D28D9);
    } else if (b.state == BillState.overdue ||
        b.state == BillState.overduePartiallyPaid) {
      caption = '${b.daysLate} day${b.daysLate == 1 ? '' : 's'} late';
      captionColor = const Color(0xFFE11D48);
    } else if (b.state == BillState.gracePeriod) {
      caption = 'Grace period · ${b.daysLate}/7 days';
      captionColor = const Color(0xFFD97706);
    } else if (b.isSettled) {
      if (_paidLate(b)) {
        final n = b.daysLate;
        caption = 'Paid $n day${n == 1 ? '' : 's'} late';
        captionColor = const Color(0xFFD97706);
      } else {
        caption = 'Paid on time';
        captionColor = const Color(0xFF059669);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: b.state.bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration:
                    BoxDecoration(color: b.state.fg, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  b.state.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: b.state.fg,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2),
            child: Text(
              caption,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: captionColor,
              ),
            ),
          ),
      ],
    );
  }

  Widget _proof(Bill b, Tenant? t) {
    Widget link(String label, IconData icon, VoidCallback onTap) => Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: kPinkBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFCE7EA)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 15, color: kMaroon),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: kMaroonDark,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          ),
        );

    // Paid -> the auto-generated Official Receipt.
    if (b.isPaid) {
      return link(
          'View Receipt',
          Icons.receipt_long_outlined,
          () => showOfficialReceipt(context,
              bill: b,
              tenant: t,
              issuedBy: widget.admin.fullName,
              signature: widget.admin.signature));
    }
    // Waiting for the front desk -> the uploaded GCash screenshot (verify / reject).
    if (b.state == BillState.awaiting && b.proofUrl != null) {
      return link('Review Proof', Icons.fact_check_outlined, () => _review(b));
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        border: Border.all(color: kBorder),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_outlined, size: 15, color: kTextSecondary),
          SizedBox(width: 7),
          Text('No receipt',
              style: TextStyle(
                  color: kTextSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ actions
  Future<void> _showBillDetails(Bill bill) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: const Text('Bill details'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(bill.tenantName,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: kTextPrimary)),
                  const SizedBox(height: 4),
                  Text(
                    'Room ${bill.roomNumber} · ${bill.month}',
                    style: const TextStyle(fontSize: 13, color: kTextSecondary),
                  ),
                  const SizedBox(height: 14),
                  _status(bill),
                  const SizedBox(height: 16),
                  _billDetailLine('Rent', money(bill.amount)),
                  _billDetailLine('Rent paid', money(bill.rentPaid)),
                  _billDetailLine('Rent balance', money(bill.rentOutstanding)),
                  _billDetailLine('Late fee', money(bill.lateFee)),
                  _billDetailLine('Late fee paid', money(bill.lateFeePaid)),
                  _billDetailLine(
                      'Late fee remaining', money(bill.lateFeeOutstanding)),
                  const Divider(height: 20),
                  _billDetailLine(
                    'Total outstanding',
                    money(bill.outstandingBalance),
                    prominent: true,
                  ),
                  const SizedBox(height: 14),
                  _billDetailLine('Due date', fmtDate(bill.dueDate)),
                  if (bill.periodStart != null && bill.periodEnd != null)
                    _billDetailLine('Billing period',
                        '${bill.periodStart} – ${bill.periodEnd}'),
                  if (bill.paymentMethod?.isNotEmpty == true)
                    _billDetailLine('Payment method', bill.paymentMethod!),
                  if (bill.paymentDate != null)
                    _billDetailLine('Payment date', fmtDate(bill.paymentDate!)),
                  if (bill.proofSubmittedAt != null)
                    _billDetailLine(
                        'Proof submitted', fmtDate(bill.proofSubmittedAt!)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );

  Widget _billDetailLine(String label, String value,
          {bool prominent = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 13,
                      color: prominent ? kTextPrimary : kTextSecondary,
                      fontWeight:
                          prominent ? FontWeight.w700 : FontWeight.w500)),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontSize: prominent ? 15 : 13,
                      color: prominent ? kMaroonDark : kTextPrimary,
                      fontWeight:
                          prominent ? FontWeight.w700 : FontWeight.w600)),
            ),
          ],
        ),
      );

  Future<void> _showPaymentHistory(Bill bill) async {
    if (!mounted || !_loadingPaymentHistory.add(bill.id)) return;
    setState(() {});
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => PaymentHistoryDialog(
          tenantName: bill.tenantName,
          loadHistory: () => Db.billPaymentHistory(bill.id),
          onReadError: (error) {
            if (error is FirebaseException) {
              debugPrint(
                  'Payment history read failed at bills/{billId}/payments (${error.plugin}:${error.code}); project=${FirebaseFirestore.instance.app.options.projectId}.');
            } else {
              debugPrint('Payment history read failed (${error.runtimeType}).');
            }
          },
        ),
      );
    } finally {
      _loadingPaymentHistory.remove(bill.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _review(Bill b) async {
    final isAwaiting = b.state == BillState.awaiting;
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text('Proof · ${b.tenantName}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Submitted: ${money(b.proofAmount ?? b.outstandingBalance)} · '
                  'Current balance: ${money(b.outstandingBalance)} · due ${fmtDate(b.dueDate)}',
                ),
                const SizedBox(height: 12),
                if (b.proofUrl == null)
                  const Text('No image found.')
                else
                  Image.network(
                    b.proofUrl!,
                    fit: BoxFit.contain,
                    loadingBuilder: (c, child, p) => p == null
                        ? child
                        : const Padding(
                            padding: EdgeInsets.all(40),
                            child: Center(child: CircularProgressIndicator())),
                    errorBuilder: (c, e, s) =>
                        const Text('Could not load the image.'),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Close')),
          if (isAwaiting)
            TextButton(
                onPressed: () => Navigator.pop(c, 'reject'),
                child:
                    const Text('Reject', style: TextStyle(color: Colors.red))),
          if (isAwaiting)
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(90, 40), backgroundColor: kMaroon),
              onPressed: () => Navigator.pop(c, 'verify'),
              child: const Text('Verify'),
            ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'verify') {
      await _runBillAction(b, () => Db.verify(b),
          success: 'Payment proof verified. The bill balance has been updated.',
          failure: 'Could not verify this payment. Refresh and try again.');
    } else {
      await _reject(b);
    }
  }

  Future<void> _reject(Bill b) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('Reject proof'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                  'The proof is removed and the bill goes back to Due so the resident can upload again.'),
              const SizedBox(height: 12),
              TextField(
                  controller: reason,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'Reason *')),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                minimumSize: const Size(90, 40), backgroundColor: Colors.red),
            onPressed: () {
              if (reason.text.trim().isEmpty) return;
              Navigator.pop(c, true);
            },
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (ok == true) {
      final rejectionReason = reason.text.trim();
      reason.dispose();
      await _runBillAction(b, () => Db.reject(b, rejectionReason),
          success: 'Proof rejected. The bill balance is open again.',
          failure: 'Could not reject this proof. Refresh and try again.');
    } else {
      reason.dispose();
    }
  }

  Future<void> _remind(Bill b) async {
    final isLate = b.state == BillState.overdue ||
        b.state == BillState.overduePartiallyPaid;
    final message =
        'Hi ${b.tenantName.split(' ').first}, this is a friendly reminder that your rent balance of ${money(b.outstandingBalance)} '
        'for ${b.roomNumber} ${isLate ? 'is now overdue' : 'is due'}. Please settle on or before ${fmtDate(b.dueDate)}, '
        'or upload your proof of payment through the app.';
    final ok = await confirmDialog(context,
        title: 'Send Payment Reminder', message: message, yes: 'Send Reminder');
    if (!ok) return;
    await _runBillAction(b, () => Db.sendReminder(b, message),
        success: 'Reminder sent.', failure: 'Could not send the reminder.');
  }

  Future<void> _cancel(Bill b) async {
    if (!_busyBillActions.add(b.id)) return;
    setState(() {});
    try {
      final result = await showDialog<
          ({
            bool cancelled,
            bool alreadyCancelled,
          })>(
        context: context,
        builder: (_) => CancelBillDialog(
          bill: b,
          onSubmit: (reason) => Db.cancelBill(b.id, reason),
        ),
      );
      if (mounted && result != null) {
        toast(
            context,
            result.cancelled
                ? 'Bill cancelled. The selected billing period will not be regenerated.'
                : 'This bill was already cancelled.');
      }
    } finally {
      _busyBillActions.remove(b.id);
      if (mounted) setState(() {});
    }
  }
}

// ===================================================================== small widgets

class _BillingCyclePreviewDialog extends StatelessWidget {
  final String month;
  final Map<String, Object?> preview;
  const _BillingCyclePreviewDialog(
      {required this.month, required this.preview});

  List<Map<String, Object?>> _rows(String key) =>
      (preview[key] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, Object?>.from(row))
          .toList();

  @override
  Widget build(BuildContext context) {
    final eligible = _rows('eligible');
    final existing = _rows('existing');
    final cancelled = _rows('cancelled');
    final skipped = _rows('skipped');
    final review = _rows('exceptionDetails');
    final target = fmtMonth(DateTime.parse('$month-01'));
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 700, maxHeight: MediaQuery.sizeOf(context).height * .86),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: kPinkBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.event_repeat_outlined, color: kMaroon),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Billing preview · $target',
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w700)),
                    const Text(
                        'Each bill follows its tenant’s move-in anniversary.',
                        style: TextStyle(color: Color(0xFF4B5563))),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 12),
            const _CycleRuleLine(
              icon: Icons.verified_outlined,
              text:
                  'Existing bills and cancelled periods are preserved; this confirmation creates only the eligible selected-month periods.',
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [
                  _PreviewSection(
                    title: 'Eligible to create (${eligible.length})',
                    icon: Icons.add_circle_outline,
                    color: const Color(0xFF15803D),
                    rows: eligible,
                  ),
                  _PreviewSection(
                    title: 'Existing bills skipped (${existing.length})',
                    icon: Icons.check_circle_outline,
                    color: const Color(0xFF475569),
                    rows: existing,
                  ),
                  _PreviewSection(
                    title: 'Cancelled periods skipped (${cancelled.length})',
                    icon: Icons.block_outlined,
                    color: const Color(0xFF6B7280),
                    rows: cancelled,
                  ),
                  _PreviewSection(
                    title: 'Not eligible yet (${skipped.length})',
                    icon: Icons.schedule_outlined,
                    color: const Color(0xFFD97706),
                    rows: skipped,
                  ),
                  _PreviewSection(
                    title: 'Admin review required (${review.length})',
                    icon: Icons.error_outline,
                    color: const Color(0xFFB45309),
                    rows: review,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: eligible.isEmpty
                      ? null
                      : () => Navigator.pop(context, true),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(eligible.isEmpty
                      ? 'No bills to create'
                      : 'Create ${eligible.length} bill${eligible.length == 1 ? '' : 's'}'),
                ),
              ],
            ),
          ]),
        ),
      ),
    );
  }
}

class _PreviewSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<Map<String, Object?>> rows;
  const _PreviewSection({
    required this.title,
    required this.icon,
    required this.color,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color)),
            ),
          ]),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(left: 26, top: 5),
              child: Text('None',
                  style: TextStyle(fontSize: 12, color: Colors.black45)),
            )
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 6),
                child: Text(
                  '${row['tenantName'] ?? 'Tenant'}${row['periodStart'] == null ? '' : ' · ${row['periodStart']}'}'
                  '${row['dueDate'] == null ? '' : ' · due ${row['dueDate']}'}'
                  '${row['amount'] == null ? '' : ' · ${money(firestoreNumber(row['amount']))}'}'
                  '${row['reason'] == null ? '' : ' · ${row['reason']}'}',
                  style: const TextStyle(fontSize: 12, height: 1.35),
                ),
              ),
        ]),
      );
}

class _CycleRuleLine extends StatelessWidget {
  final IconData icon;
  final String text;
  const _CycleRuleLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: kMaroon),
            const SizedBox(width: 9),
            Expanded(
              child: Text(text,
                  style: const TextStyle(
                      fontSize: 13, height: 1.35, color: Color(0xFF4B5563))),
            ),
          ],
        ),
      );
}

class _BillingCycleResultBanner extends StatelessWidget {
  final ({
    int created,
    int skipped,
    List<Map<String, String>> exceptions,
    int cancelled,
    String month,
  }) result;
  final VoidCallback onDismiss;
  const _BillingCycleResultBanner(
      {required this.result, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final createdLabel = result.created == 1 ? 'bill created' : 'bills created';
    final skippedLabel =
        result.skipped == 1 ? 'tenant skipped' : 'tenants skipped';
    final reviewLabel = result.exceptions.length == 1
        ? 'requires Admin review'
        : 'require Admin review';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        border: Border.all(color: const Color(0xFFBBF7D0)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.check_circle_outline, color: Color(0xFF15803D)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    'Billing Cycle Check · ${fmtMonth(DateTime.parse('${result.month}-01'))}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: Color(0xFF166534))),
                const SizedBox(height: 4),
                Text(
                  '${result.created} $createdLabel · ${result.skipped} $skippedLabel · ${result.cancelled} cancelled period${result.cancelled == 1 ? '' : 's'} skipped · ${result.exceptions.length} $reviewLabel',
                  style: const TextStyle(color: Color(0xFF166534)),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Eligible individual billing periods were checked. Existing bills, cancellations, and payment history were preserved.',
                  style: TextStyle(
                      fontSize: 12, color: Color(0xFF4B5563), height: 1.35),
                ),
                for (final exception in result.exceptions.take(3))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${exception['tenantName'] ?? 'Tenant'}: ${exception['reason'] ?? 'Needs review.'}',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF4B5563)),
                    ),
                  ),
                if (result.exceptions.length > 3)
                  Text(
                      '+ ${result.exceptions.length - 3} more tenants need review.',
                      style: const TextStyle(
                          fontSize: 12, color: Color(0xFF4B5563))),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dismiss result',
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 19),
          ),
        ],
      ),
    );
  }
}

class _BillingCycleErrorBanner extends StatelessWidget {
  final String message;
  final bool busy;
  final VoidCallback onRetry, onDismiss;
  const _BillingCycleErrorBanner({
    required this.message,
    required this.busy,
    required this.onRetry,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7ED),
          border: Border.all(color: const Color(0xFFFED7AA)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Color(0xFFC2410C)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(message,
                  style: const TextStyle(color: Color(0xFF9A3412))),
            ),
            TextButton.icon(
              onPressed: busy ? null : onRetry,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Retry'),
            ),
            IconButton(
              tooltip: 'Dismiss error',
              onPressed: onDismiss,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      );
}

class _BillingCoverageNote extends StatelessWidget {
  final int missingCount, activeCount;
  final String month;
  const _BillingCoverageNote({
    required this.missingCount,
    required this.activeCount,
    required this.month,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, size: 18, color: Color(0xFF475569)),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                '$missingCount of $activeCount Active tenants have no bill in the selected $month view. Billing Cycle Check follows each tenant’s official move-in anniversary, requires an eligible active period and valid room/rate, and preserves existing bills.',
                style: const TextStyle(
                    color: Color(0xFF475569), fontSize: 12, height: 1.4),
              ),
            ),
          ],
        ),
      );
}

String? _paymentRoomLabel(String? value) {
  final room = value?.trim() ?? '';
  if (room.isEmpty) return null;
  final match = RegExp(r'^room\s*(.*)$', caseSensitive: false).firstMatch(room);
  return match == null ? 'Room $room' : 'Room ${match.group(1)!.trim()}';
}

class _StatCard extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color iconBg, iconFg;
  final Widget child;
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.iconBg,
    required this.iconFg,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: kTextSecondary,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: iconFg),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontSize: 25,
              color: kMaroonDark,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final String text;
  final Color bg, fg;
  const _MiniChip(this.text, this.bg, this.fg);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text('● $text',
          style: TextStyle(
              fontSize: 11.5, color: fg, fontWeight: FontWeight.w600)),
    );
  }
}

// ===================================================================== Record Manual Payment

class _ManualPaymentDialog extends StatefulWidget {
  final List<Tenant> tenants;
  final List<Bill> bills;
  final List<Room> rooms;
  final Bill? existing;
  const _ManualPaymentDialog({
    required this.tenants,
    required this.bills,
    required this.rooms,
    required this.existing,
  });

  @override
  State<_ManualPaymentDialog> createState() => _ManualPaymentDialogState();
}

class _ManualPaymentDialogState extends State<_ManualPaymentDialog> {
  final _address = TextEditingController();
  final _amount = TextEditingController();
  final _notes = TextEditingController();

  String? _tenantId;
  String?
      _billId; // the existing bill this payment settles (null -> tenant + month of the due date)
  late DateTime _payDate;
  late DateTime _due;
  String _method = 'Cash';
  Uint8List? _receipt;
  String? _receiptName;
  bool _busy = false;
  String? _error;
  String? _transactionId;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final now = _day(DateTime.now());
    _transactionId = FirebaseFirestore.instance
        .collection('bills')
        .doc('payment-request')
        .collection('payments')
        .doc()
        .id;
    _payDate = now;
    _due = DateTime(now.year, now.month, 1);
    _amount.addListener(_refresh);

    final b = widget.existing;
    if (b != null) {
      _tenantId = b.tenantId;
      _billId = b.id;
      _due = _day(b.dueDate);
      _amount.text = _amt(b.outstandingBalance);
      _method = b.paymentMethod == 'GCash' ? 'GCash' : 'Cash';
      if (b.paymentDate != null) _payDate = _day(b.paymentDate!);
      _notes.text = b.notes ?? '';
      _address.text = b.address ?? _tenant?.addressLine ?? '';
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_address, _amount, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Tenant? get _tenant {
    for (final t in widget.tenants) {
      if (t.id == _tenantId) return t;
    }
    return null;
  }

  List<Tenant> get _choices => widget.tenants
      .where((t) => t.status != 'inactive' || t.id == _tenantId)
      .toList();

  void _onTenant(String? id) {
    final t = widget.tenants.where((e) => e.id == id).toList();
    if (t.isEmpty) return;
    final tenant = t.first;
    final open =
        openBill(widget.bills.where((b) => b.tenantId == tenant.id).toList());
    _address.text = tenant.addressLine;
    if (open != null) {
      _amount.text = _amt(open.outstandingBalance);
    } else {
      final room = widget.rooms.where((r) => r.id == tenant.roomId).toList();
      _amount.text = room.isEmpty ? '' : _amt(room.first.monthlyRate);
    }
    setState(() {
      _tenantId = tenant.id;
      _billId = open?.id;
      if (open != null) {
        _due = _day(open.dueDate);
      } else {
        final now = DateTime.now();
        _due = DateTime(now.year, now.month, 1);
      }
      _error = null;
    });
  }

  double get _amountValue =>
      InputValidation.positiveMoneyAmount(
        _amount.text.replaceAll(',', ''),
      ) ??
      0;
  double get _total => _amountValue;

  Future<void> _pickDate(DateTime initial, ValueChanged<DateTime> set) async {
    final d = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(2024),
        lastDate: DateTime(2036));
    if (d != null) setState(() => set(_day(d)));
  }

  Future<void> _pickReceipt() async {
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1800, imageQuality: 85);
      if (file == null) return;
      final name = file.name.toLowerCase();
      if (!(name.endsWith('.jpg') ||
          name.endsWith('.jpeg') ||
          name.endsWith('.png'))) {
        setState(() => _error = 'The receipt must be a JPG or PNG image.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        setState(() => _error = 'The receipt is larger than 5MB.');
        return;
      }
      setState(() {
        _receipt = bytes;
        _receiptName = file.name;
        _error = null;
      });
    } catch (_) {
      setState(() => _error = 'Could not open that image.');
    }
  }

  Future<void> _save() async {
    final tenant = _tenant;
    if (tenant == null) return setState(() => _error = 'Select a tenant.');
    final amount = InputValidation.positiveMoneyAmount(
      _amount.text.replaceAll(',', ''),
    );
    if (amount == null) {
      return setState(() => _error = 'Enter the amount received.');
    }
    final existing = widget.existing;
    final selectedBills =
        widget.bills.where((bill) => bill.id == _billId).toList();
    final selectedBill = selectedBills.isEmpty ? null : selectedBills.first;
    if (selectedBill?.state == BillState.needsReview) {
      return setState(() => _error =
          'This bill has an unsupported status. Review it before recording a payment.');
    }
    if (existing != null && amount > existing.outstandingBalance) {
      return setState(() => _error =
          'Amount exceeds the remaining balance of ${money(existing.outstandingBalance)}.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      String? url;
      if (_receipt != null) {
        url = await CloudinaryService.uploadImage(_receipt!,
            folder: 'dormease/receipts',
            filename: _receiptName ?? 'receipt.jpg');
      }
      await Db.recordManualPayment(
        tenant: tenant,
        amount: amount,
        dueDate: _due,
        paymentDate: _payDate,
        method: _method,
        transactionId: _transactionId!,
        address: _address.text,
        notes: _notes.text,
        receiptUrl: url,
        billId: _billId,
      );
      if (mounted) Navigator.pop(context, true);
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        setState(() => _error = manualPaymentErrorMessage(e.code, e.message));
      }
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'permission-denied'
            ? 'You are not allowed to record payments.'
            : 'Could not save the payment (${e.code}).');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().contains('not configured')
            ? 'Cloudinary is not set up yet. Edit lib/core/config.dart, or save without a receipt photo.'
            : 'Could not save the payment. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ UI
  Widget _section(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Text(text,
            style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Colors.black38,
                letterSpacing: 0.8)),
      );

  Widget _two(Widget a, Widget b) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: 14),
          Expanded(child: b)
        ],
      );

  Widget _methodToggle() {
    Widget seg(String name, IconData icon) {
      final on = _method == name;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => setState(() => _method = name),
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: on ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: on
                  ? const [
                      BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 4,
                          offset: Offset(0, 1))
                    ]
                  : null,
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 17, color: on ? kMaroon : Colors.black45),
              const SizedBox(width: 8),
              Text(name,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: on ? kMaroon : Colors.black45)),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: const Color(0xFFF1F1F1),
          borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        seg('Cash', Icons.payments_outlined),
        seg('GCash', Icons.smartphone_outlined)
      ]),
    );
  }

  Widget _lateBox() {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFDE68A))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.warning_amber_rounded,
                size: 18, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  'The server applies a 7-day grace period, then ₱50 per completed penalty week. Payments reduce rent first, then late fees.',
                  style: const TextStyle(
                      color: Color(0xFFB45309),
                      fontSize: 13,
                      fontWeight: FontWeight.w500)),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _receiptBox() {
    if (_receipt == null) {
      return DashedBox(
        onTap: _busy ? null : _pickReceipt,
        child: Row(children: [
          const Icon(Icons.upload_outlined, size: 20, color: Colors.black45),
          const SizedBox(width: 12),
          Text(
              widget.existing?.proofUrl != null
                  ? 'Click to replace the receipt (JPG or PNG, up to 5MB)'
                  : 'Click to upload (JPG or PNG, up to 5MB)',
              style: const TextStyle(color: Colors.black54, fontSize: 14)),
        ]),
      );
    }
    return DashedBox(
      child: Row(children: [
        ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(_receipt!,
                width: 44, height: 44, fit: BoxFit.cover)),
        const SizedBox(width: 12),
        Expanded(
            child: Text(_receiptName ?? 'receipt',
                maxLines: 1, overflow: TextOverflow.ellipsis)),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Remove',
          icon: const Icon(Icons.close, size: 18),
          onPressed: _busy
              ? null
              : () => setState(() {
                    _receipt = null;
                    _receiptName = null;
                  }),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tenant = _tenant;
    final maxH = MediaQuery.of(context).size.height * 0.92;

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 580, maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ---- header
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 22, 14, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('●  FRONT DESK TRANSACTION',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: Color(0xFFE11D48))),
                        const SizedBox(height: 6),
                        Text(
                            _editing
                                ? 'Record Additional Payment'
                                : 'Record Manual Payment',
                            style: const TextStyle(
                                fontSize: 22, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        const Text(
                            'For rent received in person, including late or overdue payments.',
                            style: TextStyle(color: Colors.black54)),
                      ],
                    ),
                  ),
                  IconButton(
                      icon: const Icon(Icons.close,
                          size: 20, color: Colors.black38),
                      onPressed: _busy ? null : () => Navigator.pop(context)),
                ],
              ),
            ),
            const Divider(height: 1, color: kLineColor),

            // ---- body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(26, 2, 26, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _section('TENANT'),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: LabeledField(
                            'Tenant *',
                            DropdownButtonFormField<String>(
                              initialValue:
                                  _choices.any((t) => t.id == _tenantId)
                                      ? _tenantId
                                      : null,
                              isExpanded: true,
                              decoration: fieldDecoration(enabled: !_editing),
                              hint: const Text('Select tenant',
                                  style: kHintStyle),
                              style: const TextStyle(
                                  fontSize: 14, color: Colors.black87),
                              items: [
                                for (final t in _choices)
                                  DropdownMenuItem(
                                      value: t.id,
                                      child: Text(t.fullName,
                                          overflow: TextOverflow.ellipsis))
                              ],
                              onChanged: _editing || _busy ? null : _onTenant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          flex: 2,
                          child: LabeledField(
                            'Room',
                            InputDecorator(
                              decoration: fieldDecoration(enabled: false),
                              child: Text(
                                tenant?.roomNumber == null ||
                                        tenant!.roomNumber!.isEmpty
                                    ? '—'
                                    : tenant.roomNumber!,
                                style: const TextStyle(
                                    fontSize: 14, color: Colors.black54),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    LabeledField(
                      'Address',
                      TextField(
                          controller: _address, decoration: fieldDecoration()),
                      helper:
                          'Auto-filled from the tenant record. Appears on the receipt.',
                    ),
                    _section('PAYMENT'),
                    _two(
                      LabeledField(
                          'Amount (₱) *',
                          TextField(
                              controller: _amount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: fieldDecoration(hint: '0.00'))),
                      LabeledField(
                          'Payment date *',
                          DateField(
                              text: fmtSlashDate(_payDate),
                              onTap: () =>
                                  _pickDate(_payDate, (d) => _payDate = d))),
                    ),
                    const SizedBox(height: 14),
                    _two(
                      LabeledField(
                        'Due date',
                        DateField(
                          text: fmtSlashDate(_due),
                          onTap: () => _pickDate(_due, (d) {
                            _due = d;
                            if (!_editing) {
                              _billId =
                                  null; // a new due date means a different month's bill
                            }
                          }),
                        ),
                      ),
                      LabeledField('Method', _methodToggle()),
                    ),
                    _lateBox(),
                    _section('RECEIPT & NOTES'),
                    LabeledField('Receipt photo (optional)', _receiptBox()),
                    const SizedBox(height: 14),
                    LabeledField(
                      'Notes (optional)',
                      TextField(
                          controller: _notes,
                          minLines: 3,
                          maxLines: 4,
                          decoration: fieldDecoration(
                              hint:
                                  'Paid in full for October rent at the front desk')),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      const Icon(Icons.check,
                          size: 16, color: Color(0xFF059669)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Partial or full payment. Overpayment is rejected; late fees are calculated by the server.',
                          style: const TextStyle(
                              fontSize: 12.5, color: Color(0xFF059669)),
                        ),
                      ),
                    ]),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style:
                              const TextStyle(color: Colors.red, fontSize: 13)),
                    ],
                  ],
                ),
              ),
            ),

            // ---- footer
            const Divider(height: 1, color: kLineColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 14, 26, 18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('AMOUNT RECEIVED',
                            style: TextStyle(
                                fontSize: 11,
                                color: Colors.black38,
                                letterSpacing: 0.6,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(money(_total),
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: kMaroonDark)),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(96, 48),
                      foregroundColor: Colors.black87,
                      side: const BorderSide(color: Color(0xFFD4D4D4)),
                    ),
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 170,
                    child: GradientButton(
                        label: 'Save Payment',
                        icon: Icons.check_circle_outline,
                        busy: _busy,
                        onPressed: _busy ? null : _save),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
