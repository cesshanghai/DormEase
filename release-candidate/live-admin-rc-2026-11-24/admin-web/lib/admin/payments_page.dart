import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/models.dart';
import '../core/payment_error_message.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_ui.dart';
import 'admin_widgets.dart';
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
  final Set<String> _busyBillActions = {};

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
    Db.refreshLateFees().catchError((_) {});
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
    final ok = await confirmDialog(
      context,
      title: 'Run Billing Cycle Check?',
      message:
          'This checks each Active tenant against their official move-in anniversary and creates a missing bill for the current individual billing period. Existing bills are preserved and matching periods are skipped.',
      yes: 'Run Check',
    );
    if (!ok) return;
    setState(() => _generating = true);
    try {
      final r = await Db.generateTenantBillingCycles();
      if (mounted) {
        final exceptions = r.exceptions
            .take(12)
            .map((item) => '• ${item['tenantName']}: ${item['reason']}')
            .join('\n');
        final remaining = r.exceptions.length - r.exceptions.take(12).length;
        await infoDialog(
            context,
            'Billing Cycle Check Complete',
            '${r.created} bills created, ${r.skipped} skipped, ${r.exceptions.length} need Admin review.'
                '${exceptions.isEmpty ? '' : '\n\n$exceptions'}'
                '${remaining > 0 ? '\n…and $remaining more.' : ''}'
                '\n\nThe daily server schedule also runs this check automatically.');
      }
    } catch (_) {
      if (mounted) {
        toast(context, 'Could not generate billing. Check your connection.');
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
            final period =
                all.where((b) => _sameMonth(b.dueDate, _view)).toList();
            final target =
                period.fold<double>(0, (s, b) => s + b.amount + b.lateFee);
            final collected =
                period.fold<double>(0, (s, b) => s + b.verifiedPaymentAmount);
            final pct = target <= 0
                ? 0
                : (collected / target * 100).round().clamp(0, 100);
            final awaiting =
                period.where((b) => b.state == BillState.awaiting).toList();
            final overdue = period
                .where((b) =>
                    b.state == BillState.overdue ||
                    b.state == BillState.overduePartiallyPaid)
                .toList();
            final paidLate = period.where(_paidLate).toList();
            double sumOf(List<Bill> l) =>
                l.fold<double>(0, (s, b) => s + b.outstandingBalance);

            // ---- filter + page
            final q = _search.trim().toLowerCase();
            final shown = period.where((b) {
              final okState = _filter == 'all' || b.state.name == _filter;
              final okSearch = q.isEmpty ||
                  b.tenantName.toLowerCase().contains(q) ||
                  b.roomNumber.toLowerCase().contains(q);
              return okState && okSearch;
            }).toList();
            final pages = max(1, (shown.length / _pageSize).ceil());
            final page = min(_page, pages - 1);
            final slice = shown.skip(page * _pageSize).take(_pageSize).toList();

            return ListView(
              padding: const EdgeInsets.all(32),
              children: [
                PageHero(
                  eyebrow: 'Tenant Inventory',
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
                  paidLate: paidLate,
                  lateTotal: sumOf(overdue) +
                      paidLate.fold<double>(0,
                          (total, bill) => total + bill.verifiedPaymentAmount),
                ),
                const SizedBox(height: 20),
                _filters(),
                const SizedBox(height: 16),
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
          width: 44,
          height: 44,
          decoration: BoxDecoration(
              color: kPinkBg, borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.edit_calendar_outlined,
              color: kMaroon, size: 22),
        ),
        const SizedBox(width: 14),
        const Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Monthly Billing',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              SizedBox(height: 2),
              Text(
                'Each Active tenant is billed on their official move-in anniversary. Period dates are saved on each bill.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ],
          ),
        ),
      ],
    );
    final controls = SizedBox(
      width: 190,
      child: GradientButton(
        label: _generating ? 'Checking...' : 'Run Cycle Check',
        icon: Icons.event_repeat_outlined,
        height: 46,
        onPressed: _generating ? null : _generate,
      ),
    );
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, cons) => cons.maxWidth > 1000
            ? Row(children: [
                Expanded(child: intro),
                const SizedBox(width: 16),
                controls
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [intro, const SizedBox(height: 16), controls]),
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
    required List<Bill> paidLate,
    required double lateTotal,
  }) {
    final cards = <Widget>[
      _StatCard(
        label: 'Total collected',
        value: money(collected),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
                value: pct / 100,
                minHeight: 5,
                backgroundColor: const Color(0xFFF1F1F1),
                color: kMaroon),
          ),
          const SizedBox(height: 6),
          Text('Monthly Target $pct%',
              style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      ),
      _StatCard(
        label: 'Pending verification',
        value: money(awaitingSum),
        child: _MiniChip('${awaiting.length} transactions pending',
            const Color(0xFFFEF3C7), const Color(0xFFD97706)),
      ),
      _StatCard(
        label: 'Late payments',
        value: money(lateTotal),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          _MiniChip('${overdue.length} unpaid past due · ${money(overdueSum)}',
              const Color(0xFFFFE4E6), const Color(0xFFE11D48)),
          _MiniChip('${paidLate.length} paid late', const Color(0xFFFEF3C7),
              const Color(0xFFD97706)),
        ]),
      ),
      _StatCard(
        label: 'Billing period',
        value: fmtMonth(_view),
        child: const Text('Showing bills by their saved due date',
            style: TextStyle(fontSize: 12, color: Colors.black54)),
      ),
    ];
    return LayoutBuilder(builder: (context, cons) {
      const gap = 16.0;
      final perRow = cons.maxWidth >= 1000 ? 4 : (cons.maxWidth >= 520 ? 2 : 1);
      final w = (cons.maxWidth - gap * (perRow - 1)) / perRow;
      return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final c in cards) SizedBox(width: w, child: c)]);
    });
  }

  // ------------------------------------------------------------------ filters
  Widget _filters() {
    return LayoutBuilder(
      builder: (context, cons) => Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: min(430.0, cons.maxWidth),
            child: TextField(
              onChanged: (v) => setState(() {
                _search = v;
                _page = 0;
              }),
              decoration: InputDecoration(
                hintText: 'Search by tenant or room...',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFD4D4D4))),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFD4D4D4))),
              ),
            ),
          ),
          FilterDropdown(
            value: _filter,
            items: const [
              DropdownMenuItem(value: 'all', child: Text('All Statuses')),
              DropdownMenuItem(value: 'due', child: Text('Due')),
              DropdownMenuItem(
                  value: 'gracePeriod', child: Text('Grace period')),
              DropdownMenuItem(
                  value: 'partiallyPaid', child: Text('Partially paid')),
              DropdownMenuItem(value: 'overdue', child: Text('Overdue')),
              DropdownMenuItem(
                  value: 'overduePartiallyPaid',
                  child: Text('Overdue · Partially paid')),
              DropdownMenuItem(
                  value: 'awaiting', child: Text('Awaiting verification')),
              DropdownMenuItem(value: 'paid', child: Text('Paid')),
            ],
            onChanged: (v) => setState(() {
              _filter = v ?? 'all';
              _page = 0;
            }),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _pickView,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFD4D4D4))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.calendar_today_outlined,
                    size: 16, color: Colors.black54),
                const SizedBox(width: 10),
                Text(fmtMonth(_view), style: const TextStyle(fontSize: 14)),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ table
  // Column flex: tenant, room, balance, method, due date, status, proof, actions.
  // Narrow layouts scroll instead of compressing values into crowded cells.
  static const _flex = [23, 12, 21, 8, 9, 12, 9, 16];

  Widget _table(List<Bill> slice, int total, int page, int pages,
      Map<String, Tenant> byId, List<Tenant> tenants, List<Bill> all) {
    Widget cell(int i, Widget child) => Expanded(
        flex: _flex[i],
        child:
            Padding(padding: const EdgeInsets.only(right: 12), child: child));
    Widget head(int i, String text, {bool right = false}) => cell(
          i,
          Text(
            text.toUpperCase(),
            textAlign: right ? TextAlign.right : TextAlign.left,
            style: const TextStyle(
                fontSize: 11,
                color: Colors.black45,
                letterSpacing: 0.5,
                fontWeight: FontWeight.w600),
          ),
        );

    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: LayoutBuilder(
          builder: (context, cons) {
            final width = max(cons.maxWidth, 1450.0);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        Container(
                          color: const Color(0xFFFAFAFA),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 16),
                          child: Row(children: [
                            head(0, 'Tenants'),
                            head(1, 'Room'),
                            head(2, 'Bill & balance'),
                            head(3, 'Method'),
                            head(4, 'Due date'),
                            head(5, 'Status'),
                            head(6, 'Proof'),
                            head(7, 'Actions', right: true),
                          ]),
                        ),
                        if (slice.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(40),
                            child: Text(
                                'No bills with a due date in this month.',
                                style: TextStyle(color: Colors.black54)),
                          ),
                        for (final b in slice)
                          _row(b, cell, byId[b.tenantId], tenants, all),
                      ],
                    ),
                  ),
                ),
                Container(
                  decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: kLineColor))),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 8,
                    children: [
                      Text(
                          'Showing ${slice.length} of $total payment${total == 1 ? '' : 's'}',
                          style: const TextStyle(
                              fontSize: 12.5, color: Colors.black54)),
                      PagerBar(
                          page: page,
                          pages: pages,
                          onPage: (p) => setState(() => _page = p)),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _row(Bill b, Widget Function(int, Widget) cell, Tenant? t,
      List<Tenant> tenants, List<Bill> all) {
    final canRemind = !b.isSettled && b.state != BillState.awaiting;
    final actionBusy = _busyBillActions.contains(b.id);
    final contact = t?.contactNumber;
    return Container(
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: kLineColor))),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      constraints: const BoxConstraints(minHeight: 112),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          cell(
            0,
            Row(children: [
              InitialsAvatar(b.tenantName),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.tenantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(contact == null || contact.isEmpty ? b.month : contact,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54)),
                  ],
                ),
              ),
            ]),
          ),
          cell(
            1,
            Tooltip(
              message:
                  b.roomNumber.isEmpty ? 'Room not recorded' : b.roomNumber,
              child: Text(
                b.roomNumber.isEmpty ? '-' : b.roomNumber,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                softWrap: true,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          cell(
            2,
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Rent ${money(b.amount)}  |  Paid ${money(b.rentPaid)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Rent remaining',
                        style: TextStyle(
                          fontSize: 11,
                          color: b.rentOutstanding > 0
                              ? const Color(0xFF9A3412)
                              : Colors.black54,
                        ),
                      ),
                    ),
                    Text(
                      money(b.rentOutstanding),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: b.rentOutstanding > 0
                            ? const Color(0xFF9A3412)
                            : const Color(0xFF059669),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Late fee ${money(b.lateFeeOutstanding)}  |  Total due ${money(b.outstandingBalance)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: b.lateFeeOutstanding > 0
                        ? const Color(0xFFD97706)
                        : Colors.black54,
                  ),
                ),
                SizedBox(
                  height: 16,
                  child: Text(
                    b.periodStart != null && b.periodEnd != null
                        ? 'Period ${b.periodStart} - ${b.periodEnd}'
                        : ' ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: Colors.black45),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _showPaymentHistory(b),
                  icon: const Icon(Icons.history, size: 14),
                  label: const Text('Payment history'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 20),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    textStyle: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
          cell(
            3,
            b.paymentMethod == null
                ? const Text('—', style: TextStyle(color: Colors.black38))
                : Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                          color: const Color(0xFFF1F1F1),
                          borderRadius: BorderRadius.circular(8)),
                      child: Text(b.paymentMethod!,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.black87)),
                    ),
                  ),
          ),
          cell(
            4,
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(fmtDate(b.dueDate)),
              if (b.overdueDays > 0)
                Text('${b.overdueDays} days overdue',
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFFD97706))),
            ]),
          ),
          cell(5, _status(b)),
          cell(6, _proof(b, t)),
          cell(
            7,
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (canRemind)
                ActionIcon(
                    icon: Icons.send_outlined,
                    tooltip: 'Send reminder',
                    color: const Color(0xFFF59E0B),
                    onPressed: actionBusy ? null : () => _remind(b)),
              ActionIcon(
                icon: Icons.edit_outlined,
                tooltip: b.state == BillState.awaiting
                    ? 'Review proof'
                    : (b.isSettled ? 'View payment history' : 'Record payment'),
                onPressed: actionBusy
                    ? null
                    : () => b.state == BillState.awaiting
                        ? _review(b)
                        : (b.isSettled
                            ? _showPaymentHistory(b)
                            : _openPayment(tenants, all, existing: b)),
              ),
              if (b.amountPaid == 0 && b.receiptNo == null)
                ActionIcon(
                    icon: Icons.delete_outline,
                    tooltip: 'Delete bill',
                    color: const Color(0xFFE11D48),
                    onPressed: actionBusy ? null : () => _delete(b)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _status(Bill b) {
    String? caption;
    Color captionColor = Colors.black45;
    if (b.state == BillState.overdue ||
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
          Pill('● ${b.state.label}', bg: b.state.bg, fg: b.state.fg),
          if (caption != null)
            Padding(
                padding: const EdgeInsets.only(top: 3, left: 4),
                child: Text(caption,
                    style: TextStyle(fontSize: 11, color: captionColor))),
        ]);
  }

  Widget _proof(Bill b, Tenant? t) {
    Widget link(String label, VoidCallback onTap) => Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            onTap: onTap,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.receipt_long_outlined, size: 16, color: kMaroon),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(
                      color: kMaroon,
                      fontSize: 13,
                      fontWeight: FontWeight.w500)),
            ]),
          ),
        );

    // Paid -> the auto-generated Official Receipt.
    if (b.isPaid) {
      return link(
          'View Receipt',
          () => showOfficialReceipt(context,
              bill: b,
              tenant: t,
              issuedBy: widget.admin.fullName,
              signature: widget.admin.signature));
    }
    // Waiting for the front desk -> the uploaded GCash screenshot (verify / reject).
    if (b.state == BillState.awaiting && b.proofUrl != null) {
      return link('Review Proof', () => _review(b));
    }
    return const Text('No receipt submitted',
        style: TextStyle(color: Colors.black45, fontSize: 12));
  }

  // ------------------------------------------------------------------ actions
  Future<void> _showPaymentHistory(Bill bill) async {
    try {
      final payments = await Db.billPaymentHistory(bill.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Payment history · ${bill.tenantName}'),
          content: SizedBox(
            width: 520,
            child: payments.isEmpty
                ? const Text(
                    'No itemized transactions are available for this bill.')
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: payments.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (_, index) {
                      final payment = payments[index];
                      final paidAt = parseFirestoreDate(payment['paymentDate']);
                      final amount = firestoreNumber(payment['amount']);
                      final rent = firestoreNumber(payment['rentAmount']);
                      final fee = firestoreNumber(payment['lateFeeAmount']);
                      final notes = firestoreOptionalString(payment['notes']);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                            '${money(amount)} · ${payment['method'] ?? 'Payment'}'),
                        subtitle: Text(
                          '${paidAt == null ? 'Date unavailable' : fmtDate(paidAt)}\n'
                          'Rent: ${money(rent)} · Late fee: ${money(fee)}'
                          '${notes?.trim().isNotEmpty == true ? '\n$notes' : ''}',
                        ),
                        isThreeLine: true,
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        toast(context, 'Could not load this bill’s payment history.');
      }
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

  Future<void> _delete(Bill b) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete this bill?',
      message:
          '${b.tenantName} · ${money(b.amount)} · due ${fmtDate(b.dueDate)}. This cannot be undone.',
      yes: 'Delete',
      danger: true,
    );
    if (ok) {
      await _runBillAction(b, () => Db.deleteBill(b.id),
          success: 'Bill deleted.',
          failure: 'Could not delete this bill. Refresh and try again.');
    }
  }
}

// ===================================================================== small widgets

class _StatCard extends StatelessWidget {
  final String label, value;
  final Widget child;
  const _StatCard(
      {required this.label, required this.value, required this.child});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(),
              style: const TextStyle(
                  fontSize: 11, color: Colors.black45, letterSpacing: 0.5)),
          const SizedBox(height: 6),
          Text(value,
              style:
                  const TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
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
          style:
              TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w500)),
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
      double.tryParse(_amount.text.replaceAll(',', '').trim()) ?? 0;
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
    if (_amountValue <= 0) {
      return setState(() => _error = 'Enter the amount received.');
    }
    final existing = widget.existing;
    if (existing != null && _amountValue > existing.outstandingBalance) {
      return setState(() => _error =
          'Amount exceeds the remaining balance of ${money(existing.outstandingBalance)}.');
    }
    if (_amountValue * 100 != (_amountValue * 100).roundToDouble()) {
      return setState(() => _error = 'Enter no more than two decimal places.');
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
        amount: _amountValue,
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
