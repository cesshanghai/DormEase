import 'dart:convert';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/bedspace.dart';
import '../core/room_bed_integrity.dart';
import '../core/firebase_environment.dart';
import '../core/services/db.dart';
import '../portal/room_portal.dart' show showPublicRoomPreview;
import '../core/theme.dart';
import '../core/widgets.dart';
import 'add_room_dialog.dart';
import 'admin_widgets.dart';
import 'room_qr_dialog.dart';
import 'room_inventory_card.dart';

const _pageSize = 10;
const _showLegacyRoomDiagnostics =
    bool.fromEnvironment('DORMEASE_SHOW_ROOM_DIAGNOSTICS');

String _phaseRoomNumber(Object? value) =>
    (value is String ? value : '').trim().replaceFirst(
          RegExp(r'^room\s*', caseSensitive: false),
          '',
        );

String _roomActionError(Object error, String fallback) =>
    error is FirebaseFunctionsException &&
            error.message != null &&
            error.message!.trim().isNotEmpty
        ? error.message!.trim()
        : fallback;

/// Filter category for rooms with protected assignments. The status badge
/// separately describes actual occupied bedspaces.
String roomStatus(Room room, int tenantCount, {bool inventoryReady = true}) {
  if (!inventoryReady) return 'needs_review';
  if (room.capacity < 1) return 'needs_review';
  if (room.status == 'maintenance') return 'maintenance';
  if (room.status != 'available') return 'needs_review';
  return tenantCount > 0 ? 'occupied' : 'available';
}

class RoomsPage extends StatefulWidget {
  const RoomsPage({super.key});

  @override
  State<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends State<RoomsPage> {
  final _search = TextEditingController();
  final Map<String, String> _reportedStreamErrors = {};
  String _filter = 'all';
  int _page = 0;
  bool _phase1RunInProgress = false;

  void _reportStreamError(
      String streamName, Object? error, StackTrace? stackTrace) {
    if (!kDebugMode || error == null) return;
    final details = '$error\n$stackTrace';
    if (_reportedStreamErrors[streamName] == details) return;
    _reportedStreamErrors[streamName] = details;
    debugPrint('$streamName STREAM ERROR: $error');
    if (stackTrace != null) debugPrintStack(stackTrace: stackTrace);
  }

  Widget _streamState({
    required bool failed,
    String? details,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: AppCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (failed)
                const Icon(DormEaseIcons.error, color: kError, size: 25)
              else
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              const SizedBox(height: 12),
              Text(
                  failed
                      ? 'Room inventory unavailable'
                      : 'Loading room inventory',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                failed
                    ? 'Room and bedspace information could not be loaded.'
                    : 'Rooms, assignments, and bedspace availability are loading.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary, fontSize: 13),
              ),
              if (details != null) ...[
                const SizedBox(height: 8),
                Text(details,
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 11)),
              ],
              if (failed) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.refresh, size: 17),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Room>>(
      stream: Db.rooms(),
      builder: (context, rSnap) {
        return StreamBuilder<List<Tenant>>(
          stream: Db.tenants(),
          builder: (context, tSnap) {
            return StreamBuilder<List<BedReservation>>(
              stream: Db.bedReservations(),
              builder: (context, bSnap) {
                return StreamBuilder<List<Bedspace>>(
                  stream: Db.bedspaces(),
                  builder: (context, iSnap) {
                    _reportStreamError(
                        'Db.rooms()', rSnap.error, rSnap.stackTrace);
                    _reportStreamError(
                        'Db.tenants()', tSnap.error, tSnap.stackTrace);
                    _reportStreamError(
                        'Db.bedReservations()', bSnap.error, bSnap.stackTrace);
                    _reportStreamError(
                        'Db.bedspaces()', iSnap.error, iSnap.stackTrace);
                    if (rSnap.hasError ||
                        tSnap.hasError ||
                        bSnap.hasError ||
                        iSnap.hasError) {
                      final streamName = rSnap.hasError
                          ? 'Db.rooms()'
                          : tSnap.hasError
                              ? 'Db.tenants()'
                              : bSnap.hasError
                                  ? 'Db.bedReservations()'
                                  : 'Db.bedspaces()';
                      final error = rSnap.hasError
                          ? rSnap.error
                          : tSnap.hasError
                              ? tSnap.error
                              : bSnap.hasError
                                  ? bSnap.error
                                  : iSnap.error;
                      return _streamState(
                        failed: true,
                        details: kDebugMode ? '$streamName · $error' : null,
                      );
                    }
                    if (!rSnap.hasData ||
                        !tSnap.hasData ||
                        !bSnap.hasData ||
                        !iSnap.hasData) {
                      return _streamState(failed: false);
                    }
                    final rooms = rSnap.data!;
                    final tenants = tSnap.data!;
                    final reservations = bSnap.data!;
                    final inventory = iSnap.data!;
                    BedspaceOccupancy occupancy(Room room) =>
                        calculateRoomBedspaceOccupancy(
                          room: room,
                          tenants: tenants,
                          reservations: reservations,
                          inventory: inventory,
                        );
                    List<Tenant> inRoom(Room r) => tenants
                        .where((t) => t.roomId == r.id && tenantReservesBed(t))
                        .toList();
                    int assignmentCount(Room r) =>
                        occupancy(r).assignedOrClaimed;

                    final occupied =
                        rooms.where((r) => assignmentCount(r) > 0).length;
                    final avgRate = rooms.isEmpty
                        ? 0.0
                        : rooms.fold(0.0, (t, r) => t + r.monthlyRate) /
                            rooms.length;
                    final availableSlots = rooms.fold<int>(
                      0,
                      (total, room) {
                        final current = occupancy(room);
                        if (room.status != 'available' ||
                            !current.inventoryInitialized) {
                          return total;
                        }
                        return total + current.available;
                      },
                    );
                    final pct = rooms.isEmpty
                        ? 0
                        : (occupied / rooms.length * 100).round();
                    final bedspaceTotals = rooms
                        .map(occupancy)
                        .fold<({int total, int available, int needsSetup})>(
                      (total: 0, available: 0, needsSetup: 0),
                      (totals, current) => (
                        total: totals.total + current.total,
                        available: totals.available + current.available,
                        needsSetup: totals.needsSetup +
                            (current.inventoryInitialized ? 0 : 1),
                      ),
                    );

                    final q = _search.text.trim().toLowerCase();
                    final shown = rooms.where((r) {
                      if (q.isNotEmpty &&
                          !r.roomNumber.toLowerCase().contains(q)) {
                        return false;
                      }
                      return _filter == 'all' ||
                          roomStatus(
                                r,
                                assignmentCount(r),
                                inventoryReady:
                                    occupancy(r).inventoryInitialized,
                              ) ==
                              _filter;
                    }).toList();
                    final pages = (shown.length / _pageSize).ceil();
                    final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
                    final visible =
                        shown.skip(page * _pageSize).take(_pageSize).toList();

                    final pageWidth = MediaQuery.sizeOf(context).width;
                    return ListView(
                      padding: EdgeInsets.all(pageWidth < 600 ? 16 : 24),
                      children: [
                        PageHero(
                          eyebrow: 'Dorm management',
                          title: 'Rooms & Bedspaces',
                          subtitle:
                              'Review room capacity, availability, assignments, and bedspace inventory.',
                          action: HeroButton(
                              label: 'Add Room',
                              icon: Icons.add,
                              onPressed: () => _addRoom(context, rooms)),
                        ),
                        if (_showLegacyRoomDiagnostics)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.end,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () =>
                                        _showRoom4Diagnostic(context, rooms),
                                    icon: const Icon(Icons.fact_check_outlined),
                                    label: const Text('Diagnose Room 4'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _phase1RunInProgress
                                        ? null
                                        : () =>
                                            _confirmPhase1Inventory(context),
                                    icon:
                                        const Icon(Icons.inventory_2_outlined),
                                    label: const Text(
                                        'Initialize Phase 1 Inventory'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: LayoutBuilder(builder: (context, constraints) {
                            const gap = 16.0;
                            final perRow = constraints.maxWidth >= 1000
                                ? 3
                                : constraints.maxWidth >= 600
                                    ? 2
                                    : 1;
                            final width =
                                (constraints.maxWidth - gap * (perRow - 1)) /
                                    perRow;
                            return Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                SizedBox(
                                  width: width,
                                  child: _Summary(
                                    icon: Icons.apartment_outlined,
                                    accent: kMaroon,
                                    value: '$pct%',
                                    label: 'Rooms in use',
                                    note:
                                        '$occupied of ${rooms.length} rooms in use · ${bedspaceTotals.available} of ${bedspaceTotals.total} bedspaces available${bedspaceTotals.needsSetup > 0 ? ' · ${bedspaceTotals.needsSetup} need inventory setup' : ''}',
                                  ),
                                ),
                                SizedBox(
                                  width: width,
                                  child: _Summary(
                                    icon: Icons.payments_outlined,
                                    accent: kInfo,
                                    value: money(avgRate),
                                    label: 'Average monthly rate',
                                    note: 'Across registered units',
                                  ),
                                ),
                                SizedBox(
                                  width: width,
                                  child: _Summary(
                                    icon: Icons.bed_outlined,
                                    accent: kSuccess,
                                    value: '$availableSlots',
                                    label: 'Available slots',
                                    note:
                                        'Vacant usable bedspaces ready for assignment',
                                  ),
                                ),
                              ],
                            );
                          }),
                        ),
                        AppCard(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Room inventory',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 3),
                              Text(
                                  '${shown.length} ${shown.length == 1 ? 'room' : 'rooms'} match the current view',
                                  style: const TextStyle(
                                      color: kTextSecondary, fontSize: 12)),
                              const SizedBox(height: 14),
                              LayoutBuilder(builder: (context, constraints) {
                                final compact = constraints.maxWidth < 560;
                                final searchField = SizedBox(
                                  width: compact ? constraints.maxWidth : 320,
                                  child: TextField(
                                    controller: _search,
                                    onChanged: (_) => setState(() => _page = 0),
                                    decoration: const InputDecoration(
                                      hintText: 'Search by room number...',
                                      prefixIcon:
                                          Icon(DormEaseIcons.search, size: 18),
                                      isDense: true,
                                    ),
                                  ),
                                );
                                final statusFilter = SizedBox(
                                  width: compact ? constraints.maxWidth : 210,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: _filter,
                                    isDense: true,
                                    isExpanded: true,
                                    decoration:
                                        const InputDecoration(isDense: true),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 'all',
                                          child: Text('All statuses')),
                                      DropdownMenuItem(
                                          value: 'available',
                                          child: Text('Available')),
                                      DropdownMenuItem(
                                          value: 'occupied',
                                          child: Text('Assigned / reserved')),
                                      DropdownMenuItem(
                                          value: 'maintenance',
                                          child: Text('Maintenance')),
                                      DropdownMenuItem(
                                          value: 'needs_review',
                                          child: Text('Needs review')),
                                    ],
                                    onChanged: (v) => setState(() {
                                      _filter = v ?? 'all';
                                      _page = 0;
                                    }),
                                  ),
                                );
                                if (compact) {
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      searchField,
                                      const SizedBox(height: 12),
                                      statusFilter,
                                    ],
                                  );
                                }
                                return Wrap(
                                  spacing: 12,
                                  runSpacing: 12,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [searchField, statusFilter],
                                );
                              }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (visible.isEmpty)
                          _RoomEmptyState(
                            noRooms: rooms.isEmpty,
                            onAddRoom: () => _addRoom(context, rooms),
                            onClear: () => setState(() {
                              _search.clear();
                              _filter = 'all';
                              _page = 0;
                            }),
                          )
                        else
                          LayoutBuilder(
                            builder: (context, constraints) {
                              if (constraints.maxWidth < 1120) {
                                return _roomCards(
                                  context,
                                  rooms,
                                  visible,
                                  inRoom,
                                  reservations,
                                  tenants,
                                  inventory,
                                );
                              }
                              return _table(context, rooms, visible, inRoom,
                                  reservations, tenants, inventory);
                            },
                          ),
                        const SizedBox(height: 12),
                        _roomPagination(
                          page: page,
                          pages: pages,
                          matchingCount: shown.length,
                          visibleCount: visible.length,
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _table(
      BuildContext context,
      List<Room> all,
      List<Room> visible,
      List<Tenant> Function(Room) inRoom,
      List<BedReservation> reservations,
      List<Tenant> allTenants,
      List<Bedspace> inventory) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(DmRadius.card),
        child: LayoutBuilder(
          builder: (context, cons) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: cons.maxWidth),
              child: DataTable(
                headingRowHeight: 46,
                dataRowMinHeight: 68,
                dataRowMaxHeight: 88,
                horizontalMargin: 20,
                columnSpacing: 24,
                headingRowColor:
                    WidgetStateProperty.all(const Color(0xFFF9FAFB)),
                dividerThickness: 1,
                border: const TableBorder(
                  horizontalInside: BorderSide(color: Color(0xFFF1F1F1)),
                ),
                columns: [
                  for (final c in const [
                    'Room number',
                    'Bed spaces',
                    'Monthly rate',
                    'Assigned tenants',
                    'Status',
                    'Actions'
                  ])
                    DataColumn(
                      label: c == 'Actions'
                          ? Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: Text(c.toUpperCase(),
                                    style: const TextStyle(
                                        fontSize: 11,
                                        color: kTextSecondary,
                                        letterSpacing: 0.7,
                                        fontWeight: FontWeight.w600)),
                              ),
                            )
                          : Text(c.toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: kTextSecondary,
                                  letterSpacing: 0.7,
                                  fontWeight: FontWeight.w600)),
                    ),
                ],
                rows: [
                  for (final r in visible)
                    _row(context, all, r, inRoom(r), reservations, allTenants,
                        inventory)
                ],
                dataRowColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.hovered)
                        ? const Color(0xFFFCF7F9)
                        : null),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _roomCards(
    BuildContext context,
    List<Room> allRooms,
    List<Room> visible,
    List<Tenant> Function(Room) inRoom,
    List<BedReservation> reservations,
    List<Tenant> allTenants,
    List<Bedspace> inventory,
  ) {
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1200
          ? 3
          : constraints.maxWidth >= 620
              ? 2
              : 1;
      const gap = 14.0;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final room in visible)
            SizedBox(
              width: width,
              child: RoomInventoryCard(
                room: room,
                occupancy: calculateRoomBedspaceOccupancy(
                  room: room,
                  tenants: allTenants,
                  reservations: reservations,
                  inventory: inventory,
                ),
                residentCount: inRoom(room).length,
                onViewResidents: () =>
                    _residents(context, room, allTenants, reservations),
                onManageBedspaces: () =>
                    _manageBedspaces(context, room, allTenants, reservations),
                onShowQr: () => showRoomQrDialog(context, room),
                onPreview: () => showPublicRoomPreview(context, room.id),
                onEdit: () => _editRoom(
                    context, allRooms, room, inRoom(room), reservations),
                onDelete: () =>
                    _deleteRoom(context, room, allTenants, reservations),
              ),
            ),
        ],
      );
    });
  }

  Widget _roomPagination({
    required int page,
    required int pages,
    required int matchingCount,
    required int visibleCount,
  }) {
    final start = matchingCount == 0 ? 0 : page * _pageSize + 1;
    final end = start + visibleCount - 1;
    final caption = matchingCount == 0
        ? 'No rooms to display'
        : 'Showing $start–$end of $matchingCount matching rooms';

    return LayoutBuilder(builder: (context, constraints) {
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton.icon(
            onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
            icon: const Icon(Icons.chevron_left, size: 18),
            label: const Text('Previous'),
          ),
          Container(
            constraints: const BoxConstraints(minWidth: 36),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: kBrandTint,
              borderRadius: BorderRadius.circular(DmRadius.control),
            ),
            child: Text('${page + 1} / ${pages == 0 ? 1 : pages}',
                style: const TextStyle(
                    color: kMaroonDark, fontWeight: FontWeight.w600)),
          ),
          TextButton.icon(
            onPressed: page < pages - 1
                ? () => setState(() => _page = page + 1)
                : null,
            icon: const Icon(Icons.chevron_right, size: 18),
            label: const Text('Next'),
            iconAlignment: IconAlignment.end,
          ),
        ],
      );

      if (constraints.maxWidth < 560) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(caption,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: kTextSecondary)),
            if (pages > 1) ...[
              const SizedBox(height: 4),
              Center(child: controls),
            ],
          ],
        );
      }
      return Row(
        children: [
          Expanded(
            child: Text(caption,
                style: const TextStyle(fontSize: 12, color: kTextSecondary)),
          ),
          if (pages > 1) controls,
        ],
      );
    });
  }

  DataRow _row(
      BuildContext context,
      List<Room> all,
      Room room,
      List<Tenant> here,
      List<BedReservation> reservations,
      List<Tenant> allTenants,
      List<Bedspace> inventory) {
    final bedspaces = calculateRoomBedspaceOccupancy(
      room: room,
      tenants: allTenants,
      reservations: reservations,
      inventory: inventory,
    );
    final state = roomOccupancyVisualState(
      bedspaces,
      roomStatus: room.status,
    );
    final (label, bg, fg) = switch (state) {
      RoomOccupancyVisualState.fullyOccupied => (
          'Fully occupied',
          const Color(0xFFDCFCE7),
          const Color(0xFF15803D)
        ),
      RoomOccupancyVisualState.partiallyOccupied => (
          'Partially occupied',
          const Color(0xFFFEF3C7),
          const Color(0xFFB45309)
        ),
      RoomOccupancyVisualState.empty => (
          'Empty',
          const Color(0xFFFEE2E2),
          const Color(0xFFB91C1C)
        ),
      RoomOccupancyVisualState.maintenance => (
          'Maintenance',
          const Color(0xFFFEF3C7),
          const Color(0xFFB45309)
        ),
      RoomOccupancyVisualState.unavailable => (
          'Unavailable',
          const Color(0xFFE5E7EB),
          const Color(0xFF4B5563)
        ),
      RoomOccupancyVisualState.needsReview => (
          'Needs review',
          const Color(0xFFFEE2E2),
          const Color(0xFFB91C1C)
        ),
    };
    final bunkDescription = room.capacity.isEven
        ? '${room.capacity ~/ 2} bunks'
        : '${room.capacity ~/ 2} bunks · 1 unpaired';
    final claimed = bedspaces.assignedOrClaimed;
    final occupancyRatio = room.capacity <= 0
        ? 0.0
        : (claimed / room.capacity).clamp(0.0, 1.0).toDouble();

    Widget miniCount(String text, Color bgColor, Color fgColor) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: fgColor,
            ),
          ),
        );

    Widget framedIconAction({
      required IconData icon,
      required String tooltip,
      required VoidCallback onPressed,
      Color color = const Color(0xFF525252),
      Color borderColor = const Color(0xFFE5E5E5),
    }) =>
        Tooltip(
          message: tooltip,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: Icon(icon, size: 15, color: color),
            ),
          ),
        );

    final statusBadges = <Widget>[
      if (bedspaces.occupied > 0)
        miniCount('${bedspaces.occupied} occupied', const Color(0xFFF3F4F6),
            const Color(0xFF374151)),
      if (bedspaces.reserved > 0)
        miniCount('${bedspaces.reserved} reserved', const Color(0xFFFEF3C7),
            const Color(0xFFB45309)),
      if (bedspaces.pendingApplication > 0)
        miniCount('${bedspaces.pendingApplication} pending',
            const Color(0xFFF5F3FF), const Color(0xFF6D28D9)),
      if (bedspaces.available > 0)
        miniCount('${bedspaces.available} available', const Color(0xFFECFDF5),
            const Color(0xFF047857)),
      if (bedspaces.unavailable > 0)
        miniCount('${bedspaces.unavailable} unavailable',
            const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
    ];

    return DataRow(cells: [
      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: kBrandTint,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
              Icons.meeting_room_outlined,
              size: 17,
              color: kMaroon,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            roomDisplayName(room),
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF171717),
            ),
          ),
      ])),
      DataCell(Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${room.capacity} bedspaces · $bunkDescription',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: Color(0xFF262626),
            ),
          ),
          const SizedBox(height: 5),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 96,
                height: 5,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: occupancyRatio,
                    backgroundColor: const Color(0xFFE5E7EB),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      occupancyRatio >= 1.0 ? kSuccess : kMaroon,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$claimed/${room.capacity} used',
                style: const TextStyle(fontSize: 11, color: kTextSecondary),
              ),
            ],
          ),
        ],
      )),
      DataCell(Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            money(room.monthlyRate),
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: Color(0xFF171717),
            ),
          ),
          const Text(
            'per month',
            style: TextStyle(fontSize: 11, color: kTextSecondary),
          ),
        ],
      )),
      DataCell(
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _residents(context, room, allTenants, reservations),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final t in here.take(3))
                      Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: InitialsAvatar(t.fullName, size: 26)),
                    if (here.length > 3)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: kBrandTint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text('+${here.length - 3}',
                            style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: kMaroon)),
                      ),
                    if (here.isEmpty)
                      Text(
                        bedspaces.assignedOrClaimed == 0
                            ? 'No assignments'
                            : '${bedspaces.reserved} reserved',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black45),
                      ),
                  ],
                ),
                if (statusBadges.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: statusBadges,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      DataCell(Pill(label, bg: bg, fg: fg)),
      DataCell(
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: 'Manage bedspaces',
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w500),
                      side: const BorderSide(color: Color(0xFFD4D4D4)),
                      foregroundColor: const Color(0xFF404040),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.bed_outlined, size: 14),
                    label: const Text('Beds'),
                    onPressed: () => _manageBedspaces(
                        context, room, allTenants, reservations),
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Room QR code',
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                      side: BorderSide(color: kMaroon.withValues(alpha: 0.35)),
                      foregroundColor: kMaroon,
                      backgroundColor: kBrandTint,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.qr_code_2, size: 14),
                    label: const Text('QR'),
                    onPressed: () => showRoomQrDialog(context, room),
                  ),
                ),
                const SizedBox(width: 6),
                framedIconAction(
                  icon: Icons.visibility_outlined,
                  tooltip: 'Preview public room page',
                  onPressed: () => showPublicRoomPreview(context, room.id),
                ),
                const SizedBox(width: 4),
                framedIconAction(
                  icon: Icons.edit_outlined,
                  tooltip: 'Edit room',
                  onPressed: () =>
                      _editRoom(context, all, room, here, reservations),
                ),
                const SizedBox(width: 4),
                framedIconAction(
                  icon: Icons.delete_outline,
                  tooltip: 'Delete room',
                  color: const Color(0xFFE11D48),
                  borderColor: const Color(0xFFFFCDD2),
                  onPressed: () =>
                      _deleteRoom(context, room, allTenants, reservations),
                ),
              ],
            ),
          ),
        ),
      ),
    ]);
  }

  Future<void> _deleteRoom(BuildContext context, Room room,
      List<Tenant> tenants, List<BedReservation> reservations) async {
    final assignmentCount = roomAssignmentCount(
      roomId: room.id,
      tenants: tenants,
      reservations: reservations,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) =>
          _DeleteRoomDialog(room: room, assignmentCount: assignmentCount),
    );
    if (ok != true) return;
    try {
      await Db.deleteRoom(room.id);
      if (context.mounted) toast(context, 'Room ${room.roomNumber} deleted.');
    } catch (error) {
      if (context.mounted) {
        toast(
            context,
            _roomActionError(error,
                'Could not delete this room. Resolve its assignments or unavailable bedspaces first.'));
      }
    }
  }

  void _showRoom4Diagnostic(BuildContext context, List<Room> rooms) {
    final matches = rooms
        .where((room) => _phaseRoomNumber(room.roomNumber) == '4')
        .toList();
    if (matches.length != 1) {
      toast(
          context,
          matches.isEmpty
              ? 'Room 4 is not available in the current room list.'
              : 'Room 4 has duplicate room records; diagnostic cannot select one safely.');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) => _Room4DiagnosticDialog(roomId: matches.single.id),
    );
  }

  Future<void> _editRoom(BuildContext context, List<Room> rooms, Room room,
      List<Tenant> tenants, List<BedReservation> reservations) async {
    final roomTenants = tenants
        .where(
            (tenant) => tenant.roomId == room.id && tenantReservesBed(tenant))
        .toList();
    final protectedBeds = reservedBedLabels(
      roomId: room.id,
      tenants: roomTenants,
      reservations: reservations,
    );
    final r = await showRoomDialog(
      context,
      room: room,
      minCapacity: roomAssignmentCount(
        roomId: room.id,
        tenants: roomTenants,
        reservations: reservations,
      ),
      reservedBedLabels: protectedBeds,
      existingNumbers: rooms
          .where((x) => x.id != room.id)
          .map((x) => x.roomNumber.trim().toLowerCase())
          .toSet(),
    );
    if (r == null) return;
    try {
      await Db.updateRoom(
        id: room.id,
        roomNumber: r.roomNumber,
        capacity: r.capacity,
        monthlyRate: r.monthlyRate,
        status: r.status,
        description: r.description,
        amenities: r.amenities,
        coverImageUrl: r.coverImageUrl,
        galleryImageUrls: r.galleryImageUrls,
      );
      if (context.mounted) toast(context, 'Room ${r.roomNumber} updated.');
    } catch (error) {
      if (context.mounted) {
        toast(
            context,
            _roomActionError(error,
                'Could not update this room. Check its capacity and assignments.'));
      }
    }
  }

  void _residents(BuildContext context, Room room, List<Tenant> allTenants,
      List<BedReservation> reservations) {
    _manageBedspaces(context, room, allTenants, reservations);
  }

  void _manageBedspaces(BuildContext context, Room room, List<Tenant> tenants,
      List<BedReservation> reservations) {
    showDialog<void>(
      context: context,
      builder: (_) => _BedspaceManagementDialog(
        room: room,
        tenants: tenants,
        reservations: reservations,
      ),
    );
  }

  Future<void> _confirmPhase1Inventory(BuildContext context) async {
    if (_phase1RunInProgress) return;
    try {
      _assertPhase1HybridRuntime();
      await _assertCurrentAdminProfile();
    } catch (error) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Inventory action unavailable'),
          content: Text('$error'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close')),
          ],
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Initialize Phase 1 Inventory?'),
        content: const SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                    'This will change LIVE FIRESTORE through the existing Admin callables.'),
                SizedBox(height: 14),
                Text(
                    'Room 1: capacity 2 → 6; preserve existing bedspaces and add missing ones.'),
                Text(
                    'Room 2: already initialized records will be preserved; capacity 3 → 6 adds only missing spaces.'),
                Text(
                    'Room 3: capacity 6 → 8; preserve assignments and add missing spaces.'),
                Text(
                    'Room 5: keep capacity 6; initialize only missing bedspaces.'),
                Text(
                    'Room 6: create if absent (8 bedspaces, PHP 1,500/month, available).'),
                Text(
                    'Room 7: create if absent (6 bedspaces, PHP 1,500/month, available).'),
                SizedBox(height: 12),
                Text(
                    'Room 4: EXCLUDED — it will not be initialized or updated.'),
                SizedBox(height: 8),
                Text(
                    'Operations run sequentially. Backend assignment conflicts stop that room operation; other independent rooms will continue.'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm Live Inventory Changes'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _phase1RunInProgress) return;

    setState(() => _phase1RunInProgress = true);
    final operationResults = <String>[];
    String? verification;
    var progressIndex = 0;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _Phase1InventoryProgressDialog(
          onRun: (report) async {
            try {
              final before = await _readPhase1Snapshot();
              report(
                  'Preflight complete. Room 4 is excluded from all write operations.');
              const targets = <({String number, int capacity})>[
                (number: '1', capacity: 6),
                (number: '2', capacity: 6),
                (number: '3', capacity: 8),
                (number: '5', capacity: 6),
                (number: '6', capacity: 8),
                (number: '7', capacity: 6),
              ];
              for (final target in targets) {
                progressIndex++;
                final label = 'Room ${target.number}';
                report(
                    '[$progressIndex/6] $label — checking current room and inventory…');
                try {
                  final current = await _readPhase1Snapshot();
                  final matches = current['rooms']!
                      .values
                      .where(
                        (doc) =>
                            _phaseRoomNumber(doc['roomNumber']) ==
                            target.number,
                      )
                      .toList();
                  if (matches.length > 1) {
                    throw StateError(
                        '$label has duplicate room documents; operation skipped.');
                  }
                  final roomDoc =
                      matches.isEmpty ? <String, dynamic>{} : matches.single;
                  if (roomDoc.isEmpty) {
                    if (target.number != '6' && target.number != '7') {
                      throw StateError(
                          '$label is missing; no room was created for this existing-room operation.');
                    }
                    await Db.addRoom(
                      roomNumber: target.number,
                      capacity: target.capacity,
                      monthlyRate: 1500,
                      status: 'available',
                    );
                    operationResults.add(
                        '$label: CREATED with ${target.capacity} bedspaces.');
                    report(
                        '[$progressIndex/6] $label — room and inventory created.');
                    continue;
                  }

                  final roomId = '${roomDoc['_documentId']}';
                  final currentCapacity = roomDoc['capacity'];
                  if (currentCapacity is! num || currentCapacity < 1) {
                    throw StateError(
                        '$label has invalid capacity data; operation skipped.');
                  }
                  if (roomDoc['roomNumber'] is! String ||
                      roomDoc['monthlyRate'] is! num ||
                      (roomDoc['status'] != 'available' &&
                          roomDoc['status'] != 'maintenance')) {
                    throw StateError(
                        '$label has incomplete or unsupported room fields; operation skipped.');
                  }
                  final roomSpaces = current['bedspaces']!
                      .entries
                      .where((entry) => entry.value['roomId'] == roomId)
                      .toList();
                  final seenPositions = <String>{};
                  for (final entry in roomSpaces) {
                    final data = entry.value;
                    final bunk = data['bunkNumber'];
                    final position = data['position'];
                    final logicalKey = '$bunk/$position';
                    if (bunk is! int ||
                        bunk < 1 ||
                        (position != 'upper' && position != 'lower') ||
                        entry.key != '${roomId}__bunk_${bunk}_$position' ||
                        !seenPositions.add(logicalKey)) {
                      throw StateError(
                          '$label has malformed or duplicate bedspace inventory; operation skipped for safety.');
                    }
                  }
                  for (final application
                      in current['guestApplications']!.entries) {
                    final claimRoomId = application.value['assignedRoomId'];
                    final reservationStatus =
                        application.value['reservationStatus'];
                    if (claimRoomId != roomId ||
                        (reservationStatus != 'pending_confirmation' &&
                            reservationStatus != 'confirmed')) {
                      continue;
                    }
                    final claimId = application.value['assignedBedspaceId'];
                    final claim = claimId is String
                        ? current['bedspaces']![claimId]
                        : null;
                    if (claim == null ||
                        claim['roomId'] != roomId ||
                        claim['applicationId'] != application.key ||
                        (claim['status'] != 'pending_application' &&
                            claim['status'] != 'reserved')) {
                      throw StateError(
                          '$label has an active application claim that does not match persistent inventory; operation skipped.');
                    }
                  }

                  if ((target.number == '6' || target.number == '7') &&
                      (roomDoc['monthlyRate'] != 1500 ||
                          roomDoc['status'] != 'available')) {
                    throw StateError(
                        '$label already exists with a different rate or operational status; preserved for review.');
                  }
                  if (currentCapacity > target.capacity) {
                    throw StateError(
                        '$label capacity exceeds the approved target; reductions are blocked.');
                  }
                  if (currentCapacity < target.capacity) {
                    await Db.updateRoom(
                      id: roomId,
                      roomNumber: roomDoc['roomNumber'] as String,
                      capacity: target.capacity,
                      monthlyRate:
                          (roomDoc['monthlyRate'] as num?)?.toDouble() ?? 0,
                      status: roomDoc['status'] as String? ?? 'available',
                    );
                    operationResults.add(
                        '$label: capacity updated ${currentCapacity.toInt()} → ${target.capacity}; existing records preserved by backend sync.');
                  } else {
                    final result = await Db.initializeRoomBedspaces(roomId);
                    operationResults.add(
                        '$label: synchronized; ${result.initialized} added, ${result.updated} refreshed.');
                  }
                  report('[$progressIndex/6] $label — operation completed.');
                } catch (error) {
                  operationResults.add(
                      '$label: FAILED — ${_roomActionError(error, error.toString())}');
                  report(
                      '[$progressIndex/6] $label — failed; continuing with the next independent room.');
                }
              }
              report(
                  'Verifying persisted room, bedspace, tenant, assignment, and application data…');
              final after = await _readPhase1Snapshot();
              verification = _verifyPhase1Snapshot(before, after);
              report('Persisted-data verification finished.');
            } catch (error) {
              operationResults
                  .add('BATCH PREFLIGHT/VERIFICATION FAILED — $error');
              report('Batch stopped safely: $error');
            }
          },
          results: () => operationResults,
          verification: () => verification,
        ),
      );
    } finally {
      if (mounted) setState(() => _phase1RunInProgress = false);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Phase 1 inventory results'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final result in operationResults)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(result),
                  ),
                if (verification != null) ...[
                  const Divider(),
                  Text(verification!),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close')),
        ],
      ),
    );
  }

  Future<Map<String, Map<String, Map<String, dynamic>>>>
      _readPhase1Snapshot() async {
    _assertPhase1HybridRuntime();
    final firestore = FirebaseFirestore.instance;
    Future<Map<String, Map<String, dynamic>>> read(String collection) async {
      final snapshot = await firestore.collection(collection).get(
            const GetOptions(source: Source.server),
          );
      return {
        for (final doc in snapshot.docs)
          doc.id: <String, dynamic>{...doc.data(), '_documentId': doc.id},
      };
    }

    final values = await Future.wait([
      read('rooms'),
      read('bedspaces'),
      read('roomBedAssignments'),
      read('tenants'),
      read('guestApplications'),
    ]);
    return {
      'rooms': values[0],
      'bedspaces': values[1],
      'roomBedAssignments': values[2],
      'tenants': values[3],
      'guestApplications': values[4],
    };
  }

  void _assertPhase1HybridRuntime() {
    final projectId = Firebase.app().options.projectId;
    if (projectId != liveFirebaseProjectId ||
        confirmedLiveFirebaseProjectId != liveFirebaseProjectId) {
      throw StateError(
          'Expected explicitly confirmed Firebase project $liveFirebaseProjectId; found $projectId. No operation was started.');
    }
    if (useFirebaseEmulators || !useFirebaseFunctionsEmulator) {
      throw StateError(
          'Hybrid safety check failed: Auth/Firestore must be Live and only Functions may use the local emulator.');
    }
    const functionsHostOverride = String.fromEnvironment(
      'FIREBASE_FUNCTIONS_EMULATOR_HOST',
    );
    const legacyHostOverride = String.fromEnvironment('FIREBASE_EMULATOR_HOST');
    final endpoint = firebaseEmulatorEndpoints(
      isWeb: kIsWeb,
      hostOverride: functionsHostOverride.isNotEmpty
          ? functionsHostOverride
          : (legacyHostOverride.isNotEmpty ? legacyHostOverride : null),
      allowPrivateLanHost: true,
    );
    if (endpoint.host != '127.0.0.1' || endpoint.functionsPort != 5001) {
      throw StateError(
          'Expected the Functions Emulator at 127.0.0.1:5001; found ${endpoint.host}:${endpoint.functionsPort}.');
    }
    if (FirebaseAuth.instance.currentUser == null) {
      throw StateError(
          'Sign in to the Admin application before running inventory initialization.');
    }
  }

  Future<void> _assertCurrentAdminProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError(
          'Sign in to the Admin application before running inventory initialization.');
    }
    final profile = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get(const GetOptions(source: Source.server));
    if (!profile.exists || profile.data()?['role'] != 'admin') {
      throw StateError(
          'The current signed-in profile is not authorized as an Admin. No operation was started.');
    }
  }

  String _verifyPhase1Snapshot(
    Map<String, Map<String, Map<String, dynamic>>> before,
    Map<String, Map<String, Map<String, dynamic>>> after,
  ) {
    final targets = <String, int>{
      '1': 6,
      '2': 6,
      '3': 8,
      '5': 6,
      '6': 8,
      '7': 6
    };
    final issues = <String>[];
    var total = 0;
    if (after['rooms']!.length != 7) {
      issues.add('Expected 7 room documents, found ${after['rooms']!.length}.');
    }
    if (after['bedspaces']!.length != 40) {
      issues.add(
          'Expected 40 bedspace documents across the approved rooms, found ${after['bedspaces']!.length}.');
    }
    final knownRoomIds = after['rooms']!.keys.toSet();
    for (final space in after['bedspaces']!.entries) {
      if (!knownRoomIds.contains(space.value['roomId'])) {
        issues.add('Orphan bedspace ${space.key} references a missing room.');
      }
    }
    for (final entry in targets.entries) {
      final room = after['rooms']!
          .values
          .where(
            (doc) => _phaseRoomNumber(doc['roomNumber']) == entry.key,
          )
          .toList();
      if (room.length != 1) {
        issues.add(
            'Room ${entry.key}: expected one room document, found ${room.length}.');
        continue;
      }
      final doc = room.single;
      if (doc['capacity'] != entry.value) {
        issues.add(
            'Room ${entry.key}: capacity is ${doc['capacity']}, expected ${entry.value}.');
      }
      if ((entry.key == '6' || entry.key == '7') &&
          (doc['monthlyRate'] != 1500 || doc['status'] != 'available')) {
        issues.add(
            'Room ${entry.key}: monthly rate or operational status does not match the approved settings.');
      }
      final roomId = '${doc['_documentId']}';
      final spaces = after['bedspaces']!
          .entries
          .where((item) => item.value['roomId'] == roomId)
          .toList();
      total += spaces.length;
      if (spaces.length != entry.value) {
        issues.add(
            'Room ${entry.key}: found ${spaces.length} bedspaces, expected ${entry.value}.');
      }
      final locations = <String>{};
      final expectedLocations = <String>{
        for (var bunk = 1; bunk <= entry.value ~/ 2; bunk++) ...[
          '$bunk/upper',
          '$bunk/lower',
        ],
      };
      for (final space in spaces) {
        final data = space.value;
        final key = '${data['bunkNumber']}/${data['position']}';
        if (data['roomNumber'] != doc['roomNumber'] ||
            data['bunkNumber'] is! int ||
            (data['position'] != 'upper' && data['position'] != 'lower') ||
            !const {
              'available',
              'unavailable',
              'pending_application',
              'reserved',
              'occupied'
            }.contains(data['status']) ||
            space.key !=
                '${roomId}__bunk_${data['bunkNumber']}_${data['position']}' ||
            !locations.add(key)) {
          issues.add(
              'Room ${entry.key}: malformed, duplicate, or mislinked bedspace ${space.key}.');
        }
      }
      if (locations.length != entry.value ||
          !locations.containsAll(expectedLocations)) {
        issues.add(
            'Room ${entry.key}: Upper/Lower bunk positions are incomplete or duplicated.');
      }
    }
    for (final collection in [
      'roomBedAssignments',
      'tenants',
      'guestApplications'
    ]) {
      if (_snapshotFingerprint(before[collection]!) !=
          _snapshotFingerprint(after[collection]!)) {
        issues.add('$collection changed during the batch; review required.');
      }
    }
    final room4Before = before['rooms']!
        .values
        .where((d) => _phaseRoomNumber(d['roomNumber']) == '4')
        .toList();
    final room4After = after['rooms']!
        .values
        .where((d) => _phaseRoomNumber(d['roomNumber']) == '4')
        .toList();
    if (room4Before.length != 1 || room4After.length != 1) {
      issues.add(
          'Room 4 could not be uniquely verified before and after; review required.');
    }
    if (_snapshotFingerprint(
            {'room4': room4Before.asMap().map((k, v) => MapEntry('$k', v))}) !=
        _snapshotFingerprint(
            {'room4': room4After.asMap().map((k, v) => MapEntry('$k', v))})) {
      issues.add('Room 4 changed during the batch; review required.');
    }
    final room4Id =
        room4Before.length != 1 ? null : room4Before.single['_documentId'];
    if (room4Id != null) {
      Map<String, Map<String, dynamic>> room4Spaces(
        Map<String, Map<String, Map<String, dynamic>>> snapshot,
      ) =>
          {
            for (final entry in snapshot['bedspaces']!.entries)
              if (entry.value['roomId'] == room4Id) entry.key: entry.value,
          };
      if (_snapshotFingerprint(room4Spaces(before)) !=
          _snapshotFingerprint(room4Spaces(after))) {
        issues.add(
            'Room 4 bedspace records changed during the batch; review required.');
      }
    }
    return issues.isEmpty
        ? 'VERIFIED: ${targets.length + 1} rooms total; $total target bedspaces persisted. Room 4 and tenant, assignment, and application collections are unchanged.'
        : 'VERIFICATION NEEDS REVIEW: ${issues.join(' ')}';
  }

  String _snapshotFingerprint(Map<String, Map<String, dynamic>> documents) {
    final ids = documents.keys.toList()..sort();
    Object? normalize(Object? value) {
      if (value is Timestamp) {
        return {'timestampMicros': value.microsecondsSinceEpoch};
      }
      if (value is DateTime) {
        return {'timestampMicros': value.toUtc().microsecondsSinceEpoch};
      }
      if (value is DocumentReference) return {'reference': value.path};
      if (value is GeoPoint) {
        return {'latitude': value.latitude, 'longitude': value.longitude};
      }
      if (value is Blob) return {'blobBytes': value.bytes.toList()};
      if (value is Map) {
        final keys = value.keys.map((key) => '$key').toList()..sort();
        return {for (final key in keys) key: normalize(value[key])};
      }
      if (value is Iterable) return value.map(normalize).toList();
      return value;
    }

    return jsonEncode({
      for (final id in ids) id: normalize(documents[id]),
    });
  }

  Future<void> _addRoom(BuildContext context, List<Room> rooms) async {
    final r = await showAddRoomDialog(
      context,
      existingNumbers:
          rooms.map((x) => x.roomNumber.trim().toLowerCase()).toSet(),
    );
    if (r == null) return;
    try {
      await Db.addRoom(
        roomNumber: r.roomNumber,
        capacity: r.capacity,
        monthlyRate: r.monthlyRate,
        status: r.status,
        description: r.description,
        amenities: r.amenities,
        coverImageUrl: r.coverImageUrl,
        galleryImageUrls: r.galleryImageUrls,
      );
      if (context.mounted) toast(context, 'Room ${r.roomNumber} added.');
    } catch (error) {
      if (context.mounted) {
        toast(
            context,
            _roomActionError(error,
                'Could not add this room. Check your entries and try again.'));
      }
    }
  }
}

class _Room4DiagnosticSnapshot {
  final String projectId;
  final Map<String, dynamic> room;
  final List<Map<String, dynamic>> bedspaces;
  final List<Map<String, dynamic>> tenants;
  final List<Map<String, dynamic>> assignments;
  final List<Map<String, dynamic>> applications;
  final bool limitReached;

  const _Room4DiagnosticSnapshot({
    required this.projectId,
    required this.room,
    required this.bedspaces,
    required this.tenants,
    required this.assignments,
    required this.applications,
    required this.limitReached,
  });
}

class _Room4DiagnosticDialog extends StatefulWidget {
  final String roomId;

  const _Room4DiagnosticDialog({required this.roomId});

  @override
  State<_Room4DiagnosticDialog> createState() => _Room4DiagnosticDialogState();
}

class _Room4DiagnosticDialogState extends State<_Room4DiagnosticDialog> {
  late Future<_Room4DiagnosticSnapshot> _snapshot = _load();
  bool _reconciliationBusy = false;
  String? _reconciliationMessage;

  Map<String, dynamic> _fields(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
    List<String> keys,
  ) =>
      {
        'id': document.id,
        for (final key in keys)
          if (document.data().containsKey(key)) key: document.get(key),
      };

  Future<_Room4DiagnosticSnapshot> _load() async {
    if (Firebase.app().options.projectId != liveFirebaseProjectId ||
        useFirebaseEmulators) {
      throw StateError(
          'Room 4 diagnostic requires Live Firestore project $liveFirebaseProjectId.');
    }
    final firestore = FirebaseFirestore.instance;
    final roomFuture = firestore.collection('rooms').doc(widget.roomId).get(
          const GetOptions(source: Source.server),
        );
    final bedspacesFuture = firestore
        .collection('bedspaces')
        .where('roomId', isEqualTo: widget.roomId)
        .limit(100)
        .get(const GetOptions(source: Source.server));
    final tenantsFuture = firestore
        .collection('tenants')
        .where('roomId', isEqualTo: widget.roomId)
        .limit(100)
        .get(const GetOptions(source: Source.server));
    final assignmentsFuture = firestore
        .collection('roomBedAssignments')
        .where('roomId', isEqualTo: widget.roomId)
        .limit(100)
        .get(const GetOptions(source: Source.server));
    final applicationsFuture = firestore
        .collection('guestApplications')
        .where('assignedRoomId', isEqualTo: widget.roomId)
        .limit(100)
        .get(const GetOptions(source: Source.server));

    final results = await Future.wait<Object>([
      roomFuture,
      bedspacesFuture,
      tenantsFuture,
      assignmentsFuture,
      applicationsFuture,
    ]).timeout(const Duration(seconds: 12));
    final room = results[0] as DocumentSnapshot<Map<String, dynamic>>;
    if (!room.exists) throw StateError('The Room 4 document no longer exists.');
    final beds = results[1] as QuerySnapshot<Map<String, dynamic>>;
    final tenantDocs = results[2] as QuerySnapshot<Map<String, dynamic>>;
    final assignmentDocs = results[3] as QuerySnapshot<Map<String, dynamic>>;
    final appDocs = results[4] as QuerySnapshot<Map<String, dynamic>>;
    final expectedLabels = bedLabels(6);
    final directBedspaceIds = <String>[
      for (var index = 0; index < expectedLabels.length; index++)
        bedspaceId(
          widget.roomId,
          index ~/ 2 + 1,
          index.isEven ? BedspacePosition.upper : BedspacePosition.lower,
        ),
    ];
    final directReads = await Future.wait<Object>([
      ...directBedspaceIds.map((id) => firestore
          .collection('bedspaces')
          .doc(id)
          .get(const GetOptions(source: Source.server))),
      ...expectedLabels.map((label) => firestore
          .collection('roomBedAssignments')
          .doc('${widget.roomId}_${label.toLowerCase()}')
          .get(const GetOptions(source: Source.server))),
    ]).timeout(const Duration(seconds: 12));
    final bedspaceRows = <String, Map<String, dynamic>>{
      for (final doc in beds.docs)
        doc.id: _fields(doc, [
          'roomId',
          'roomNumber',
          'bunkNumber',
          'position',
          'legacyBedNumber',
          'status',
          'tenantId',
          'applicationId',
        ]),
    };
    final assignmentRows = <String, Map<String, dynamic>>{
      for (final doc in assignmentDocs.docs)
        doc.id: _fields(doc, [
          'roomId',
          'bedNumber',
          'tenantId',
          'applicationId',
          'bedspaceId',
          'status',
        ]),
    };
    for (final result in directReads) {
      final doc = result as DocumentSnapshot<Map<String, dynamic>>;
      if (!doc.exists) continue;
      final fields = doc.reference.parent.id == 'bedspaces'
          ? _fieldsFromMap(doc.id, doc.data()!, [
              'roomId',
              'roomNumber',
              'bunkNumber',
              'position',
              'legacyBedNumber',
              'status',
              'tenantId',
              'applicationId',
            ])
          : _fieldsFromMap(doc.id, doc.data()!, [
              'roomId',
              'bedNumber',
              'tenantId',
              'applicationId',
              'bedspaceId',
              'status',
            ]);
      if (doc.reference.parent.id == 'bedspaces') {
        bedspaceRows.putIfAbsent(doc.id, () => fields);
      } else {
        assignmentRows.putIfAbsent(doc.id, () => fields);
      }
    }
    final tenantsById = <String, Map<String, dynamic>>{
      for (final doc in tenantDocs.docs)
        doc.id: _fields(doc, ['roomId', 'roomNumber', 'bedNumber', 'status']),
    };
    final roomNumber = room.get('roomNumber');
    if (roomNumber is String && roomNumber.trim().isNotEmpty) {
      final normalizedNumber = _phaseRoomNumber(roomNumber);
      final numberQuery = await firestore
          .collection('tenants')
          .where('roomNumber',
              whereIn: {
                roomNumber.trim(),
                normalizedNumber,
                'Room $normalizedNumber'
              }.toList())
          .limit(100)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 12));
      for (final doc in numberQuery.docs) {
        tenantsById.putIfAbsent(
          doc.id,
          () => _fields(doc, ['roomId', 'roomNumber', 'bedNumber', 'status'])
            ..['foundByRoomNumber'] = true,
        );
      }
    }
    final tenants = tenantsById.values.toList();
    final assignments = assignmentRows.values.toList();
    final applicationIds = <String, Map<String, dynamic>>{
      for (final doc in appDocs.docs)
        doc.id: _fields(doc, [
          'status',
          'reservationStatus',
          'assignedRoomId',
          'assignedBedspaceId',
          'assignedBedNumber',
          'assignedBunkNumber',
          'assignedPosition',
          'convertedTenantId',
        ]),
    };
    final convertedTenantIds =
        tenants.map((tenant) => tenant['id']).whereType<String>().toSet();
    if (convertedTenantIds.isNotEmpty && convertedTenantIds.length <= 30) {
      final conversions = await firestore
          .collection('guestApplications')
          .where('convertedTenantId', whereIn: convertedTenantIds.toList())
          .limit(100)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 12));
      for (final doc in conversions.docs) {
        applicationIds.putIfAbsent(
            doc.id,
            () => _fields(doc, [
                  'status',
                  'reservationStatus',
                  'assignedRoomId',
                  'assignedBedspaceId',
                  'assignedBedNumber',
                  'assignedBunkNumber',
                  'assignedPosition',
                  'convertedTenantId',
                ]));
      }
    }
    final tenantIds = tenants.map((tenant) => tenant['id']).toSet();
    final referencedTenantIds = <String>{
      ...assignments
          .map((assignment) => assignment['tenantId'])
          .whereType<String>(),
      ...bedspaceRows.values.map((bed) => bed['tenantId']).whereType<String>(),
    }.where((id) => !tenantIds.contains(id)).toSet();
    if (referencedTenantIds.isNotEmpty) {
      final lookups = await Future.wait(referencedTenantIds.map((id) =>
              firestore
                  .collection('tenants')
                  .doc(id)
                  .get(const GetOptions(source: Source.server))))
          .timeout(const Duration(seconds: 12));
      for (var index = 0; index < lookups.length; index++) {
        final doc = lookups[index];
        if (doc.exists) {
          final data = doc.data() ?? const <String, dynamic>{};
          tenants.add({
            'id': doc.id,
            'roomId': data['roomId'],
            'roomNumber': data['roomNumber'],
            'bedNumber': data['bedNumber'],
            'status': data['status'],
            'queriedByAssignmentReference': true,
          });
        }
      }
    }

    return _Room4DiagnosticSnapshot(
      projectId: Firebase.app().options.projectId,
      room: {
        'id': room.id,
        for (final key in [
          'roomNumber',
          'capacity',
          'status',
          'assignmentVersion'
        ])
          if (room.data()!.containsKey(key)) key: room.get(key),
      },
      bedspaces: bedspaceRows.values.toList(),
      tenants: tenants,
      assignments: assignments,
      applications: applicationIds.values.toList(),
      limitReached: beds.docs.length == 100 ||
          tenantDocs.docs.length == 100 ||
          assignmentDocs.docs.length == 100 ||
          appDocs.docs.length == 100,
    );
  }

  Future<void> _confirmAndReconcile() async {
    if (_reconciliationBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        scrollable: true,
        title: const Text('Reconcile Room 4 and set capacity to 6?'),
        content: const SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Text(
              'This will write LIVE FIRESTORE through an Admin-only transactional callable. '
              'It will create the missing Room 4/A assignment only if the backend confirms it is absent, '
              'preserve the existing Room 4/B assignment, create only missing Room 4 bedspaces, and set Room 4 capacity to 6. '
              'Tenant profiles, applications, other rooms, and existing valid assignments will not be edited. '
              'The backend will stop if the current records differ from the validated Room 4 state.',
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirm Room 4 Correction')),
        ],
      ),
    );
    if (confirmed != true || !mounted || _reconciliationBusy) return;
    setState(() {
      _reconciliationBusy = true;
      _reconciliationMessage =
          'Validating Room 4 records and applying the approved transaction…';
    });
    var callableCompleted = false;
    var outcomeTitle = 'Room 4 correction failed';
    var outcomeMessage = 'The correction did not complete.';
    try {
      final result = await Db.reconcileRoom4Inventory();
      callableCompleted = true;
      if (!mounted) return;
      setState(() => _reconciliationMessage =
          'Callable completed; reading Room 4 back from Firestore…');
      final refreshed = await _load();
      if (!mounted) return;
      final expectedBedspaceIds = [
        for (var index = 0; index < 6; index++)
          bedspaceId(
            widget.roomId,
            index ~/ 2 + 1,
            index.isEven ? BedspacePosition.upper : BedspacePosition.lower,
          ),
      ];
      final verified = refreshed.room['capacity'] == 6 &&
          refreshed.bedspaces.length == 6 &&
          result['capacity'] == 6 &&
          result['bedspaces'] == 6 &&
          expectedBedspaceIds.every((id) =>
              refreshed.bedspaces.any((bedspace) => bedspace['id'] == id)) &&
          refreshed.assignments
              .any((assignment) => assignment['bedNumber'] == 'A') &&
          refreshed.assignments
              .any((assignment) => assignment['bedNumber'] == 'B');
      final persistedSummary =
          'Persisted Room 4 state: capacity ${refreshed.room['capacity'] ?? 'unknown'}, '
          '${refreshed.bedspaces.length} bedspaces, '
          '${refreshed.assignments.length} assignments.';
      setState(() {
        _snapshot = Future.value(refreshed);
        _reconciliationMessage = verified
            ? 'SUCCESS — persisted Firestore state verified. $persistedSummary'
            : 'INCOMPLETE — callable returned, but persisted state does not match the target. $persistedSummary';
      });
      outcomeTitle = verified
          ? 'Room 4 correction verified'
          : 'Room 4 correction needs review';
      outcomeMessage = verified
          ? '$persistedSummary The Room 4/A and Room 4/B assignments were found.'
          : '$persistedSummary Expected capacity 6, six canonical bedspaces, and both A/B assignments. Do not retry until the refreshed diagnostic has been reviewed.';
    } catch (error) {
      if (!mounted) return;
      final detail = _roomActionError(error, error.toString());
      outcomeTitle = callableCompleted
          ? 'Room 4 correction submitted; verification failed'
          : 'Room 4 correction failed';
      outcomeMessage = callableCompleted
          ? 'The callable returned, but the refreshed Firestore read failed. Do not retry until Room 4 has been checked. Details: $detail'
          : 'The callable did not return success. Details: $detail';
      setState(() => _reconciliationMessage = '$outcomeTitle. $outcomeMessage');
    } finally {
      if (mounted) setState(() => _reconciliationBusy = false);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(outcomeTitle),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(child: Text(outcomeMessage)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _fieldsFromMap(
    String id,
    Map<String, dynamic> source,
    List<String> keys,
  ) =>
      {
        'id': id,
        for (final key in keys)
          if (source.containsKey(key)) key: source[key],
      };

  String _canonicalBedspaceId(
      _Room4DiagnosticSnapshot snapshot, Object? label) {
    if (label is! String) return '';
    final roomId = snapshot.room['id'] as String;
    final capacity = snapshot.room['capacity'];
    if (capacity is! int) return '';
    final index = bedLabels(capacity).indexWhere(
      (bed) => bed.toLowerCase() == label.trim().toLowerCase(),
    );
    if (index < 0) return '';
    return bedspaceId(
      roomId,
      index ~/ 2 + 1,
      index.isEven ? BedspacePosition.upper : BedspacePosition.lower,
    );
  }

  String _diagnosticReport(_Room4DiagnosticSnapshot data) {
    final roomId = data.room['id'];
    final capacity = data.room['capacity'];
    final bedsById = {
      for (final bed in data.bedspaces) bed['id'] as String: bed
    };
    final valid = <String>[];
    final orphaned = <String>[];
    final missingAssignments = <String>[];
    final duplicateAssignments = <String>[];
    final conflicts = <String>[];

    for (final tenant in data.tenants) {
      final id = tenant['id'] as String;
      final label = tenant['bedNumber'];
      final links = data.assignments
          .where((assignment) => assignment['tenantId'] == id)
          .toList();
      final canonicalId = _canonicalBedspaceId(data, label);
      final bed = canonicalId.isEmpty ? null : bedsById[canonicalId];
      final status = tenant['status'];
      final reserves =
          const {'active', 'pending', 'temporary_away'}.contains(status);
      final tenantIssues = <String>[];
      if (tenant['roomId'] != roomId) {
        tenantIssues.add('tenant room reference differs from Room 4');
      }
      if (reserves && (label is! String || label.trim().isEmpty)) {
        tenantIssues.add('reserving tenant has no bed label');
      }
      if (reserves && links.isEmpty) {
        missingAssignments.add(
            'Tenant $id: no matching Room 4 assignment (bed ${label ?? 'unknown'}).');
      }
      if (links.isNotEmpty && !reserves) {
        tenantIssues.add(
            'tenant status does not reserve a bed but an assignment exists');
      }
      if (links.length > 1) {
        duplicateAssignments.add(
            'Tenant $id: ${links.length} assignments reference this tenant.');
      }
      if (reserves && canonicalId.isNotEmpty && bed == null) {
        tenantIssues.add('canonical bedspace $canonicalId is missing');
      }
      if (reserves && bed?['status'] == 'unavailable') {
        tenantIssues.add('canonical bedspace is stored unavailable');
      }
      for (final assignment in links) {
        if (assignment['roomId'] != roomId) {
          tenantIssues.add('assignment room reference differs');
        }
        if (assignment['bedNumber'] is! String ||
            label is! String ||
            (assignment['bedNumber'] as String).trim().toLowerCase() !=
                label.trim().toLowerCase()) {
          tenantIssues
              .add('assignment bed label conflicts with tenant profile');
        }
        final assignmentBedId = assignment['bedspaceId'];
        if (assignmentBedId is String &&
            canonicalId.isNotEmpty &&
            assignmentBedId != canonicalId) {
          tenantIssues.add(
              'assignment bedspace reference conflicts with its bed label');
        }
      }
      if (bed != null && bed['tenantId'] != null && bed['tenantId'] != id) {
        tenantIssues.add('bedspace links to a different tenant');
      }
      if (tenantIssues.isEmpty &&
          links.length == 1 &&
          (!reserves || bed != null)) {
        valid.add(
            'Tenant $id ↔ ${links.single['id']} ↔ ${bed?['id'] ?? 'legacy bed ${label ?? 'unknown'}'} (${status ?? 'unknown'}).');
      } else if (tenantIssues.isNotEmpty) {
        conflicts.add('Tenant $id: ${tenantIssues.join('; ')}.');
      }
    }

    final byBed = <String, List<Map<String, dynamic>>>{};
    for (final assignment in data.assignments) {
      final label = assignment['bedNumber'];
      final bedId = _canonicalBedspaceId(data, label);
      if (label is String) {
        byBed.putIfAbsent(label.toLowerCase(), () => []).add(assignment);
      }
      Map<String, dynamic>? tenant;
      for (final candidate in data.tenants) {
        if (candidate['id'] == assignment['tenantId']) {
          tenant = candidate;
          break;
        }
      }
      if (tenant == null) {
        orphaned.add(
            'Assignment ${assignment['id']}: referenced tenant ${assignment['tenantId'] ?? 'missing'} was not found.');
      }
      if (bedId.isEmpty) {
        conflicts.add(
            'Assignment ${assignment['id']}: bed label ${label ?? 'missing'} cannot map to a canonical bedspace.');
      } else if (!bedsById.containsKey(bedId)) {
        conflicts.add(
            'Assignment ${assignment['id']}: mapped bedspace $bedId does not exist.');
      }
      if (tenant != null &&
          (tenant['roomId'] != assignment['roomId'] ||
              (tenant['bedNumber'] is String &&
                  label is String &&
                  (tenant['bedNumber'] as String).toLowerCase() !=
                      label.toLowerCase()))) {
        conflicts.add(
            'Assignment ${assignment['id']}: room or bed differs from tenant profile ${tenant['id']}.');
      }
      if (tenant != null &&
          !const {'active', 'pending', 'temporary_away'}
              .contains(tenant['status'])) {
        conflicts.add(
            'Assignment ${assignment['id']}: referenced tenant status ${tenant['status'] ?? 'unknown'} does not reserve a bed.');
      }
      final bed = bedId.isEmpty ? null : bedsById[bedId];
      if (bed != null &&
          bed['tenantId'] != null &&
          bed['tenantId'] != assignment['tenantId']) {
        conflicts.add(
            'Assignment ${assignment['id']}: mapped bedspace is linked to a different tenant.');
      }
    }
    for (final entry
        in byBed.entries.where((entry) => entry.value.length > 1)) {
      duplicateAssignments.add(
          'Bed ${entry.key.toUpperCase()}: ${entry.value.length} assignment records exist.');
    }
    final seenBedLocations = <String>{};
    for (final bed in data.bedspaces) {
      final bunk = bed['bunkNumber'];
      final position = bed['position'];
      final location = '$bunk/$position';
      if (bunk is! int ||
          bunk < 1 ||
          (position != 'upper' && position != 'lower') ||
          bed['id'] != '${roomId}__bunk_${bunk}_$position' ||
          !seenBedLocations.add(location) ||
          bed['roomNumber'] != data.room['roomNumber']) {
        conflicts.add(
            'Bedspace ${bed['id']}: invalid or duplicate canonical location/reference.');
      }
      final linkedTenant = bed['tenantId'];
      if (linkedTenant != null &&
          !data.tenants.any((tenant) => tenant['id'] == linkedTenant)) {
        orphaned.add(
            'Bedspace ${bed['id']}: linked tenant $linkedTenant was not found in Room 4 tenant references.');
      }
      if (bed['status'] == 'unavailable' &&
          data.assignments.any((assignment) =>
              assignment['bedNumber'] is String &&
              _canonicalBedspaceId(data, assignment['bedNumber']) ==
                  bed['id'])) {
        conflicts.add(
            'Bedspace ${bed['id']}: stored unavailable status conflicts with a Room 4 assignment.');
      }
      if (!const {
        'available',
        'unavailable',
        'pending_application',
        'reserved',
        'occupied'
      }.contains(bed['status'])) {
        conflicts.add(
            'Bedspace ${bed['id']}: stored status is missing or unsupported.');
      }
      if (linkedTenant != null &&
          !data.assignments.any((assignment) =>
              assignment['tenantId'] == linkedTenant &&
              _canonicalBedspaceId(data, assignment['bedNumber']) ==
                  bed['id'])) {
        conflicts.add(
            'Bedspace ${bed['id']}: tenant reference has no matching roomBedAssignments record.');
      }
    }

    for (final app in data.applications) {
      if (app['reservationStatus'] != 'pending_confirmation' &&
          app['reservationStatus'] != 'confirmed') {
        continue;
      }
      final bedspaceId = app['assignedBedspaceId'];
      final bed = bedspaceId is String ? bedsById[bedspaceId] : null;
      if (bed == null ||
          bed['applicationId'] != app['id'] ||
          (bed['status'] != 'pending_application' &&
              bed['status'] != 'reserved')) {
        conflicts.add(
            'Application ${app['id']}: active reservation reference does not match a Room 4 bedspace.');
      }
    }

    final out = StringBuffer()
      ..writeln(
          'ROOM 4 INTEGRITY DIAGNOSTIC — READ ONLY | Project: ${data.projectId}')
      ..writeln(
          'Room: ${data.room['roomNumber'] ?? 'unknown'} | ID: $roomId | capacity: $capacity | target: 6 | status: ${data.room['status'] ?? 'not set'} | assignmentVersion: ${data.room['assignmentVersion'] ?? 'not set'}')
      ..writeln(
          'Stored bedspace status is inventory metadata; physical occupancy is derived from tenant/assignment relationships.')
      ..writeln('\nBEDSPACES (${data.bedspaces.length})');
    if (data.bedspaces.isEmpty) out.writeln('None found.');
    for (final bed in data.bedspaces) {
      out.writeln(
          '${bed['id']} | Bunk ${bed['bunkNumber'] ?? '?'} ${bed['position'] ?? 'unknown'} | legacy ${bed['legacyBedNumber'] ?? 'unknown'} | ${bed['status'] ?? 'status unknown'} | tenantRef: ${bed['tenantId'] ?? 'none'}');
    }
    out.writeln('\nTENANTS (${data.tenants.length})');
    if (data.tenants.isEmpty) out.writeln('None found.');
    for (final tenant in data.tenants) {
      out.writeln(
          '${tenant['id']} | status ${tenant['status'] ?? 'unknown'} | room ${tenant['roomId'] ?? 'missing'} (${tenant['roomNumber'] ?? 'number unknown'}) | bed ${tenant['bedNumber'] ?? 'missing'}');
    }
    out.writeln('\nASSIGNMENTS (${data.assignments.length})');
    if (data.assignments.isEmpty) out.writeln('None found.');
    for (final assignment in data.assignments) {
      final mappedBedspace =
          _canonicalBedspaceId(data, assignment['bedNumber']);
      final storedBedspace = assignment['bedspaceId'];
      out.writeln(
          '${assignment['id']} | room ${assignment['roomId'] ?? 'missing'} | bed ${assignment['bedNumber'] ?? 'missing'} | bedspace ${storedBedspace ?? (mappedBedspace.isEmpty ? 'not stored' : mappedBedspace)} | tenant ${assignment['tenantId'] ?? 'missing'} | status ${assignment['status'] ?? 'not stored'}');
    }
    out.writeln('\nVALID RELATIONSHIPS');
    out.writeln(valid.isEmpty ? 'None confirmed.' : valid.join('\n'));
    out.writeln('\nORPHANED TENANT REFERENCES');
    out.writeln(orphaned.isEmpty ? 'None found.' : orphaned.join('\n'));
    out.writeln('\nMISSING ASSIGNMENTS');
    out.writeln(missingAssignments.isEmpty
        ? 'None found.'
        : missingAssignments.join('\n'));
    if (missingAssignments.isNotEmpty) {
      out.writeln(
          'The existing manageRoom capacity update will reject this state until the tenant/assignment relationship is reconciled.');
    }
    out.writeln('\nDUPLICATE ASSIGNMENTS');
    out.writeln(duplicateAssignments.isEmpty
        ? 'None found.'
        : duplicateAssignments.join('\n'));
    out.writeln('\nCONFLICTING BEDSPACE REFERENCES');
    out.writeln(conflicts.isEmpty ? 'None found.' : conflicts.join('\n'));
    out.writeln('\nAPPLICATION REFERENCES (${data.applications.length})');
    if (data.applications.isEmpty) {
      out.writeln('No applications with assignedRoomId referencing Room 4.');
    }
    for (final app in data.applications) {
      out.writeln(
          '${app['id']} | status ${app['status'] ?? 'unknown'} | reservation ${app['reservationStatus'] ?? 'none'} | bedspace ${app['assignedBedspaceId'] ?? 'none'} | bed ${app['assignedBedNumber'] ?? 'none'}');
    }
    if (data.limitReached) {
      out.writeln(
          '\nWARNING: A query reached its 100-document limit; results may be incomplete.');
    }
    return out.toString();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Room4DiagnosticSnapshot>(
        future: _snapshot,
        builder: (context, state) {
          final report = state.hasData ? _diagnosticReport(state.data!) : null;
          return AlertDialog(
            title: const Text('Room 4 integrity diagnostic'),
            content: SizedBox(
              width: 680,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 560),
                child: _reconciliationBusy
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const LinearProgressIndicator(),
                          const SizedBox(height: 12),
                          Text(_reconciliationMessage ?? 'Processing Room 4…'),
                        ],
                      )
                    : state.hasError
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  'Could not load Room 4 records: ${state.error}'),
                              const SizedBox(height: 12),
                              const Text(
                                  'Check the Admin sign-in and Firestore read permission, then retry.'),
                            ],
                          )
                        : !state.hasData
                            ? const Row(
                                children: [
                                  SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2)),
                                  SizedBox(width: 12),
                                  Expanded(
                                      child: Text(
                                          'Loading Room 4 records from Live Firestore…')),
                                ],
                              )
                            : SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (_reconciliationMessage != null) ...[
                                      Text(_reconciliationMessage!),
                                      const Divider(),
                                    ],
                                    SelectableText(report!),
                                  ],
                                ),
                              ),
              ),
            ),
            actions: [
              if (state.hasData)
                FilledButton.icon(
                  onPressed: _reconciliationBusy ? null : _confirmAndReconcile,
                  icon: const Icon(Icons.build_circle_outlined),
                  label: const Text('Reconcile & Set Capacity 6'),
                ),
              if (state.hasData)
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: report!));
                    if (context.mounted) {
                      toast(context, 'Room 4 diagnostic copied.');
                    }
                  },
                  icon: const Icon(Icons.copy_outlined),
                  label: const Text('Copy report'),
                ),
              if (state.hasError)
                TextButton(
                  onPressed: () => setState(() => _snapshot = _load()),
                  child: const Text('Retry'),
                ),
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close')),
            ],
          );
        },
      );
}

class _Phase1InventoryProgressDialog extends StatefulWidget {
  final Future<void> Function(void Function(String) report) onRun;
  final List<String> Function() results;
  final String? Function() verification;

  const _Phase1InventoryProgressDialog({
    required this.onRun,
    required this.results,
    required this.verification,
  });

  @override
  State<_Phase1InventoryProgressDialog> createState() =>
      _Phase1InventoryProgressDialogState();
}

class _Phase1InventoryProgressDialogState
    extends State<_Phase1InventoryProgressDialog> {
  String _progress = 'Ready to run the confirmed inventory operations.';
  bool _started = false;
  bool _finished = false;

  Future<void> _start() async {
    if (_started) return;
    setState(() {
      _started = true;
      _progress = 'Starting…';
    });
    try {
      await widget.onRun((message) {
        if (mounted) setState(() => _progress = message);
      });
    } catch (error) {
      if (mounted) setState(() => _progress = 'Stopped with an error: $error');
    } finally {
      if (mounted) setState(() => _finished = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final verification = widget.verification();
    return PopScope(
      canPop: !_started || _finished,
      child: AlertDialog(
        title: const Text('PHASE 1 INVENTORY'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_progress),
                if (_started) ...[
                  const SizedBox(height: 12),
                  for (final result in widget.results())
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(result),
                    ),
                  if (verification != null) ...[
                    const Divider(),
                    Text(verification),
                  ],
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (!_started)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
          if (!_started)
            FilledButton(onPressed: _start, child: const Text('Start')),
          if (_finished)
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
        ],
      ),
    );
  }
}

class _BedspaceManagementDialog extends StatefulWidget {
  final Room room;
  final List<Tenant> tenants;
  final List<BedReservation> reservations;

  const _BedspaceManagementDialog({
    required this.room,
    required this.tenants,
    required this.reservations,
  });

  @override
  State<_BedspaceManagementDialog> createState() =>
      _BedspaceManagementDialogState();
}

class _BedspaceManagementDialogState extends State<_BedspaceManagementDialog> {
  bool _busy = false;

  Future<void> _initialize() async {
    setState(() => _busy = true);
    try {
      final result = await Db.initializeRoomBedspaces(widget.room.id);
      if (!mounted) return;
      toast(context,
          'Inventory ready: ${result.initialized} added, ${result.updated} refreshed.');
    } catch (error) {
      if (mounted) toast(context, 'Could not initialize inventory: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(Bedspace space, bool makeUnavailable) async {
    String? reason;
    if (makeUnavailable) {
      final controller = TextEditingController();
      reason = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Mark bedspace unavailable'),
          content: TextField(
            controller: controller,
            autofocus: true,
            maxLength: 250,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'For example, damaged bunk',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (reason == null || reason.trim().length < 3) {
        if (reason != null && mounted) {
          toast(context, 'Enter a reason with at least 3 characters.');
        }
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await Db.setBedspaceAvailability(
        roomId: widget.room.id,
        bedspaceId: space.id,
        unavailable: makeUnavailable,
        reason: reason,
      );
      if (mounted) {
        toast(
            context,
            makeUnavailable
                ? 'Bedspace marked unavailable.'
                : 'Bedspace restored.');
      }
    } catch (error) {
      if (mounted) toast(context, 'Could not update bedspace: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewport = MediaQuery.sizeOf(context);
    final dialogWidth = (viewport.width - 32).clamp(280.0, 560.0).toDouble();
    final dialogHeight = (viewport.height - 220).clamp(180.0, 520.0).toDouble();
    return StreamBuilder<List<Bedspace>>(
      stream: Db.roomBedspaces(widget.room.id),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AlertDialog(
            title: Text('${roomDisplayName(widget.room)} · Bedspaces'),
            content: SizedBox(
              width: dialogWidth,
              child: const Text(
                  'Bedspace inventory could not be loaded. Check the connection and try again.'),
            ),
            actions: [
              TextButton(
                onPressed: () => setState(() {}),
                child: const Text('Retry'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return AlertDialog(
            title: Text('${roomDisplayName(widget.room)} · Bedspaces'),
            content: SizedBox(
              width: dialogWidth,
              height: 112,
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  SizedBox(height: 12),
                  Text('Loading live bedspace inventory'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        }
        final occupancy = calculateRoomBedspaceOccupancy(
          room: widget.room,
          tenants: widget.tenants,
          reservations: widget.reservations,
          inventory: snapshot.data!,
        );
        final byBunk = <int, List<Bedspace>>{};
        final tenantsById = {
          for (final tenant in widget.tenants) tenant.id: tenant
        };
        for (final space in occupancy.bedspaces) {
          byBunk.putIfAbsent(space.bunkNumber, () => []).add(space);
        }
        return AlertDialog(
          title: Text('${roomDisplayName(widget.room)} · Bedspaces'),
          content: SizedBox(
            width: dialogWidth,
            height: dialogHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _BedspaceSummaryTag(
                        label: 'Occupied',
                        value: occupancy.occupied,
                        color: kSuccess,
                        icon: Icons.person_outline),
                    _BedspaceSummaryTag(
                        label: 'Reserved',
                        value: occupancy.reserved,
                        color: kWarning,
                        icon: Icons.bookmark_border),
                    _BedspaceSummaryTag(
                        label: 'Pending',
                        value: occupancy.pendingApplication,
                        color: kInfo,
                        icon: Icons.schedule_outlined),
                    _BedspaceSummaryTag(
                        label: 'Available',
                        value: occupancy.available,
                        color: kMaroon,
                        icon: Icons.bed_outlined),
                    if (occupancy.unavailable > 0)
                      _BedspaceSummaryTag(
                          label: 'Unavailable',
                          value: occupancy.unavailable,
                          color: kTextSecondary,
                          icon: Icons.block_outlined),
                    if (occupancy.needsReview > 0)
                      _BedspaceSummaryTag(
                          label: 'Review',
                          value: occupancy.needsReview,
                          color: kError,
                          icon: Icons.error_outline),
                  ],
                ),
                if (!occupancy.inventoryInitialized) ...[
                  const SizedBox(height: DmSpace.md),
                  Container(
                    padding: const EdgeInsets.all(DmSpace.md),
                    decoration: BoxDecoration(
                      color: kWarningSurface,
                      borderRadius: BorderRadius.circular(DmRadius.control),
                    ),
                    child: const Text(
                      'Persistent inventory is incomplete or needs review. Initialize to add missing spaces; existing records and assignments are preserved.',
                      style: TextStyle(color: kWarning, fontSize: 12),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _busy ? null : _initialize,
                      icon: const Icon(Icons.sync),
                      label: const Text('Initialize / synchronize'),
                    ),
                  ),
                ],
                const SizedBox(height: DmSpace.sm),
                const Divider(height: 1),
                const SizedBox(height: DmSpace.sm),
                Expanded(
                  child: ListView(
                    children: [
                      for (final entry in byBunk.entries)
                        _BunkBedspaceCard(
                          bunkNumber: entry.key,
                          spaces: entry.value,
                          tenants: tenantsById,
                          roomAvailable: widget.room.status == 'available',
                          inventoryReady: occupancy.inventoryInitialized,
                          busy: _busy,
                          onToggle: _toggle,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}

class _BunkBedspaceCard extends StatelessWidget {
  final int bunkNumber;
  final List<Bedspace> spaces;
  final Map<String, Tenant> tenants;
  final bool roomAvailable;
  final bool inventoryReady;
  final bool busy;
  final Future<void> Function(Bedspace, bool) onToggle;

  const _BunkBedspaceCard({
    required this.bunkNumber,
    required this.spaces,
    required this.tenants,
    required this.roomAvailable,
    required this.inventoryReady,
    required this.busy,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: DmSpace.sm),
      elevation: 0,
      color: kSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DmRadius.control),
        side: const BorderSide(color: kBorder),
      ),
      child: Padding(
        padding: const EdgeInsets.all(DmSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Bunk $bunkNumber',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final space in spaces)
              _BedspaceTile(
                space: space,
                tenants: tenants,
                roomAvailable: roomAvailable,
                inventoryReady: inventoryReady,
                busy: busy,
                onToggle: onToggle,
              ),
          ],
        ),
      ),
    );
  }
}

class _BedspaceSummaryTag extends StatelessWidget {
  final String label;
  final int value;
  final Color color;
  final IconData icon;

  const _BedspaceSummaryTag({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(DmRadius.control),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text('$value $label',
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: color)),
        ],
      ),
    );
  }
}

class _BedspaceTile extends StatelessWidget {
  final Bedspace space;
  final Map<String, Tenant> tenants;
  final bool roomAvailable;
  final bool inventoryReady;
  final bool busy;
  final Future<void> Function(Bedspace, bool) onToggle;

  const _BedspaceTile({
    required this.space,
    required this.tenants,
    required this.roomAvailable,
    required this.inventoryReady,
    required this.busy,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final position =
        space.position == BedspacePosition.upper ? 'Upper' : 'Lower';
    final label = switch (space.status) {
      BedspaceStatus.occupied => 'Occupied',
      BedspaceStatus.reserved => 'Reserved',
      BedspaceStatus.pendingApplication => 'Pending application',
      BedspaceStatus.unavailable => 'Unavailable',
      BedspaceStatus.available => 'Available',
    };
    final tenant = space.tenantId == null ? null : tenants[space.tenantId];
    final occupantLabel = tenant?.fullName ??
        (space.tenantId == null ? null : 'Tenant ${space.tenantId}');
    final color = switch (space.status) {
      BedspaceStatus.occupied => const Color(0xFF15803D),
      BedspaceStatus.reserved ||
      BedspaceStatus.pendingApplication =>
        const Color(0xFFC2410C),
      BedspaceStatus.unavailable => const Color(0xFF4B5563),
      BedspaceStatus.available => const Color(0xFF1D4ED8),
    };
    final statusIcon = switch (space.status) {
      BedspaceStatus.occupied => Icons.person_outline,
      BedspaceStatus.reserved => Icons.bookmark_border,
      BedspaceStatus.pendingApplication => Icons.schedule_outlined,
      BedspaceStatus.unavailable => Icons.block_outlined,
      BedspaceStatus.available => Icons.bed_outlined,
    };
    final canManage = inventoryReady &&
        roomAvailable &&
        !busy &&
        (space.status == BedspaceStatus.available ||
            space.status == BedspaceStatus.unavailable);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(occupantLabel == null
          ? '$position · Legacy bed ${space.legacyBedNumber}'
          : '$position · $occupantLabel'),
      subtitle: space.status == BedspaceStatus.unavailable
          ? Text(space.unavailableReason ?? 'Unavailable')
          : space.applicationId != null && tenant == null
              ? Text('Application ${space.applicationId}')
              : space.tenantId != null && tenant == null
                  ? Text('Legacy bed ${space.legacyBedNumber}')
                  : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(DmRadius.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 13, color: color),
                const SizedBox(width: 4),
                Text(label,
                    style: TextStyle(
                        color: color,
                        fontSize: 10,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (space.status == BedspaceStatus.available ||
              space.status == BedspaceStatus.unavailable)
            IconButton(
              tooltip: space.status == BedspaceStatus.available
                  ? 'Mark unavailable'
                  : 'Restore availability',
              onPressed: canManage
                  ? () =>
                      onToggle(space, space.status == BedspaceStatus.available)
                  : null,
              icon: Icon(space.status == BedspaceStatus.available
                  ? Icons.block_outlined
                  : Icons.check_circle_outline),
            ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  final String value, label, note;
  final IconData icon;
  final Color accent;
  const _Summary({
    required this.icon,
    required this.accent,
    required this.value,
    required this.label,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: SizedBox(
        width: double.infinity,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(DmRadius.control),
              ),
              child: Icon(icon, size: 19, color: accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: kTextSecondary,
                          )),
                  const SizedBox(height: 4),
                  Text(value,
                      style: Theme.of(context)
                          .textTheme
                          .headlineSmall
                          ?.copyWith(fontSize: 24, color: kTextPrimary)),
                  const SizedBox(height: 4),
                  Text(note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, height: 1.4, color: kTextSecondary)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoomEmptyState extends StatelessWidget {
  final bool noRooms;
  final VoidCallback onAddRoom;
  final VoidCallback onClear;

  const _RoomEmptyState({
    required this.noRooms,
    required this.onAddRoom,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      child: Column(
        children: [
          Icon(noRooms ? Icons.apartment_outlined : Icons.search_off_outlined,
              size: 26, color: kTextSecondary),
          const SizedBox(height: 9),
          Text(noRooms ? 'No rooms in inventory yet' : 'No matching rooms',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            noRooms
                ? 'Add a room to begin organizing capacity and bedspaces.'
                : 'Try another room number or clear the current status filter.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: kTextSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (noRooms)
            FilledButton.icon(
                onPressed: onAddRoom,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add room'))
          else
            TextButton.icon(
                onPressed: onClear,
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('Clear search and filters')),
        ],
      ),
    );
  }
}

class _DeleteRoomDialog extends StatelessWidget {
  final Room room;
  final int assignmentCount;
  const _DeleteRoomDialog({required this.room, required this.assignmentCount});

  @override
  Widget build(BuildContext context) {
    final blocked = assignmentCount > 0;
    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                    color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                child:
                    const Icon(Icons.delete_outline, color: Color(0xFFF43F5E)),
              ),
              const SizedBox(height: 16),
              Text('Delete room ${room.roomNumber}?',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text(
                  'This action cannot be undone. The room will be permanently removed from the inventory.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54, fontSize: 13)),
              if (blocked) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                      'This room still has $assignmentCount active, pending, or temporarily-away assignment(s) or reservation(s). Resolve them before deleting.',
                      style: const TextStyle(
                          color: Color(0xFFB45309), fontSize: 12)),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        foregroundColor: Colors.black87,
                        side: const BorderSide(color: Color(0xFFE5E5E5)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: const Color(0xFFF43F5E),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      // Can't delete a room that still has tenants.
                      onPressed:
                          blocked ? null : () => Navigator.pop(context, true),
                      child: const Text('Delete'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
