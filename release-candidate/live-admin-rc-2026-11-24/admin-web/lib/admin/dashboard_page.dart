import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/dashboard_metrics.dart';
import '../core/models.dart';
import '../core/room_bed_integrity.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_widgets.dart';

/// Builds a singular/plural count for dashboard summaries.
String _count(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

String _timeAgo(DateTime t) {
  final secs = DateTime.now().difference(t).inSeconds;
  if (secs < 60) return 'Just now';
  if (secs < 3600) return '${secs ~/ 60} mins ago';
  if (secs < 86400) return '${secs ~/ 3600} hours ago';
  if (secs < 86400 * 30) return '${secs ~/ 86400} days ago';
  return DateFormat('MMM d, yyyy').format(t);
}

enum _ActivityType { payment, proof, maintenance, checkin }

class _Activity {
  final _ActivityType type;
  final String title, body, badge;
  final DateTime at;
  const _Activity(this.type, this.title, this.body, this.badge, this.at);

  (IconData, Color, Color) get style => switch (type) {
        _ActivityType.payment => (
            Icons.check_circle_outline,
            const Color(0xFF059669),
            const Color(0xFFECFDF5)
          ),
        _ActivityType.proof => (
            Icons.access_time,
            const Color(0xFFD97706),
            const Color(0xFFFFFBEB)
          ),
        _ActivityType.maintenance => (
            Icons.build_outlined,
            const Color(0xFFE11D48),
            const Color(0xFFFFF1F2)
          ),
        _ActivityType.checkin => (
            Icons.meeting_room_outlined,
            const Color(0xFF0284C7),
            const Color(0xFFF0F9FF)
          ),
      };
}

class DashboardPage extends StatefulWidget {
  final void Function(int index) onNavigate;
  const DashboardPage({super.key, required this.onNavigate});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  List<Room> _rooms = [];
  List<Tenant> _tenants = [];
  List<BedReservation> _reservations = [];
  List<Bill> _bills = [];
  List<Maintenance> _repairs = [];
  final Set<String> _streamErrors = {};
  final List<StreamSubscription<dynamic>> _subs = [];
  final GlobalKey _activityKey = GlobalKey();

  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void _subscribe<T>(String label, Stream<T> stream, void Function(T) onData) {
    _subs.add(stream.listen(
      (value) => _set(() {
        onData(value);
        _streamErrors.remove(label);
      }),
      onError: (Object error, StackTrace stackTrace) =>
          _set(() => _streamErrors.add(label)),
    ));
  }

  @override
  void initState() {
    super.initState();
    _subscribe('rooms', Db.rooms(), (v) => _rooms = v);
    _subscribe('tenants', Db.tenants(), (v) => _tenants = v);
    _subscribe(
        'bed reservations', Db.bedReservations(), (v) => _reservations = v);
    _subscribe('payments', Db.allBills(), (v) => _bills = v);
    _subscribe('maintenance', Db.allMaintenance(), (v) => _repairs = v);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _scrollToActivity() {
    final ctx = _activityKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    }
  }

  /// Same feed as the Laravel ActivityController: paid (6), proofs (4), maintenance (6), check-ins (5), newest 10.
  List<_Activity> _activities() {
    final now = DateTime.now();
    final out = <_Activity>[];
    String room(String r) => r.isEmpty ? '—' : r;
    String who(String n) => n.isEmpty ? 'a tenant' : n;

    final paid = _bills.where((b) => b.isSettled).toList()
      ..sort((a, b) =>
          (b.paymentDate ?? b.dueDate).compareTo(a.paymentDate ?? a.dueDate));
    for (final b in paid.take(6)) {
      final method = (b.paymentMethod ?? '').trim();
      final late = b.lateFeePaid > 0
          ? ' (including ${money(b.lateFeePaid)} in late fees)'
          : '';
      out.add(_Activity(
        _ActivityType.payment,
        'Bill Settled: Room ${room(b.roomNumber)} (${who(b.tenantName)})',
        'Total ${method.isEmpty ? 'payments' : '$method payments'} of ${money(b.amountPaid)} recorded$late.',
        method.isEmpty ? 'Settled' : '$method Settled',
        b.paymentDate ?? b.dueDate,
      ));
    }

    final proofs = _bills.where((b) => b.state == BillState.awaiting).toList()
      ..sort((a, b) => (b.proofSubmittedAt ?? b.dueDate)
          .compareTo(a.proofSubmittedAt ?? a.dueDate));
    for (final b in proofs.take(4)) {
      out.add(_Activity(
        _ActivityType.proof,
        'Payment Proof Submitted: Room ${room(b.roomNumber)} (${who(b.tenantName)})',
        '${money(b.proofAmount ?? b.outstandingBalance)} is waiting for verification.',
        'Needs Review',
        b.proofSubmittedAt ?? b.dueDate,
      ));
    }

    final repairs = [..._repairs]..sort((a, b) =>
        (b.resolvedAt ?? b.createdAt ?? DateTime(2000))
            .compareTo(a.resolvedAt ?? a.createdAt ?? DateTime(2000)));
    for (final m in repairs.take(6)) {
      final at = m.resolvedAt ?? m.createdAt;
      if (at == null) continue;
      final labels = dashboardMaintenanceActivityLabels(m.status, m.priority);
      final text = m.description.isEmpty ? m.category : m.description;
      final badge = labels.badge;
      out.add(_Activity(_ActivityType.maintenance, labels.title,
          text.length > 90 ? '${text.substring(0, 90)}…' : text, badge, at));
    }

    final checkins = _tenants.where((t) => isDashboardCheckIn(t, now)).toList()
      ..sort((a, b) => b.moveInDate!.compareTo(a.moveInDate!));
    for (final t in checkins.take(5)) {
      final bed = (t.bedNumber ?? '').isEmpty ? '' : ' (Bed ${t.bedNumber})';
      out.add(_Activity(
          _ActivityType.checkin,
          'Room Assignment Completed',
          '${t.fullName} assigned to Room ${t.roomNumber}$bed.',
          'Check-in',
          t.moveInDate!));
    }

    out.sort((a, b) => b.at.compareTo(a.at));
    return out.take(10).toList();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final active = _tenants.where((t) => t.status == 'active').toList();

    // Match Rooms Management: protected tenants and persisted reservations
    // all count toward room occupancy.
    int assignments(Room room) => roomAssignmentCount(
          roomId: room.id,
          tenants: _tenants,
          reservations: _reservations,
        );
    final occupiedRooms = _rooms.where((room) => assignments(room) > 0).length;
    final totalRooms = _rooms.length;
    final openRooms = _rooms
        .where((room) => room.status == 'available' && assignments(room) == 0)
        .length;
    final occupancy =
        totalRooms == 0 ? 0 : (occupiedRooms / totalRooms * 100).round();

    // Pending = every bill that is not paid yet (due, overdue or waiting for verification).
    final unpaid = _bills.where((b) => !b.isSettled).toList();
    final pendingTotal =
        unpaid.fold<double>(0, (t, b) => t + b.outstandingBalance);

    final maintenance = DashboardMaintenanceSummary.fromJobs(_repairs);
    final openRepairs = maintenance.open;

    final thisMonth = _bills
        .where(
            (b) => b.dueDate.year == now.year && b.dueDate.month == now.month)
        .toList();
    final activities = _activities();

    final stats = <Widget>[
      _StatTile(
        icon: Icons.groups_outlined,
        iconFg: const Color(0xFF059669),
        iconBg: const Color(0xFFE8F8F0),
        badge: totalRooms > 0 ? '$occupancy% Occupied' : null,
        badgeFg: const Color(0xFF059669),
        badgeBg: const Color(0xFFE8F8F0),
        value: '$occupiedRooms / $totalRooms',
        label: 'Rooms occupied',
        note: '${_count(openRooms, 'room')} currently available',
        onTap: () => widget.onNavigate(1),
      ),
      _StatTile(
        icon: Icons.receipt_long_outlined,
        iconFg: const Color(0xFFD97706),
        iconBg: const Color(0xFFFEF3C7),
        badge: unpaid.isEmpty ? 'All clear' : 'Action Req.',
        badgeFg:
            unpaid.isEmpty ? const Color(0xFF059669) : const Color(0xFFD97706),
        badgeBg:
            unpaid.isEmpty ? const Color(0xFFE8F8F0) : const Color(0xFFFEF3C7),
        value: '${unpaid.length}',
        label: 'Pending payments',
        note: '${pesoShort(pendingTotal)} pending collection',
        onTap: () => widget.onNavigate(4),
      ),
      _StatTile(
        icon: Icons.build_outlined,
        iconFg: const Color(0xFFE11D48),
        iconBg: const Color(0xFFFFF1F2),
        badge: maintenance.urgentOpen > 0
            ? '${maintenance.urgentOpen} Urgent'
            : null,
        badgeFg: const Color(0xFFE11D48),
        badgeBg: const Color(0xFFFFF1F2),
        value: '$openRepairs',
        label: 'Open maintenance tickets',
        note:
            '${maintenance.awaitingAction} awaiting action, ${maintenance.inProgress} in progress',
        onTap: () => widget.onNavigate(5),
      ),
      _StatTile(
        icon: Icons.credit_card_outlined,
        iconFg: Colors.black54,
        iconBg: const Color(0xFFF1F1F1),
        badge: 'Total',
        badgeFg: Colors.black54,
        badgeBg: const Color(0xFFF1F1F1),
        value: '${active.length}',
        label: 'Active tenants',
        note: 'Across ${_count(occupiedRooms, 'occupied room')}',
        onTap: () => widget.onNavigate(2),
      ),
    ];

    // SingleChildScrollView (not ListView) so the activity section always exists for "View Activity" to scroll to.
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AdminHero(
            onManageTenants: () => widget.onNavigate(2),
            onViewActivity: _scrollToActivity,
          ),
          if (_streamErrors.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 18),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                border: Border.all(color: const Color(0xFFFED7AA)),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.warning_amber_rounded,
                      color: Color(0xFFC2410C)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Some dashboard data could not load (${_streamErrors.join(', ')}). The displayed figures may be incomplete.',
                      style: const TextStyle(color: Color(0xFF9A3412)),
                    ),
                  ),
                ],
              ),
            ),
          ],
          CardGrid(children: stats),
          const SizedBox(height: 24),
          CollectionsCard(
              bills: thisMonth, onFullReport: () => widget.onNavigate(4)),
          const SizedBox(height: 24),
          Row(
            key: _activityKey,
            children: const [
              Icon(Icons.history, size: 18, color: kMaroon),
              SizedBox(width: 8),
              Text('Recent Operational Activity',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18)),
              Spacer(),
              Text('Updates automatically',
                  style: TextStyle(fontSize: 11, color: Colors.black45)),
            ],
          ),
          const SizedBox(height: 12),
          if (activities.isEmpty)
            const AppCard(
              padding: EdgeInsets.all(28),
              child: Center(
                  child: Text(
                      'No activity yet. Payments, maintenance requests and room assignments will show here.',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(color: Color(0xFF9CA3AF), fontSize: 14))),
            )
          else
            for (final a in activities) _ActivityTile(a),
        ],
      ),
    );
  }
}

class _AdminHero extends StatelessWidget {
  final VoidCallback onManageTenants, onViewActivity;
  const _AdminHero(
      {required this.onManageTenants, required this.onViewActivity});

  Widget _chip(Widget child) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
            color: const Color(0x26FFFFFF),
            borderRadius: BorderRadius.circular(20)),
        child: child,
      );

  @override
  Widget build(BuildContext context) {
    const chipStyle = TextStyle(
        color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500);
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [kMaroonDark, kMaroon]),
      ),
      child: LayoutBuilder(builder: (context, cons) {
        final showArt = cons.maxWidth >= 640; // Laravel: hidden below md
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _chip(const Text('Admin Portal', style: chipStyle)),
                    _chip(Row(mainAxisSize: MainAxisSize.min, children: const [
                      Icon(Icons.circle, size: 7, color: Color(0xFF10B981)),
                      SizedBox(width: 6),
                      Text('System Online', style: chipStyle),
                    ])),
                  ]),
                  const SizedBox(height: 14),
                  const Text('Admin Dashboard',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 448),
                    child: const Text(
                        'Overview of room occupancy, collections, and tenant maintenance requests.',
                        style:
                            TextStyle(color: Color(0xCCFFFFFF), height: 1.4)),
                  ),
                  const SizedBox(height: 18),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF7A2440),
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                      ),
                      onPressed: onManageTenants,
                      child: const Text('Manage Tenants →'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0x26FFFFFF),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                      ),
                      onPressed: onViewActivity,
                      icon: const Icon(Icons.history, size: 16),
                      label: const Text('View Activity'),
                    ),
                  ]),
                ],
              ),
            ),
            if (showArt) ...[
              const SizedBox(width: 24),
              Container(
                width: 160,
                height: 160,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: Color(0x1FFFFFFF), shape: BoxShape.circle),
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: const Color(0xE6FFFFFF),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x33000000),
                          blurRadius: 16,
                          offset: Offset(0, 6))
                    ],
                  ),
                  child: const Icon(Icons.assignment_turned_in_outlined,
                      size: 40, color: kMaroon),
                ),
              ),
            ],
          ],
        );
      }),
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final Color iconFg, iconBg;
  final String? badge;
  final Color badgeFg, badgeBg;
  final String value, label, note;
  final VoidCallback? onTap;
  const _StatTile({
    required this.icon,
    required this.iconFg,
    required this.iconBg,
    this.badge,
    this.badgeFg = Colors.black54,
    this.badgeBg = const Color(0xFFF1F1F1),
    required this.value,
    required this.label,
    required this.note,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: iconBg, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: iconFg),
              ),
              const Spacer(),
              if (badge != null) Pill(badge!, bg: badgeBg, fg: badgeFg),
            ],
          ),
          const SizedBox(height: 14),
          Text(value,
              style:
                  const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 11, color: Colors.black45, letterSpacing: 0.5)),
          const SizedBox(height: 4),
          Text(note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: Colors.black54)),
        ],
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final _Activity a;
  const _ActivityTile(this.a);

  @override
  Widget build(BuildContext context) {
    final (icon, fg, bg) = a.style;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E5E5))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
              child: Icon(icon, size: 16, color: fg),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 6,
                    spacing: 8,
                    children: [
                      Text(a.title,
                          style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF171717))),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: bg,
                              borderRadius: BorderRadius.circular(20)),
                          child: Text(a.badge,
                              style: TextStyle(fontSize: 11, color: fg)),
                        ),
                        const SizedBox(width: 8),
                        Text(_timeAgo(a.at),
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF9CA3AF))),
                      ]),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(a.body,
                      style: const TextStyle(
                          fontSize: 14, color: Color(0xFF737373))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
