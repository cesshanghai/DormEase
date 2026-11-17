import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_widgets.dart';

/// "1 suite" / "2 suites" (fixes "1 suites currently open").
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
  List<Bill> _bills = [];
  List<Maintenance> _repairs = [];
  final List<StreamSubscription<dynamic>> _subs = [];
  final GlobalKey _activityKey = GlobalKey();

  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  @override
  void initState() {
    super.initState();
    _subs
        .add(Db.rooms().listen((v) => _set(() => _rooms = v), onError: (_) {}));
    _subs.add(
        Db.tenants().listen((v) => _set(() => _tenants = v), onError: (_) {}));
    _subs.add(
        Db.allBills().listen((v) => _set(() => _bills = v), onError: (_) {}));
    _subs.add(Db.allMaintenance()
        .listen((v) => _set(() => _repairs = v), onError: (_) {}));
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

    final paid = _bills.where((b) => b.isPaid).toList()
      ..sort((a, b) =>
          (b.paymentDate ?? b.dueDate).compareTo(a.paymentDate ?? a.dueDate));
    for (final b in paid.take(6)) {
      final method = (b.paymentMethod ?? '').trim();
      final late = b.lateFee > 0 ? ' (incl. ${money(b.lateFee)} late fee)' : '';
      out.add(_Activity(
        _ActivityType.payment,
        'Payment Verified: Room ${room(b.roomNumber)} (${who(b.tenantName)})',
        '${method.isEmpty ? 'Payment' : '$method payment'} of ${money(b.amount)} recorded$late.',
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
        '${money(b.amount)} is waiting for verification.',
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
      final title = m.status == 'resolved'
          ? 'Maintenance Resolved'
          : m.status == 'in_progress'
              ? 'Maintenance In Progress'
              : 'New Maintenance Request';
      final text = m.description.isEmpty ? m.category : m.description;
      final badge = m.priority == 'urgent'
          ? 'Urgent Repair'
          : m.status == 'resolved'
              ? 'Resolved'
              : m.status == 'in_progress'
                  ? 'In Progress'
                  : 'Pending';
      out.add(_Activity(_ActivityType.maintenance, title,
          text.length > 90 ? '${text.substring(0, 90)}…' : text, badge, at));
    }

    final checkins = _tenants
        .where((t) =>
            t.moveInDate != null &&
            !t.moveInDate!.isAfter(now) &&
            (t.roomNumber ?? '').isNotEmpty)
        .toList()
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

    // Rooms that really have an active resident in them.
    final roomIds = _rooms.map((r) => r.id).toSet();
    final occupiedRooms = active
        .map((t) => t.roomId)
        .whereType<String>()
        .where(roomIds.contains)
        .toSet()
        .length;
    final totalRooms = _rooms.length;
    final openRooms = totalRooms - occupiedRooms;
    final occupancy =
        totalRooms == 0 ? 0 : (occupiedRooms / totalRooms * 100).round();

    // Pending = every bill that is not paid yet (due, overdue or waiting for verification).
    final unpaid = _bills.where((b) => !b.isPaid).toList();
    final pendingTotal = unpaid.fold<double>(0, (t, b) => t + b.amount);

    final pendingRepairs = _repairs
        .where((m) => m.status != 'in_progress' && m.status != 'resolved')
        .length;
    final inProgressRepairs =
        _repairs.where((m) => m.status == 'in_progress').length;
    final openRepairs = pendingRepairs + inProgressRepairs;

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
        note: '${_count(openRooms, 'suite')} currently open',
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
        badge: pendingRepairs > 0 ? '$pendingRepairs Urgent' : null,
        badgeFg: const Color(0xFFE11D48),
        badgeBg: const Color(0xFFFFF1F2),
        value: '$openRepairs',
        label: 'Open maintenance tickets',
        note: '$pendingRepairs pending, $inProgressRepairs in progress',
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
