import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/dashboard_metrics.dart';
import '../core/bedspace.dart';
import '../core/models.dart';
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

enum _ActivityType {
  payment,
  proof,
  maintenance,
  tenant,
  room,
  staff,
  billing,
  guest,
}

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
        _ActivityType.tenant => (
            Icons.person_outline,
            const Color(0xFF7C3AED),
            const Color(0xFFF5F3FF)
          ),
        _ActivityType.room => (
            Icons.meeting_room_outlined,
            const Color(0xFF0284C7),
            const Color(0xFFF0F9FF)
          ),
        _ActivityType.staff => (
            Icons.badge_outlined,
            const Color(0xFF0F766E),
            const Color(0xFFF0FDFA)
          ),
        _ActivityType.billing => (
            Icons.receipt_long_outlined,
            const Color(0xFFD97706),
            const Color(0xFFFFFBEB)
          ),
        _ActivityType.guest => (
            Icons.assignment_ind_outlined,
            const Color(0xFF6D28D9),
            const Color(0xFFF5F3FF)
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
  List<Bedspace> _bedspaces = [];
  bool _bedspaceInventoryLoaded = false;
  List<Bill> _bills = [];
  List<Maintenance> _repairs = [];
  List<Map<String, dynamic>> _operationalActivity = [];
  final Set<String> _loadedStreams = {};
  final Map<String, String> _streamErrors = {};
  final Map<String, StreamSubscription<dynamic>> _subs = {};
  final GlobalKey _activityKey = GlobalKey();

  void _set(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  void _subscribe<T>(String label, Stream<T> stream, void Function(T) onData) {
    _subs.remove(label)?.cancel();
    _subs[label] = stream.listen(
      (value) => _set(() {
        onData(value);
        _loadedStreams.add(label);
        _streamErrors.remove(label);
      }),
      onError: (Object error, StackTrace stackTrace) {
        final detail = error.toString();
        if (_streamErrors[label] != detail) {
          debugPrint(
              '[Admin dashboard][$label] Stream failed: $detail\n$stackTrace');
          _set(() => _streamErrors[label] = detail);
        }
      },
    );
  }

  void _retryFailedStreams() {
    for (final label in _streamErrors.keys.toList()) {
      switch (label) {
        case 'rooms':
          _subscribe('rooms', Db.rooms(), (value) => _rooms = value);
        case 'tenants':
          _subscribe('tenants', Db.tenants(), (value) => _tenants = value);
        case 'bed reservations':
          _subscribe('bed reservations', Db.bedReservations(),
              (value) => _reservations = value);
        case 'bedspaces':
          _subscribe('bedspaces', Db.bedspaces(), (value) {
            _bedspaces = value;
            _bedspaceInventoryLoaded = true;
          });
        case 'payments':
          _subscribe('payments', Db.allBills(), (value) => _bills = value);
        case 'maintenance':
          _subscribe(
              'maintenance', Db.allMaintenance(), (value) => _repairs = value);
        case 'activity':
          _subscribe('activity', Db.adminActivity(),
              (value) => _operationalActivity = value);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _subscribe('rooms', Db.rooms(), (v) => _rooms = v);
    _subscribe('tenants', Db.tenants(), (v) => _tenants = v);
    _subscribe(
        'bed reservations', Db.bedReservations(), (v) => _reservations = v);
    _subscribe('bedspaces', Db.bedspaces(), (v) {
      _bedspaces = v;
      _bedspaceInventoryLoaded = true;
    });
    _subscribe('payments', Db.allBills(), (v) => _bills = v);
    _subscribe('maintenance', Db.allMaintenance(), (v) => _repairs = v);
    _subscribe('activity', Db.adminActivity(), (v) => _operationalActivity = v);
  }

  @override
  void dispose() {
    for (final s in _subs.values) {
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

  Widget _collectionStateCard({required bool failed}) {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          if (failed)
            const Icon(DormEaseIcons.warning, color: kWarning, size: 20)
          else
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  failed
                      ? 'Collections summary unavailable'
                      : 'Loading collection data',
                  style: const TextStyle(
                      color: kTextPrimary, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  failed
                      ? 'The billing totals could not be loaded.'
                      : 'Monthly totals will appear when billing data arrives.',
                  style: const TextStyle(color: kTextSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          if (failed)
            TextButton.icon(
              onPressed: _retryFailedStreams,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Retry'),
            ),
        ],
      ),
    );
  }

  /// Combines server-authored actions with existing bill and maintenance events.
  List<_Activity> _activities() {
    final out = <_Activity>[];
    for (final event in _operationalActivity) {
      final rawDate = event['occurredAtMillis'];
      DateTime? at;
      try {
        final parsed = rawDate.toDate();
        if (parsed is DateTime) at = parsed;
      } catch (_) {
        if (rawDate is DateTime) {
          at = rawDate;
        } else if (rawDate is num) {
          at = DateTime.fromMillisecondsSinceEpoch(rawDate.toInt());
        }
      }
      if (at == null) continue;
      final type = switch (event['subjectType']) {
        'tenant' => _ActivityType.tenant,
        'room' => _ActivityType.room,
        'staff' => _ActivityType.staff,
        'billing' => _ActivityType.billing,
        'payment' => event['type'] == 'payment_rejected'
            ? _ActivityType.proof
            : _ActivityType.payment,
        'guest_application' => _ActivityType.guest,
        _ => _ActivityType.maintenance,
      };
      out.add(_Activity(
        type,
        event['title'] is String ? event['title'] as String : 'Admin activity',
        event['description'] is String
            ? event['description'] as String
            : 'An administrative operation completed.',
        switch (event['actorRole']) {
          'staff' => 'Staff',
          'guest' => 'Guest',
          _ => 'Admin',
        },
        at,
      ));
    }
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
      if (_operationalActivity.any((event) =>
          event['subjectType'] == 'maintenance' &&
          event['subjectId'] == m.id)) {
        continue;
      }
      final at = m.resolvedAt ?? m.createdAt;
      if (at == null) continue;
      final labels = dashboardMaintenanceActivityLabels(m.status, m.priority);
      final text = m.description.isEmpty ? m.category : m.description;
      final badge = labels.badge;
      out.add(_Activity(_ActivityType.maintenance, labels.title,
          text.length > 90 ? '${text.substring(0, 90)}…' : text, badge, at));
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
    final roomBedspaces = {
      for (final room in _rooms)
        room.id: calculateRoomBedspaceOccupancy(
          room: room,
          tenants: _tenants,
          reservations: _reservations,
          inventory: _bedspaces,
        ),
    };
    final occupiedRooms = roomBedspaces.values
        .where((occupancy) => occupancy.assignedOrClaimed > 0)
        .length;
    final totalRooms = _rooms.length;
    final availableBedspaces = roomBedspaces.values
        .fold<int>(0, (total, room) => total + room.available);
    final roomsNeedingInventory = roomBedspaces.values
        .where((occupancy) => !occupancy.inventoryInitialized)
        .length;
    final occupancy =
        totalRooms == 0 ? 0 : (occupiedRooms / totalRooms * 100).round();

    // Keep malformed states out of the payable count; surface them separately.
    final unpaid = _bills
        .where((b) =>
            !b.isSettled && !b.isCancelled && b.state != BillState.needsReview)
        .toList();
    final needsReview = _bills
        .where((b) => !b.isCancelled && b.state == BillState.needsReview)
        .toList();
    final pendingTotal =
        unpaid.fold<double>(0, (t, b) => t + b.outstandingBalance);

    final maintenance = DashboardMaintenanceSummary.fromJobs(_repairs);
    final openRepairs = maintenance.open;

    final thisMonth = _bills
        .where((b) =>
            !b.isCancelled &&
            b.dueDate.year == now.year &&
            b.dueDate.month == now.month)
        .toList();
    final activities = _activities();
    const roomSources = ['rooms', 'tenants', 'bed reservations', 'bedspaces'];
    final roomSummaryLoaded = roomSources.every(_loadedStreams.contains);
    final roomSummaryFailed = roomSources.any(_streamErrors.containsKey);
    final paymentsLoaded = _loadedStreams.contains('payments');
    final maintenanceLoaded = _loadedStreams.contains('maintenance');
    final tenantsLoaded = _loadedStreams.contains('tenants');

    final stats = <Widget>[
      _StatTile(
        icon: Icons.groups_outlined,
        iconFg: const Color(0xFF059669),
        iconBg: const Color(0xFFE8F8F0),
        badge: totalRooms > 0 ? '$occupancy% of rooms in use' : null,
        badgeFg: const Color(0xFF059669),
        badgeBg: const Color(0xFFE8F8F0),
        value: roomSummaryLoaded ? '$occupiedRooms / $totalRooms' : '—',
        label: 'Rooms in use',
        note: !roomSummaryLoaded
            ? roomSummaryFailed
                ? 'Room occupancy could not be loaded'
                : 'Loading room occupancy…'
            : !_bedspaceInventoryLoaded
                ? 'Loading bedspace inventory…'
                : roomsNeedingInventory > 0
                    ? '$availableBedspaces bedspaces available · $roomsNeedingInventory room inventories need setup'
                    : '$availableBedspaces bedspaces currently available',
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
        value: paymentsLoaded ? '${unpaid.length}' : '—',
        label: 'Pending payments',
        note: paymentsLoaded
            ? '${pesoShort(pendingTotal)} pending collection'
            : _streamErrors.containsKey('payments')
                ? 'Billing data could not be loaded'
                : 'Loading billing data…',
        onTap: () => widget.onNavigate(4),
      ),
      if (needsReview.isNotEmpty)
        _StatTile(
          icon: Icons.rule_folder_outlined,
          iconFg: const Color(0xFF4B5563),
          iconBg: const Color(0xFFE5E7EB),
          badge: 'Review required',
          badgeFg: const Color(0xFF4B5563),
          badgeBg: const Color(0xFFE5E7EB),
          value: '${needsReview.length}',
          label: 'Bills need review',
          note:
              'Recorded balance: ${pesoShort(needsReview.fold<double>(0, (total, bill) => total + bill.outstandingBalance))}',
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
        value: maintenanceLoaded ? '$openRepairs' : '—',
        label: 'Open maintenance tickets',
        note: maintenanceLoaded
            ? '${maintenance.awaitingAction} awaiting action, ${maintenance.inProgress} in progress'
            : _streamErrors.containsKey('maintenance')
                ? 'Maintenance data could not be loaded'
                : 'Loading maintenance data…',
        onTap: () => widget.onNavigate(5),
      ),
      _StatTile(
        icon: Icons.credit_card_outlined,
        iconFg: Colors.black54,
        iconBg: const Color(0xFFF1F1F1),
        badge: 'Total',
        badgeFg: Colors.black54,
        badgeBg: const Color(0xFFF1F1F1),
        value: tenantsLoaded ? '${active.length}' : '—',
        label: 'Active tenants',
        note: tenantsLoaded
            ? 'Across ${_count(occupiedRooms, 'occupied room')}'
            : _streamErrors.containsKey('tenants')
                ? 'Tenant data could not be loaded'
                : 'Loading tenant data…',
        onTap: () => widget.onNavigate(2),
      ),
    ];

    // SingleChildScrollView (not ListView) so the activity section always exists for "View Activity" to scroll to.
    return LayoutBuilder(builder: (context, viewport) {
      final horizontalPadding = viewport.maxWidth < 600
          ? 16.0
          : viewport.maxWidth < 1000
              ? 24.0
              : 32.0;
      return SingleChildScrollView(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1480),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                  horizontalPadding, 24, horizontalPadding, 32),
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
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Some dashboard data could not load (${_streamErrors.keys.join(', ')}). The displayed figures may be incomplete.',
                                  style:
                                      const TextStyle(color: Color(0xFF9A3412)),
                                ),
                                for (final entry in _streamErrors.entries)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '${entry.key}: ${entry.value}',
                                      style: const TextStyle(
                                        color: Color(0xFF9A3412),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: _retryFailedStreams,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const Text('Retry failed data'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF9A3412),
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  _DashboardStatGrid(children: stats),
                  const SizedBox(height: 24),
                  if (!paymentsLoaded || _streamErrors.containsKey('payments'))
                    _collectionStateCard(
                        failed: _streamErrors.containsKey('payments'))
                  else
                    CollectionsCard(
                        bills: thisMonth,
                        onFullReport: () => widget.onNavigate(4)),
                  const SizedBox(height: 24),
                  Row(
                    key: _activityKey,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('RECENT ACTIVITY',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelMedium
                                    ?.copyWith(
                                      color: kTextSecondary,
                                      letterSpacing: 1,
                                    )),
                            const SizedBox(height: 4),
                            Text('Operational activity',
                                style: Theme.of(context).textTheme.titleLarge),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Icon(Icons.sync, size: 15, color: kTextSecondary),
                      const SizedBox(width: 5),
                      const Text('Live updates',
                          style:
                              TextStyle(fontSize: 12, color: kTextSecondary)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (activities.isEmpty)
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 32),
                      child: Column(
                        children: [
                          const Icon(DormEaseIcons.history,
                              size: 26, color: kTextSecondary),
                          const SizedBox(height: 10),
                          Text('No activity to show yet',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 4),
                          const Text(
                              'Tenant, room, Staff, maintenance, billing, and payment updates will appear here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: kTextSecondary, fontSize: 13)),
                        ],
                      ),
                    )
                  else
                    AppCard(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          for (var index = 0;
                              index < activities.length;
                              index++) ...[
                            _ActivityTile(activities[index]),
                            if (index != activities.length - 1)
                              const Divider(
                                  height: 1, indent: 62, endIndent: 16),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _AdminHero extends StatelessWidget {
  final VoidCallback onManageTenants, onViewActivity;
  const _AdminHero(
      {required this.onManageTenants, required this.onViewActivity});

  @override
  Widget build(BuildContext context) {
    final actions = Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: kMaroonDark,
            minimumSize: const Size(48, 44),
          ),
          onPressed: onManageTenants,
          icon: const Icon(DormEaseIcons.tenants, size: 17),
          label: const Text('Manage tenants'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: const BorderSide(color: Color(0x80FFFFFF)),
            minimumSize: const Size(48, 44),
          ),
          onPressed: onViewActivity,
          icon: const Icon(DormEaseIcons.history, size: 17),
          label: const Text('View activity'),
        ),
      ],
    );

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 720;
      final heading = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0x24FFFFFF),
              borderRadius: BorderRadius.circular(DmRadius.pill),
              border: Border.all(color: const Color(0x40FFFFFF)),
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.admin_panel_settings_outlined,
                  size: 14, color: Colors.white),
              SizedBox(width: 6),
              Text('ADMIN PORTAL',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1)),
            ]),
          ),
          const SizedBox(height: 12),
          Text('Admin Dashboard',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontSize: compact ? 25 : 30,
                  )),
          const SizedBox(height: 5),
          const Text(
            'A live overview of occupancy, collections, and maintenance work.',
            style:
                TextStyle(color: Color(0xD9FFFFFF), fontSize: 14, height: 1.4),
          ),
        ],
      );

      return Container(
        margin: const EdgeInsets.only(bottom: 22),
        padding: EdgeInsets.all(compact ? 18 : 24),
        decoration: BoxDecoration(
          color: kMaroonDark,
          borderRadius: BorderRadius.circular(DmRadius.card),
          gradient: const LinearGradient(
            colors: [kMaroonDark, kBrandRedLight],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!compact) ...[
                    heading,
                    const SizedBox(height: 18),
                    actions,
                  ] else ...[
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: 8),
                          const _HeroBuildingMark(size: 56),
                        ]),
                    const SizedBox(height: 16),
                    actions,
                  ],
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 24),
              const _HeroBuildingMark(size: 92),
            ],
          ],
        ),
      );
    });
  }
}

class _HeroBuildingMark extends StatelessWidget {
  final double size;
  const _HeroBuildingMark({required this.size});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0x1FFFFFFF),
          borderRadius: BorderRadius.circular(DmRadius.card),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Icon(Icons.apartment_rounded,
            size: size * .53, color: Colors.white),
      );
}

class _DashboardStatGrid extends StatelessWidget {
  final List<Widget> children;
  const _DashboardStatGrid({required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 1100
              ? (children.length == 4 ? 4 : 3)
              : constraints.maxWidth >= 620
                  ? 2
                  : 1;
          const gap = 12.0;
          final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children)
                SizedBox(width: width, child: child),
            ],
          );
        },
      );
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
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                    color: iconBg,
                    borderRadius: BorderRadius.circular(DmRadius.control)),
                child: Icon(icon, size: 17, color: iconFg),
              ),
              const Spacer(),
              if (badge != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: Pill(badge!, bg: badgeBg, fg: badgeFg),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontSize: 25,
                    color: kTextPrimary,
                  )),
          const SizedBox(height: 3),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 14,
                    color: kTextPrimary,
                  )),
          const SizedBox(height: 5),
          Text(note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, height: 1.4, color: kTextSecondary)),
          if (onTap != null) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('View details',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: kMaroon,
                        )),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_forward, size: 14, color: kMaroon),
              ],
            ),
          ],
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(DmRadius.control),
            ),
            child: Icon(icon, size: 17, color: fg),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 5,
                  children: [
                    Text(a.title,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontSize: 14,
                                  color: kTextPrimary,
                                )),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(DmRadius.pill),
                      ),
                      child: Text(a.badge,
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: fg)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(a.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, height: 1.4, color: kTextSecondary)),
                const SizedBox(height: 5),
                Text(_timeAgo(a.at),
                    style:
                        const TextStyle(fontSize: 11, color: kTextSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
