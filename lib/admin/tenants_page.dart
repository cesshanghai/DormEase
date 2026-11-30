import 'dart:async';
import 'dart:math' show max, min;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/models.dart';
import '../core/bedspace.dart';
import '../core/input_validation.dart';
import '../core/room_bed_integrity.dart';
import '../core/services/db.dart';
import '../core/services/tenant_onboarding_service.dart';
import '../core/services/psgc_service.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_widgets.dart';
import 'account_email_errors.dart';

const _kRelationships = [
  'Mother',
  'Father',
  'Guardian',
  'Sibling',
  'Spouse',
  'Relative',
  'Friend',
  'Other'
];
const _kStatuses = [
  'active',
  'pending',
  'temporary_away',
  'moved_out',
  'inactive'
];
const _kCreateStatuses = ['active', 'pending'];
const _kPink = Color(0xFFFFF1F2);
const _kLine = Color(0xFFE5E5E5);
const _kGradient = LinearGradient(colors: [kBrandRedLight, kMaroon]);

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String _onboardingLabel(String status) => switch (status) {
      'pending' => 'Setup email not initiated',
      'email_requested' => 'Setup email request pending',
      'email_sent' => 'Setup email request submitted; delivery unconfirmed',
      'email_failed' => 'Setup email request failed — retry available',
      'complete' => 'Onboarding complete',
      _ => 'Onboarding status unavailable',
    };

String _operationError(Object error, String fallback) {
  if (error is FirebaseFunctionsException && error.message != null) {
    return error.message!;
  }
  if (error is StateError) return error.message;
  return fallback;
}

class TenantsPage extends StatefulWidget {
  const TenantsPage({super.key});

  @override
  State<TenantsPage> createState() => _TenantsPageState();
}

class _TenantsPageState extends State<TenantsPage> {
  final Map<String, String> _reportedStreamErrors = {};
  static const _pageSize = 8;

  final _search = TextEditingController();
  String _roomFilter = 'all';
  String _statusFilter = 'all';
  int _page = 0;
  String? _flash;
  Timer? _flashTimer;

  void _reportStreamError(
      String streamName, Object? error, StackTrace? stackTrace) {
    if (!kDebugMode || error == null) return;
    final details = '$error\n$stackTrace';
    if (_reportedStreamErrors[streamName] == details) return;
    _reportedStreamErrors[streamName] = details;
    debugPrint('$streamName STREAM ERROR: $error');
    if (stackTrace != null) debugPrintStack(stackTrace: stackTrace);
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _showFlash(String message) {
    _flashTimer?.cancel();
    setState(() => _flash = message);
    _flashTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  Future<void> _openForm(
      List<Room> rooms, List<Tenant> tenants, List<BedReservation> reservations,
      {Tenant? existing}) async {
    if (rooms.isEmpty) {
      toast(context, 'Add a room first.');
      return;
    }
    final saved = await showDialog<_Saved>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TenantDialog(
        rooms: rooms,
        tenants: tenants,
        reservations: reservations,
        existing: existing,
      ),
    );
    if (saved == null || !mounted) return;
    if (saved.created && saved.tenantId != null) {
      _showFlash(
          'Tenant created. Submitting the password setup email request; delivery is not guaranteed.');
      unawaited(_sendTenantOnboardingEmail(saved.tenantId!, showFeedback: false)
          .then((sent) {
        if (!mounted) return;
        _showFlash(sent
            ? 'Tenant created. Password setup email request submitted; delivery is not confirmed.'
            : 'Tenant created, but the password setup email request failed. Retry it from the tenant menu.');
      }));
    } else {
      _showFlash('Tenant updated.');
    }
  }

  Future<bool> _sendTenantOnboardingEmail(String tenantId,
      {bool showFeedback = true}) async {
    try {
      final status = await TenantOnboardingService.initiateEmail(tenantId);
      if (status == 'complete') {
        if (showFeedback && mounted) {
          toast(context, 'Tenant onboarding is already complete.');
        }
        return true;
      }
      if (showFeedback && mounted) {
        toast(context,
            'Password setup email request submitted; delivery is not confirmed.');
      }
      return true;
    } catch (_) {
      if (showFeedback && mounted) {
        toast(context,
            'Could not submit the password setup email request. You can retry from the tenant menu.');
      }
      return false;
    }
  }

  Future<void> _delete(Tenant t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RemoveTenantDialog(tenant: t),
    );
    if (ok != true) return;
    try {
      final accountRemoved = await Db.deleteTenant(t.id);
      if (!mounted) return;
      _showFlash(accountRemoved
          ? 'Tenant deleted.'
          : "Tenant records were removed, but their sign-in could not be removed. Contact an administrator.");
    } catch (error) {
      if (mounted) {
        toast(context, _operationError(error, 'Could not delete the tenant.'));
      }
    }
  }

  Future<void> _transitionLifecycle(Tenant tenant, String action) async {
    final isMoveOut = action == 'move_out';
    final isActivate = action == 'activate';
    final scheduledMoveIn = tenant.scheduledMoveInDate ?? tenant.moveInDate;
    if ((action == 'activate' || action == 'return_to_active') &&
        scheduledMoveIn == null) {
      _showFlash(
          'Record the official move-in date before making this tenant Active.');
      return;
    }
    final title = switch (action) {
      'temporary_away' => 'Mark Temporary Away?',
      'return_to_active' => 'Return to Active?',
      'activate' => 'Activate Tenant Now?',
      _ => 'Process Official Move-Out?',
    };
    final message = switch (action) {
      'temporary_away' =>
        'The tenant will be marked temporarily away. Their room, bed, and reservation will remain unchanged.',
      'return_to_active' =>
        'The tenant will return to Active using their existing reserved bed.',
      'activate' =>
        'Confirm that this tenant has arrived and is ready to occupy the assigned bed. Today will be recorded as the actual move-in date; the scheduled date will be preserved for history. Their existing bed reservation will be retained.',
      _ =>
        'This officially marks ${tenant.fullName} as moved out and releases their bed reservation. This is different from temporary leave. Their tenant and payment history will be preserved.',
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: isActivate
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(message),
                  const SizedBox(height: 16),
                  Text('Tenant: ${tenant.fullName}'),
                  Text('Room: ${tenant.roomNumber ?? 'Unknown'}'),
                  Text('Bed: ${tenant.bedNumber ?? 'Unknown'}'),
                  Text(
                    'Scheduled move-in: ${scheduledMoveIn == null ? 'Not set' : DateFormat.yMMMd().format(scheduledMoveIn)}',
                  ),
                ],
              )
            : Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: isMoveOut
                ? FilledButton.styleFrom(backgroundColor: Colors.red.shade700)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(isMoveOut
                ? 'Process Move-Out'
                : isActivate
                    ? 'Confirm Arrival & Activate'
                    : 'Continue'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Db.transitionTenantLifecycle(tenantId: tenant.id, action: action);
      if (mounted) {
        _showFlash(switch (action) {
          'temporary_away' =>
            'Tenant marked Temporary Away; bed remains reserved.',
          'return_to_active' => 'Tenant returned to Active.',
          'activate' => 'Tenant activated; scheduled move-in date preserved.',
          _ => 'Official move-out processed; bed reservation released.',
        });
      }
    } catch (error) {
      if (mounted) {
        toast(
            context,
            _operationError(error,
                'Could not update tenant status. Check the tenant assignment and try again.'));
      }
    }
  }

  Future<void> _repairLegacyStatus(Tenant tenant) async {
    String? targetStatus;
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Review tenant lifecycle status'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${tenant.fullName} has an unrecognized saved status.'),
              const SizedBox(height: 8),
              const Text(
                'Choose the status that matches the tenant’s recorded move-in. '
                'The server will verify the existing room, bed reservation, '
                'and move-in date. Only lifecycle status and its audit event '
                'will change; other profile and assignment fields are preserved.',
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: targetStatus,
                onChanged: (value) =>
                    setDialogState(() => targetStatus = value),
                child: Column(
                  children: [
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: 'pending',
                      title: const Text('Pending — move-in not confirmed'),
                    ),
                    if (tenant.moveInDate != null)
                      RadioListTile<String>(
                        contentPadding: EdgeInsets.zero,
                        value: 'active',
                        title: const Text('Active — official move-in recorded'),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: targetStatus == null
                  ? null
                  : () => Navigator.pop(dialogContext, targetStatus),
              child: const Text('Review and repair'),
            ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    try {
      final status = await Db.repairLegacyTenantStatus(
        tenantId: tenant.id,
        targetStatus: selected,
      );
      if (mounted) _showFlash('Tenant status repaired to ${_cap(status)}.');
    } catch (error) {
      if (mounted) {
        toast(
            context,
            _operationError(
              error,
              'Could not repair this tenant status. Verify the saved assignment and try again.',
            ));
      }
    }
  }

  /// Prints (or saves as PDF) the tenants currently shown, filters included.
  Future<void> _print(List<Tenant> list) async {
    final df = DateFormat('MMM d, y');
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(28),
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 12),
        child: pw.Text('DormEase - Tenants (${df.format(DateTime.now())})',
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
      ),
      build: (_) => [
        pw.TableHelper.fromTextArray(
          headerStyle:
              pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 9),
          headers: [
            'Full name',
            'Room',
            'Contact number',
            'Address',
            'Emergency contact',
            'Status'
          ],
          data: [
            for (final t in list)
              [
                t.fullName,
                (t.roomNumber ?? '').isEmpty
                    ? '-'
                    : '${t.roomNumber}${(t.bedNumber ?? '').isEmpty ? '' : ' - Bed ${t.bedNumber}'}',
                t.contactNumber ?? '-',
                t.addressLine.isEmpty ? t.address : t.addressLine,
                t.emergencyName.isEmpty
                    ? '-'
                    : '${t.emergencyName} (${t.emergencyRelationship})\n${t.emergencyNumber}',
                _cap(t.status.replaceAll('_', ' ')),
              ],
          ],
        ),
      ],
    ));
    await Printing.layoutPdf(
        name: 'DormEase tenants', onLayout: (_) => doc.save());
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Tenant>>(
      stream: Db.tenants(),
      builder: (context, tSnap) {
        return StreamBuilder<List<Room>>(
          stream: Db.rooms(),
          builder: (context, rSnap) {
            return StreamBuilder<List<BedReservation>>(
              stream: Db.bedReservations(),
              builder: (context, bSnap) {
                _reportStreamError(
                    'Db.tenants()', tSnap.error, tSnap.stackTrace);
                _reportStreamError('Db.rooms()', rSnap.error, rSnap.stackTrace);
                _reportStreamError(
                    'Db.bedReservations()', bSnap.error, bSnap.stackTrace);
                if (tSnap.hasError || rSnap.hasError || bSnap.hasError) {
                  final streamName = tSnap.hasError
                      ? 'Db.tenants()'
                      : rSnap.hasError
                          ? 'Db.rooms()'
                          : 'Db.bedReservations()';
                  final error = tSnap.hasError
                      ? tSnap.error
                      : rSnap.hasError
                          ? rSnap.error
                          : bSnap.error;
                  return Center(
                      child: Text(kDebugMode
                          ? 'Could not load tenants ($streamName): $error'
                          : 'Could not load tenants.'));
                }
                if (!tSnap.hasData || !rSnap.hasData || !bSnap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final tenants = tSnap.data!;
                final rooms = rSnap.data!;
                final reservations = bSnap.data!;

                // ---- stats
                final capacity = rooms.fold<int>(0, (s, r) => s + r.capacity);
                final active =
                    tenants.where((t) => t.status == 'active').length;
                final pending =
                    tenants.where((t) => t.status == 'pending').length;
                final available = rooms.fold<int>(
                    0,
                    (sum, room) =>
                        sum +
                        availableBedLabels(
                          room: room,
                          tenants: tenants,
                          reservations: reservations,
                        ).length);
                final reservedBeds = capacity - available;
                final rate =
                    capacity == 0 ? 0 : (reservedBeds / capacity * 100).round();

                // ---- filter + page
                final q = _search.text.trim().toLowerCase();
                final filtered = tenants.where((t) {
                  if (_roomFilter != 'all' && t.roomId != _roomFilter) {
                    return false;
                  }
                  if (_statusFilter != 'all' && t.status != _statusFilter) {
                    return false;
                  }
                  if (q.isEmpty) return true;
                  return t.fullName.toLowerCase().contains(q) ||
                      t.username.toLowerCase().contains(q) ||
                      (t.roomNumber ?? '').toLowerCase().contains(q);
                }).toList();
                final pages = max(1, (filtered.length / _pageSize).ceil());
                final page = min(_page, pages - 1);
                final slice =
                    filtered.skip(page * _pageSize).take(_pageSize).toList();

                return ListView(
                  padding: EdgeInsets.all(
                      MediaQuery.sizeOf(context).width < 600 ? 16 : 24),
                  children: [
                    if (_flash != null)
                      _FlashBanner(_flash!,
                          onClose: () => setState(() => _flash = null)),
                    PageHero(
                      eyebrow: 'Tenant inventory',
                      title: 'Tenants Management',
                      subtitle:
                          'Manage boarder accounts, room placements, and emergency contacts.',
                      action: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              backgroundColor: const Color(0x26FFFFFF),
                              side: const BorderSide(color: Color(0xB3FFFFFF)),
                              minimumSize: const Size(0, 44),
                            ),
                            onPressed: () {
                              if (filtered.isEmpty) {
                                toast(context, 'No tenants to print.');
                              } else {
                                _print(filtered);
                              }
                            },
                            icon: const Icon(Icons.print_outlined, size: 18),
                            label: const Text('Print'),
                          ),
                          HeroButton(
                            label: 'Add Tenant',
                            icon: Icons.add,
                            onPressed: () =>
                                _openForm(rooms, tenants, reservations),
                          ),
                        ],
                      ),
                    ),
                    _StatRow(stats: [
                      _StatData(
                        'Total capacity',
                        '$capacity Beds',
                        '${rooms.length} room(s) configured in Rooms',
                        Icons.bed_outlined,
                        bg: kBrandTint,
                        fg: kMaroon,
                      ),
                      _StatData(
                        'Active tenants',
                        '$active',
                        'Current active profiles',
                        Icons.group_outlined,
                        bg: const Color(0xFFECFDF5),
                        fg: const Color(0xFF059669),
                      ),
                      _StatData(
                        'Pending move-in',
                        '$pending',
                        'Awaiting orientation',
                        Icons.assignment_turned_in_outlined,
                        bg: const Color(0xFFFFFBEB),
                        fg: const Color(0xFFD97706),
                      ),
                      _StatData(
                        'Bed occupancy',
                        '$reservedBeds / $capacity',
                        '$rate% occupied or reserved',
                        Icons.pie_chart_outline,
                        bg: const Color(0xFFEFF6FF),
                        fg: const Color(0xFF2563EB),
                      ),
                    ]),
                    const SizedBox(height: 20),
                    _filters(rooms),
                    const SizedBox(height: 16),
                    _table(slice, filtered.length, page, pages, rooms, tenants,
                        reservations),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _clearFilters() {
    _search.clear();
    setState(() {
      _roomFilter = 'all';
      _statusFilter = 'all';
      _page = 0;
    });
  }

  Widget _filters(List<Room> rooms) {
    final roomValue =
        _roomFilter == 'all' || rooms.any((r) => r.id == _roomFilter)
            ? _roomFilter
            : 'all';
    final hasFilters =
        _search.text.isNotEmpty || roomValue != 'all' || _statusFilter != 'all';
    return LayoutBuilder(
      builder: (context, cons) => Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: min(430.0, cons.maxWidth),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() => _page = 0),
              decoration: InputDecoration(
                hintText: 'Search by tenant name or room...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () => setState(() {
                          _search.clear();
                          _page = 0;
                        }),
                        icon: const Icon(Icons.close, size: 18),
                      ),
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
          SizedBox(
            width: cons.maxWidth < 560 ? cons.maxWidth : 180,
            child: _FilterDropdown(
              value: roomValue,
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Rooms')),
                for (final r in rooms)
                  DropdownMenuItem(
                      value: r.id, child: Text('Room ${r.roomNumber}')),
              ],
              onChanged: (v) => setState(() {
                _roomFilter = v ?? 'all';
                _page = 0;
              }),
            ),
          ),
          SizedBox(
            width: cons.maxWidth < 560 ? cons.maxWidth : 180,
            child: _FilterDropdown(
              value: _statusFilter,
              items: [
                const DropdownMenuItem(
                    value: 'all', child: Text('All Statuses')),
                for (final s in _kStatuses)
                  DropdownMenuItem(
                      value: s, child: Text(_cap(s.replaceAll('_', ' ')))),
              ],
              onChanged: (v) => setState(() {
                _statusFilter = v ?? 'all';
                _page = 0;
              }),
            ),
          ),
          if (hasFilters)
            TextButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
              label: const Text('Clear filters'),
            ),
        ],
      ),
    );
  }

  // Column flex values: name, room, contact, address, emergency, status, actions
  static const _flex = [30, 16, 18, 29, 25, 14, 18];

  Widget _table(List<Tenant> slice, int total, int page, int pages,
      List<Room> rooms, List<Tenant> all, List<BedReservation> reservations) {
    Widget cell(int i, Widget child) => Expanded(
          flex: _flex[i],
          child: Padding(
            padding: EdgeInsets.only(right: i == 6 ? 0 : 12),
            child: child,
          ),
        );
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
            if (cons.maxWidth < 1040) {
              return _compactTenantList(
                  slice, total, page, pages, rooms, all, reservations);
            }
            final width = max(cons.maxWidth, 1080.0);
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
                            head(0, 'Full name'),
                            head(1, 'Room'),
                            head(2, 'Contact number'),
                            head(3, 'Address'),
                            head(4, 'Emergency contact'),
                            head(5, 'Status'),
                            head(6, 'Actions', right: true),
                          ]),
                        ),
                        if (slice.isEmpty) _emptyTenantState(total),
                        for (final t in slice)
                          Container(
                            decoration: const BoxDecoration(
                                border: Border(top: BorderSide(color: _kLine))),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                cell(
                                  0,
                                  Row(children: [
                                    InitialsAvatar(t.fullName),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(t.fullName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                          Text(
                                            t.username.contains('@')
                                                ? t.username
                                                : '@${t.username}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.black54),
                                          ),
                                          if (t.onboardingStatus.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            _onboardingBadge(
                                                t.onboardingStatus),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ]),
                                ),
                                cell(1, _roomChip(t)),
                                cell(2, Text(_orDash(t.contactNumber))),
                                cell(
                                    3,
                                    Text(_orDash(t.addressLine),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis)),
                                cell(4, _emergency(t)),
                                cell(
                                    5,
                                    Align(
                                        alignment: Alignment.centerLeft,
                                        child: _statusPill(t.status))),
                                cell(
                                  6,
                                  _tenantActions(t, rooms, all, reservations),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Container(
                  decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: _kLine))),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 8,
                    children: [
                      Text(
                          'Showing ${slice.length} of $total tenant${total == 1 ? '' : 's'}',
                          style: const TextStyle(
                              fontSize: 12.5, color: Colors.black54)),
                      _pager(page, pages),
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

  Widget _compactTenantList(List<Tenant> slice, int total, int page, int pages,
      List<Room> rooms, List<Tenant> all, List<BedReservation> reservations) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Resident directory',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    SizedBox(height: 3),
                    Text('Room, contact, and account details',
                        style: TextStyle(fontSize: 12, color: Colors.black54)),
                  ],
                ),
              ),
              Text('$total ${total == 1 ? 'record' : 'records'}',
                  style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ),
        const Divider(height: 1),
        if (slice.isEmpty)
          _emptyTenantState(total)
        else
          for (var i = 0; i < slice.length; i++) ...[
            _compactTenantRow(slice[i], rooms, all, reservations),
            if (i < slice.length - 1) const Divider(height: 1),
          ],
        Container(
          decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: _kLine))),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Text('Showing ${slice.length} of $total tenants',
                  style:
                      const TextStyle(fontSize: 12.5, color: Colors.black54)),
              _pager(page, pages),
            ],
          ),
        ),
      ],
    );
  }

  String _roomLabel(Tenant tenant) {
    final room = tenant.roomNumber?.trim() ?? '';
    if (room.isEmpty) return '—';
    final bed = tenant.bedNumber?.trim() ?? '';
    return bed.isEmpty ? room : '$room · Bed $bed';
  }

  Widget _compactTenantRow(Tenant tenant, List<Room> rooms, List<Tenant> all,
      List<BedReservation> reservations) {
    final details = <(IconData, String, String)>[
      (Icons.meeting_room_outlined, 'Room & bed', _roomLabel(tenant)),
      (Icons.call_outlined, 'Contact', _orDash(tenant.contactNumber)),
      (Icons.location_on_outlined, 'Address', _orDash(tenant.addressLine)),
      (
        Icons.emergency_outlined,
        'Emergency contact',
        tenant.hasEmergency
            ? '${tenant.emergencyName}${tenant.emergencyRelationship.isEmpty ? '' : ' (${tenant.emergencyRelationship})'}${tenant.emergencyNumber.isEmpty ? '' : '\n${tenant.emergencyNumber}'}'
            : '—'
      ),
    ];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InitialsAvatar(tenant.fullName),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tenant.fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      tenant.username.contains('@')
                          ? tenant.username
                          : '@${tenant.username}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    if (tenant.onboardingStatus.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(_onboardingLabel(tenant.onboardingStatus),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black54)),
                    ],
                    const SizedBox(height: 8),
                    _statusPill(tenant.status),
                  ],
                ),
              ),
              _tenantActions(tenant, rooms, all, reservations, compact: true),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 620 ? 2 : 1;
            final width = (constraints.maxWidth - (columns - 1) * 16) / columns;
            return Wrap(
              spacing: 16,
              runSpacing: 14,
              children: [
                for (final (icon, label, value) in details)
                  SizedBox(
                    width: width,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 16, color: kMaroon),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label.toUpperCase(),
                                  style: const TextStyle(
                                      color: Colors.black45,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: .35)),
                              const SizedBox(height: 2),
                              Text(value,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 12.5,
                                      color: Colors.black87,
                                      height: 1.35)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _emptyTenantState(int total) {
    final filtered = _search.text.trim().isNotEmpty ||
        _roomFilter != 'all' ||
        _statusFilter != 'all';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      child: Column(
        children: [
          Icon(filtered ? Icons.manage_search : Icons.people_outline,
              size: 30, color: kMaroon),
          const SizedBox(height: 10),
          Text(
            filtered
                ? 'No residents match these filters'
                : total == 0
                    ? 'No tenant records yet'
                    : 'No residents on this page',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            filtered
                ? 'Adjust the search or filters to see more residents.'
                : total == 0
                    ? 'Add a tenant to begin managing resident records.'
                    : 'Try another page of the resident directory.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.black54, fontSize: 12.5),
          ),
          if (filtered)
            TextButton.icon(
              onPressed: _clearFilters,
              icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
              label: const Text('Clear filters'),
            ),
        ],
      ),
    );
  }

  Widget _onboardingBadge(String status) {
    final (shortLabel, bg, fg) = switch (status) {
      'complete' => (
          'Onboarding complete',
          const Color(0xFFECFDF5),
          const Color(0xFF047857)
        ),
      'email_sent' => (
          'Setup email sent',
          const Color(0xFFEFF6FF),
          const Color(0xFF1D4ED8)
        ),
      'email_requested' => (
          'Email pending',
          const Color(0xFFFFFBEB),
          const Color(0xFFB45309)
        ),
      'email_failed' => (
          'Email failed',
          const Color(0xFFFEE2E2),
          const Color(0xFFB91C1C)
        ),
      'pending' => (
          'Setup pending',
          const Color(0xFFF3F4F6),
          const Color(0xFF4B5563)
        ),
      _ => (
          'Status unavailable',
          const Color(0xFFF3F4F6),
          const Color(0xFF6B7280)
        ),
    };
    return Tooltip(
      message: _onboardingLabel(status),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          shortLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ),
    );
  }

  Widget _framedTenantIcon({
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

  Widget _tenantActions(Tenant t, List<Room> rooms, List<Tenant> all,
      List<BedReservation> reservations,
      {bool compact = false}) {
    final actions = <Widget>[
      if (!allowedTenantStatuses.contains(t.status))
        Tooltip(
          message: 'Review legacy tenant status',
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              side: const BorderSide(color: Color(0xFFFDE68A)),
              foregroundColor: const Color(0xFFB45309),
              backgroundColor: const Color(0xFFFFFBEB),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.fact_check_outlined, size: 14),
            label: const Text('Review'),
            onPressed: () => _repairLegacyStatus(t),
          ),
        ),
      if (t.status != 'moved_out' && allowedTenantStatuses.contains(t.status))
        Tooltip(
          message: 'Edit tenant',
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              side: const BorderSide(color: Color(0xFFD4D4D4)),
              foregroundColor: const Color(0xFF404040),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.edit_outlined, size: 14),
            label: const Text('Edit'),
            onPressed: () => _openForm(rooms, all, reservations, existing: t),
          ),
        ),
      if (t.status == 'pending' ||
          t.status == 'active' ||
          t.status == 'temporary_away')
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE5E5E5)),
          ),
          child: PopupMenuButton<String>(
            tooltip: 'Tenant lifecycle actions',
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.more_vert,
                size: 16, color: Color(0xFF525252)),
            onSelected: (action) => action == 'resend_onboarding'
                ? _sendTenantOnboardingEmail(t.id)
                : _transitionLifecycle(t, action),
            itemBuilder: (_) => [
              if (t.onboardingStatus != 'complete' && t.hasRealEmail)
                PopupMenuItem(
                  value: 'resend_onboarding',
                  child: Text(t.onboardingStatus == 'email_failed'
                      ? 'Retry password setup email'
                      : t.onboardingStatus == 'email_sent'
                          ? 'Resend password setup email'
                          : 'Send password setup email'),
                ),
              if (t.status == 'pending' &&
                  (t.scheduledMoveInDate ?? t.moveInDate) != null)
                const PopupMenuItem(
                    value: 'activate', child: Text('Activate Tenant Now')),
              if (t.status == 'active')
                const PopupMenuItem(
                    value: 'temporary_away',
                    child: Text('Mark Temporary Away')),
              if (t.status == 'temporary_away')
                const PopupMenuItem(
                    value: 'return_to_active', child: Text('Return to Active')),
              if (t.status == 'active' || t.status == 'temporary_away')
                const PopupMenuItem(
                    value: 'move_out', child: Text('Process Move-Out')),
            ],
          ),
        ),
      if (t.status != 'moved_out' && allowedTenantStatuses.contains(t.status))
        _framedTenantIcon(
          icon: Icons.delete_outline,
          tooltip: 'Delete tenant',
          color: const Color(0xFFE11D48),
          borderColor: const Color(0xFFFFCDD2),
          onPressed: () => _delete(t),
        ),
    ];
    return compact
        ? Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: actions,
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                actions[i],
              ],
            ],
          );
  }

  String _orDash(String? s) => s == null || s.trim().isEmpty ? '—' : s.trim();

  Widget _roomChip(Tenant t) {
    if (t.roomNumber == null || t.roomNumber!.isEmpty) return const Text('—');
    final bed = t.bedNumber == null || t.bedNumber!.isEmpty
        ? ''
        : ' · Bed ${t.bedNumber}';
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: kBrandTint,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kMaroon.withValues(alpha: 0.14)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bed_outlined, size: 13, color: kMaroon),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '${t.roomNumber}$bed',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: kMaroonDark,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emergency(Tenant t) {
    if (!t.hasEmergency) return const Text('—');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: t.emergencyName.isEmpty ? '—' : t.emergencyName,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (t.emergencyRelationship.isNotEmpty)
              TextSpan(
                  text: ' (${t.emergencyRelationship})',
                  style: const TextStyle(color: Colors.black54)),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (t.emergencyNumber.isNotEmpty)
          Text(t.emergencyNumber,
              style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
      ],
    );
  }

  Widget _statusPill(String status) {
    final (bg, fg) = switch (status) {
      'active' => (const Color(0xFFE8F8F0), const Color(0xFF059669)),
      'pending' => (const Color(0xFFFEF3C7), const Color(0xFFD97706)),
      'temporary_away' => (const Color(0xFFEDE9FE), const Color(0xFF6D28D9)),
      'moved_out' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFE5E5E5), Colors.black54),
    };
    return Pill(
      status == 'unknown' ? 'Needs review' : _cap(status.replaceAll('_', ' ')),
      bg: bg,
      fg: fg,
    );
  }

  Widget _pager(int page, int pages) {
    Widget nav(String label, VoidCallback? onTap) => TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
              foregroundColor: Colors.black54, minimumSize: const Size(0, 36)),
          child: Text(label, style: const TextStyle(fontSize: 12.5)),
        );
    final from = max(0, page - 2);
    final to = min(pages, from + 5);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      nav('« Previous',
          page > 0 ? () => setState(() => _page = page - 1) : null),
      for (var i = from; i < to; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _page = i),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: i == page ? kMaroon : Colors.transparent,
                  borderRadius: BorderRadius.circular(8)),
              child: Text('${i + 1}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: i == page ? Colors.white : Colors.black54)),
            ),
          ),
        ),
      nav('Next »',
          page < pages - 1 ? () => setState(() => _page = page + 1) : null),
    ]);
  }
}

// ===================================================================== small widgets

class _FlashBanner extends StatelessWidget {
  final String message;
  final VoidCallback onClose;
  const _FlashBanner(this.message, {required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFE8F8F0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Row(children: [
        Expanded(
            child: Text(message,
                style: const TextStyle(
                    color: Color(0xFF047857), fontWeight: FontWeight.w500))),
        InkWell(
            onTap: onClose,
            child: const Icon(Icons.close, size: 18, color: Color(0xFF047857))),
      ]),
    );
  }
}

class _StatData {
  final String label, value, note;
  final IconData icon;
  final Color bg, fg;
  const _StatData(
    this.label,
    this.value,
    this.note,
    this.icon, {
    this.bg = _kPink,
    this.fg = kMaroon,
  });
}

class _StatRow extends StatelessWidget {
  final List<_StatData> stats;
  const _StatRow({required this.stats});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, cons) {
      const gap = 16.0;
      final perRow = cons.maxWidth >= 900 ? 4 : (cons.maxWidth >= 360 ? 2 : 1);
      final w = (cons.maxWidth - gap * (perRow - 1)) / perRow;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final s in stats)
            SizedBox(
              width: w,
              child: AppCard(
                padding: const EdgeInsets.all(20),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.label.toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.black45,
                                  letterSpacing: 0.5)),
                          const SizedBox(height: 6),
                          Text(s.value,
                              style: const TextStyle(
                                  fontSize: 26, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(s.note,
                              style: const TextStyle(
                                  fontSize: 12, color: Colors.black54)),
                        ],
                      ),
                    ),
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                          color: s.bg, borderRadius: BorderRadius.circular(12)),
                      child: Icon(s.icon, size: 20, color: s.fg),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _FilterDropdown extends StatelessWidget {
  final String value;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;
  const _FilterDropdown(
      {required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD4D4D4)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          items: items,
          onChanged: onChanged,
          isExpanded: true,
          style: const TextStyle(fontSize: 14, color: Colors.black87),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}

class _GradientButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  const _GradientButton({
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.7 : 1,
      child: Material(
        color: Colors.transparent,
        child: Ink(
          height: 48,
          decoration: BoxDecoration(
              gradient: _kGradient, borderRadius: BorderRadius.circular(12)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : Text(label,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 15)),
            ),
          ),
        ),
      ),
    );
  }
}

// ===================================================================== add / edit dialog

class _Saved {
  final bool created;
  final String name, username;
  final String? tenantId;
  const _Saved(
      {required this.created,
      required this.name,
      required this.username,
      this.tenantId});
}

class _TenantDialog extends StatefulWidget {
  final List<Room> rooms;
  final List<Tenant> tenants;
  final List<BedReservation> reservations;
  final Tenant? existing;
  const _TenantDialog(
      {required this.rooms,
      required this.tenants,
      required this.reservations,
      this.existing});

  @override
  State<_TenantDialog> createState() => _TenantDialogState();
}

class _TenantDialogState extends State<_TenantDialog> {
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _contact = TextEditingController();
  final _street = TextEditingController();
  final _manualAddress = TextEditingController();
  final _emName = TextEditingController();
  final _emNumber = TextEditingController();

  String? _roomId;
  String? _bed;
  String? _relationship;
  String _status = 'pending';
  DateTime? _moveIn;

  // Address (PSGC)
  bool _manual = false;
  String? _addressNote;
  bool _loadingProvinces = false,
      _loadingCities = false,
      _loadingBarangays = false;
  List<PsgcItem> _provinces = [], _cities = [], _barangays = [];
  PsgcItem? _province, _city, _barangay;

  bool _busy = false;
  String? _error;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final t = widget.existing;
    if (t != null) {
      _name.text = t.fullName;
      _username.text = t.username;
      _contact.text = t.contactNumber ?? '';
      final existingRoom = widget.rooms.where((r) => r.id == t.roomId);
      _roomId = existingRoom.isEmpty ? null : t.roomId;
      final currentRoom = existingRoom.isEmpty ? null : existingRoom.first;
      _bed = currentRoom == null
          ? t.bedNumber
          : canonicalBedLabel(currentRoom.capacity, t.bedNumber) ?? t.bedNumber;
      _error = _existingAssignmentError;
      _status = allowedTenantStatuses.contains(t.status) ? t.status : 'unknown';
      _moveIn = t.moveInDate;
      _emName.text = t.emergencyName;
      _emNumber.text = t.emergencyNumber;
      _relationship =
          t.emergencyRelationship.isEmpty ? null : t.emergencyRelationship;
      _street.text = t.street;
    }
    if (t != null && t.province.isEmpty && t.addressLine.isNotEmpty) {
      // The address was typed, not picked from the list.
      _manual = true;
      _manualAddress.text = t.addressLine;
    } else {
      _loadProvinces(restore: t);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _username,
      _contact,
      _street,
      _manualAddress,
      _emName,
      _emNumber
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ rooms & beds
  Room? get _room {
    for (final r in widget.rooms) {
      if (r.id == _roomId) return r;
    }
    return null;
  }

  List<String> get _freeBeds {
    final room = _room;
    if (room == null) return [];
    final existing = widget.existing;
    if (room.status == 'maintenance') {
      if (existing == null || existing.roomId != room.id) return [];
      final existingBed = canonicalBedLabel(room.capacity, existing.bedNumber);
      if (existingBed == null ||
          bedHasActiveAssignment(
            roomId: room.id,
            bedNumber: existingBed,
            tenants: widget.tenants,
            reservations: widget.reservations,
            excludingTenantId: existing.id,
          )) {
        return [];
      }
      return [existingBed];
    }
    return availableBedLabels(
      room: room,
      tenants: widget.tenants,
      reservations: widget.reservations,
      excludingTenantId: widget.existing?.id,
    );
  }

  String _bedspaceChoiceLabel(Room room, String legacyLabel) {
    final index = bedLabels(room.capacity).indexWhere(
      (label) => label.toLowerCase() == legacyLabel.toLowerCase(),
    );
    if (index < 0) return 'Bed $legacyLabel (legacy assignment)';
    final position = index.isEven ? 'Upper' : 'Lower';
    return 'Bunk ${index ~/ 2 + 1} — $position (Bed $legacyLabel)';
  }

  Future<void> _validatePersistentBedspaceSelection(
      Room room, String bed) async {
    final existing = widget.existing;
    final sameAssignment = existing != null &&
        existing.roomId == room.id &&
        canonicalBedLabel(room.capacity, existing.bedNumber)?.toLowerCase() ==
            bed.toLowerCase();
    // Preserve profile-only edits for an unchanged legacy assignment. Any new
    // or changed placement must use initialized, consistent canonical inventory.
    if (sameAssignment) return;
    final inventory = await Db.roomBedspaces(room.id).first;
    if (inventory.length != room.capacity) {
      throw StateError(
          'Room ${room.roomNumber} bedspace inventory is not initialized. Initialize it from Rooms before assigning a tenant.');
    }
    final occupancy = calculateRoomBedspaceOccupancy(
      room: room,
      tenants: widget.tenants,
      reservations: widget.reservations,
      inventory: inventory,
    );
    if (!occupancy.inventoryInitialized || occupancy.needsReview > 0) {
      throw StateError(
          'Room ${room.roomNumber} bedspace inventory or assignments need review before assigning a tenant.');
    }
    final space = occupancy.bedspaces.where(
        (item) => item.legacyBedNumber.toLowerCase() == bed.toLowerCase());
    if (space.length != 1 || space.single.status != BedspaceStatus.available) {
      throw StateError(
          'That bunk position is no longer available. Refresh and choose another.');
    }
  }

  String? get _existingAssignmentError {
    final tenant = widget.existing;
    if (tenant == null) return null;
    final roomId = tenant.roomId?.trim();
    final bedNumber = tenant.bedNumber?.trim();
    final hasRoom = roomId != null && roomId.isNotEmpty;
    final hasBed = bedNumber != null && bedNumber.isNotEmpty;
    if (hasRoom != hasBed) {
      return 'The tenant has an incomplete room/bed assignment. Resolve it before editing.';
    }
    if (!hasRoom) {
      if (tenant.roomNumber?.trim().isNotEmpty == true) {
        return 'The tenant has a room number without a room/bed assignment. Resolve it before editing.';
      }
      return null;
    }
    if (tenant.roomId != roomId) {
      return 'The tenant’s room identifier is malformed. Resolve the assignment before editing.';
    }
    Room? existingRoom;
    for (final room in widget.rooms) {
      if (room.id == roomId) {
        existingRoom = room;
        break;
      }
    }
    if (existingRoom == null) {
      return 'The tenant’s existing room no longer exists. Resolve the assignment before editing.';
    }
    if (tenant.roomNumber != existingRoom.roomNumber) {
      return 'The tenant’s room number does not match the existing room. Resolve the assignment before editing.';
    }
    if (existingRoom.status != 'available' &&
        existingRoom.status != 'maintenance') {
      return 'The tenant’s existing room has an invalid status. Resolve the assignment before editing.';
    }
    final existingBed = canonicalBedLabel(existingRoom.capacity, bedNumber);
    if (existingBed == null) {
      return 'The tenant’s existing bed is outside the room capacity. Resolve the assignment before editing.';
    }
    if (bedHasActiveAssignment(
      roomId: existingRoom.id,
      bedNumber: existingBed,
      tenants: widget.tenants,
      reservations: widget.reservations,
      excludingTenantId: tenant.id,
    )) {
      return 'The tenant’s existing bed conflicts with another assignment. Resolve the conflict before editing.';
    }
    return null;
  }

  // ------------------------------------------------------------ PSGC
  PsgcItem? _byName(List<PsgcItem> list, String name) {
    final n = name.trim().toLowerCase();
    for (final i in list) {
      if (i.name.toLowerCase() == n) return i;
    }
    return null;
  }

  Future<void> _loadProvinces({Tenant? restore}) async {
    setState(() => _loadingProvinces = true);
    try {
      final list = await PsgcService.provinces();
      if (!mounted) return;
      setState(() {
        _provinces = list;
        _loadingProvinces = false;
        _addressNote = null;
      });
      if (restore != null && restore.province.isNotEmpty) {
        await _restore(restore);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingProvinces = false;
        _manual = true;
        _addressNote =
            'Could not load the address list. Type the address instead.';
        if (restore != null && _manualAddress.text.isEmpty) {
          _manualAddress.text = restore.addressLine;
        }
      });
    }
  }

  /// Re-select the saved province / city / barangay when editing.
  Future<void> _restore(Tenant t) async {
    try {
      final p = _byName(_provinces, t.province);
      if (p == null) throw Exception('province');
      setState(() {
        _province = p;
        _loadingCities = true;
      });
      final cities = await PsgcService.cities(p);
      if (!mounted) return;
      final c = _byName(cities, t.city);
      setState(() {
        _cities = cities;
        _city = c;
        _loadingCities = false;
      });
      if (c == null) return;
      setState(() => _loadingBarangays = true);
      final barangays = await PsgcService.barangays(c);
      if (!mounted) return;
      setState(() {
        _barangays = barangays;
        _barangay = _byName(barangays, t.barangay);
        _loadingBarangays = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingCities = false;
        _loadingBarangays = false;
        _manual = true;
        _manualAddress.text = t.addressLine;
      });
    }
  }

  Future<void> _pickProvince(String? code) async {
    final found = _provinces.where((e) => e.code == code).toList();
    if (found.isEmpty) return;
    final p = found.first;
    setState(() {
      _province = p;
      _city = null;
      _barangay = null;
      _cities = [];
      _barangays = [];
      _loadingCities = true;
    });
    try {
      final list = await PsgcService.cities(p);
      if (!mounted || _province?.code != p.code) return;
      setState(() {
        _cities = list;
        _loadingCities = false;
      });
    } catch (_) {
      _psgcFailed();
    }
  }

  Future<void> _pickCity(String? code) async {
    final found = _cities.where((e) => e.code == code).toList();
    if (found.isEmpty) return;
    final c = found.first;
    setState(() {
      _city = c;
      _barangay = null;
      _barangays = [];
      _loadingBarangays = true;
    });
    try {
      final list = await PsgcService.barangays(c);
      if (!mounted || _city?.code != c.code) return;
      setState(() {
        _barangays = list;
        _loadingBarangays = false;
      });
    } catch (_) {
      _psgcFailed();
    }
  }

  void _psgcFailed() {
    if (!mounted) return;
    setState(() {
      _loadingCities = false;
      _loadingBarangays = false;
      _manual = true;
      _addressNote =
          'Could not load the address list. Type the address instead.';
    });
  }

  void _toggleManual() {
    setState(() {
      _manual = !_manual;
      _addressNote = null;
    });
    if (!_manual && _provinces.isEmpty && !_loadingProvinces) _loadProvinces();
  }

  // ------------------------------------------------------------ save
  Future<void> _save() async {
    if (_editing && !allowedTenantStatuses.contains(widget.existing!.status)) {
      return setState(() {
        _error = 'This tenant has an unrecognized lifecycle status '
            '(${widget.existing!.status}). Review the record before editing.';
      });
    }
    final name = _name.text.trim();
    final login = _username.text.trim().toLowerCase();
    if (name.isEmpty || login.isEmpty) {
      return setState(() => _error = _editing
          ? 'Enter the full name.'
          : 'Enter the full name and the email.');
    }
    // New tenants sign in with their email, so a password-reset link can reach them.
    if (!_editing && InputValidation.emailError(login) != null) {
      return setState(() =>
          _error = 'Enter a valid email address. The tenant signs in with it.');
    }
    final contact = _contact.text.trim();
    if (_status == 'active' && _moveIn == null) {
      return setState(() =>
          _error = 'An Active tenant must have an official move-in date.');
    }
    final normalizedContact = contact.isEmpty
        ? ''
        : InputValidation.normalizePhilippineMobile(contact);
    if (contact.isNotEmpty && normalizedContact == null) {
      return setState(() =>
          _error = 'Enter a valid Philippine mobile number (09XXXXXXXXX).');
    }
    final emNumber = _emNumber.text.trim();
    final normalizedEmergencyNumber = emNumber.isEmpty
        ? ''
        : InputValidation.normalizePhilippineMobile(emNumber);
    if (emNumber.isNotEmpty && normalizedEmergencyNumber == null) {
      return setState(() =>
          _error = 'Enter a valid Philippine emergency contact mobile number.');
    }
    final hasEmergencyDetails = _emName.text.trim().isNotEmpty ||
        (_relationship ?? '').isNotEmpty ||
        emNumber.isNotEmpty;
    if (hasEmergencyDetails &&
        (_emName.text.trim().isEmpty ||
            (_relationship ?? '').isEmpty ||
            emNumber.isEmpty)) {
      return setState(() => _error =
          'Complete the emergency contact name, relationship, and number.');
    }
    final assignmentError = _existingAssignmentError;
    if (assignmentError != null) {
      return setState(() => _error = assignmentError);
    }
    final room = _room;
    final bed = _freeBeds.contains(_bed) ? _bed : null;
    if (room == null || bed == null) {
      return setState(() => _error = _editing &&
              _roomId == widget.existing?.roomId
          ? 'The existing room/bed assignment is invalid or conflicting. Resolve it before saving.'
          : 'Choose a room and a bed.');
    }
    try {
      await _validatePersistentBedspaceSelection(room, bed);
    } catch (error) {
      return setState(
          () => _error = error.toString().replaceFirst('Bad state: ', ''));
    }

    var province = '', city = '', barangay = '', street = '', address = '';
    if (_manual) {
      address = _manualAddress.text.trim();
    } else {
      province = _province?.name ?? '';
      city = _city?.name ?? '';
      barangay = _barangay?.name ?? '';
      street = _street.text.trim();
      address = Db.buildAddress(
          street: street, barangay: barangay, city: city, province: province);
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editing) {
        await Db.updateTenant(
          widget.existing!.id,
          fullName: name,
          contactNumber: normalizedContact ?? '',
          room: room,
          bed: bed,
          moveIn: _moveIn,
          status: _status,
          province: province,
          city: city,
          barangay: barangay,
          street: street,
          address: address,
          emergencyName: _emName.text,
          emergencyRelationship: _relationship ?? '',
          emergencyNumber: normalizedEmergencyNumber ?? '',
        );
        if (mounted) {
          Navigator.pop(
              context, _Saved(created: false, name: name, username: login));
        }
      } else {
        final tenantId = await Db.createTenant(
          fullName: name,
          loginId: login,
          contactNumber: normalizedContact ?? '',
          room: room,
          bed: bed,
          moveIn: _moveIn,
          status: _status,
          province: province,
          city: city,
          barangay: barangay,
          street: street,
          address: address,
          emergencyName: _emName.text,
          emergencyRelationship: _relationship ?? '',
          emergencyNumber: normalizedEmergencyNumber ?? '',
        );
        if (mounted) {
          Navigator.pop(
              context,
              _Saved(
                  created: true,
                  name: name,
                  username: login,
                  tenantId: tenantId));
        }
      }
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message.toString());
    } catch (error) {
      if (mounted) {
        final duplicateEmail = error is FirebaseFunctionsException
            ? adminAccountEmailConflictMessage(
                code: error.code, details: error.details)
            : null;
        setState(() => _error = duplicateEmail ??
            _operationError(
                error, 'Could not save the tenant. Please try again.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ UI helpers
  static const _hint = TextStyle(color: Color(0xFF9CA3AF), fontSize: 14);

  InputDecoration _deco({String? hint, bool enabled = true, Widget? suffix}) =>
      InputDecoration(
        hintText: hint,
        hintStyle: _hint,
        isDense: true,
        suffixIcon: suffix,
        filled: true,
        fillColor: enabled ? Colors.white : const Color(0xFFF1F1F1),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFD4D4D4))),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFD4D4D4))),
        disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFE5E5E5))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: kMaroon)),
      );

  Widget _labeled(String label, Widget child) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87)),
          const SizedBox(height: 6),
          child,
        ],
      );

  Widget _two(Widget a, Widget b) => LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 400
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [a, const SizedBox(height: 12), b],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: a),
                  const SizedBox(width: 12),
                  Expanded(child: b)
                ],
              ),
      );

  Widget _dropdown({
    Key? key,
    required String? value,
    required String hint,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?>? onChanged,
  }) {
    return DropdownButtonFormField<String>(
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: _deco(enabled: onChanged != null),
      hint: Text(hint, style: _hint, overflow: TextOverflow.ellipsis),
      disabledHint: Text(hint, style: _hint, overflow: TextOverflow.ellipsis),
      style: const TextStyle(fontSize: 14, color: Colors.black87),
      items: items,
      onChanged: onChanged,
    );
  }

  List<DropdownMenuItem<String>> _psgcItems(List<PsgcItem> list) => [
        for (final i in list)
          DropdownMenuItem(
              value: i.code,
              child: Text(i.name, overflow: TextOverflow.ellipsis))
      ];

  Widget _addressSection() {
    final link = InkWell(
      onTap: _toggleManual,
      child: Text(_manual ? 'Pick from list' : 'Type it instead',
          style: const TextStyle(color: kMaroon, fontSize: 12.5)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Address',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            link
          ],
        ),
        const SizedBox(height: 6),
        if (_addressNote != null)
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_addressNote!,
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFFD97706)))),
        if (_manual)
          TextField(
            controller: _manualAddress,
            minLines: 2,
            maxLines: 3,
            textCapitalization: TextCapitalization.words,
            decoration:
                _deco(hint: 'e.g. Zone 3, Luna Weste, Umingan, Pangasinan'),
          )
        else ...[
          _two(
            _dropdown(
              value: _province?.code,
              hint: _loadingProvinces
                  ? 'Loading provinces...'
                  : 'Select province',
              items: _psgcItems(_provinces),
              onChanged: _loadingProvinces || _provinces.isEmpty
                  ? null
                  : _pickProvince,
            ),
            _dropdown(
              key: ValueKey('city-${_province?.code}-${_cities.length}'),
              value: _city?.code,
              hint: _loadingCities ? 'Loading...' : 'City / Municipality',
              items: _psgcItems(_cities),
              onChanged: _cities.isEmpty ? null : _pickCity,
            ),
          ),
          const SizedBox(height: 12),
          _two(
            _dropdown(
              key: ValueKey('brgy-${_city?.code}-${_barangays.length}'),
              value: _barangay?.code,
              hint: _loadingBarangays ? 'Loading...' : 'Barangay',
              items: _psgcItems(_barangays),
              onChanged: _barangays.isEmpty
                  ? null
                  : (c) => setState(() =>
                      _barangay = _barangays.firstWhere((e) => e.code == c)),
            ),
            TextField(
              controller: _street,
              textCapitalization: TextCapitalization.words,
              decoration: _deco(hint: 'Purok / Street (optional)'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _moveInField() {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          initialDate: _moveIn ?? DateTime.now(),
          firstDate: DateTime(2020),
          lastDate: DateTime(2040),
        );
        if (d != null) setState(() => _moveIn = d);
      },
      child: InputDecorator(
        decoration: _deco(
            suffix: const Icon(Icons.calendar_today_outlined,
                size: 18, color: Colors.black54)),
        child: Text(
          _moveIn == null
              ? 'mm/dd/yyyy'
              : DateFormat('MM/dd/yyyy').format(_moveIn!),
          style: _moveIn == null
              ? _hint
              : const TextStyle(fontSize: 14, color: Colors.black87),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rel = _relationship;
    final relationships = [
      ..._kRelationships,
      if (rel != null && !_kRelationships.contains(rel)) rel
    ];
    // Older tenants may still have a plain username; their login cannot be changed.
    final legacyUsername = _editing && !widget.existing!.username.contains('@');

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_editing ? 'Edit Tenant' : 'Add Tenant',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                  _editing
                      ? 'Update the tenant details and room placement.'
                      : 'Create a boarder account and place them in a room.',
                  style: const TextStyle(color: Colors.black54, fontSize: 13)),
              const SizedBox(height: 16),
              _labeled(
                  'Full Name',
                  TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      decoration: _deco(hint: 'e.g. Juan Dela Cruz'))),
              const SizedBox(height: 14),
              _two(
                _labeled(
                  legacyUsername ? 'Username' : 'Email',
                  TextField(
                      controller: _username,
                      enabled: !_editing,
                      autocorrect: false,
                      keyboardType: TextInputType.emailAddress,
                      decoration: _deco(
                          hint: _editing ? null : 'juan@gmail.com',
                          enabled: !_editing)),
                ),
                _labeled(
                  'Contact Number',
                  TextField(
                      controller: _contact,
                      keyboardType: TextInputType.phone,
                      decoration: _deco(hint: '09*********')),
                ),
              ),
              if (!_editing) ...[
                const SizedBox(height: 6),
                const Text(
                  'The tenant signs in with this email.',
                  style: TextStyle(fontSize: 11.5, color: Colors.black45),
                ),
              ],
              const SizedBox(height: 14),
              _two(
                _labeled(
                  'Room',
                  _dropdown(
                    value: _roomId,
                    hint: 'Select a room',
                    items: [
                      for (final r in widget.rooms.where((room) =>
                          room.status == 'available' ||
                          widget.existing?.roomId == room.id))
                        DropdownMenuItem(
                          value: r.id,
                          child: Text(
                            r.status == 'maintenance'
                                ? 'Room ${r.roomNumber} (Maintenance · current assignment)'
                                : r.status != 'available' || r.capacity < 1
                                    ? 'Room ${r.roomNumber} (Needs status review)'
                                    : '${r.roomNumber} (${availableBedLabels(room: r, tenants: widget.tenants, reservations: widget.reservations, excludingTenantId: widget.existing?.id).length} free)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (id) => setState(() {
                      _roomId = id;
                      _bed = null;
                    }),
                  ),
                ),
                _labeled(
                  'Bunk / Position',
                  _room == null
                      ? _dropdown(
                          key: ValueKey('bed-$_roomId'),
                          value: null,
                          hint: 'Select a room first',
                          items: const [],
                          onChanged: null,
                        )
                      : StreamBuilder<List<Bedspace>>(
                          key: ValueKey('bedspace-$_roomId'),
                          stream: Db.roomBedspaces(_room!.id),
                          builder: (context, inventorySnap) {
                            final room = _room!;
                            final inventoryReady = inventorySnap.hasData &&
                                inventorySnap.data!.length == room.capacity;
                            final occupancy = inventoryReady
                                ? calculateRoomBedspaceOccupancy(
                                    room: room,
                                    tenants: widget.tenants,
                                    reservations: widget.reservations,
                                    inventory: inventorySnap.data!,
                                  )
                                : null;
                            final isCurrentBed = _editing &&
                                widget.existing!.roomId == room.id &&
                                canonicalBedLabel(room.capacity,
                                            widget.existing!.bedNumber)
                                        ?.toLowerCase() ==
                                    _bed?.toLowerCase();
                            final selectable = occupancy != null &&
                                    occupancy.inventoryInitialized &&
                                    occupancy.needsReview == 0
                                ? occupancy.bedspaces
                                    .where((space) =>
                                        space.status ==
                                            BedspaceStatus.available ||
                                        (isCurrentBed &&
                                            space.legacyBedNumber
                                                    .toLowerCase() ==
                                                _bed?.toLowerCase()))
                                    .map((space) => space.legacyBedNumber)
                                    .toList()
                                : (isCurrentBed ? [_bed!] : <String>[]);
                            final hint = inventorySnap.hasError
                                ? 'Inventory access unavailable'
                                : !inventorySnap.hasData
                                    ? 'Loading canonical bedspaces…'
                                    : !inventoryReady
                                        ? 'Initialize room bedspaces first'
                                        : occupancy!.needsReview > 0
                                            ? 'Resolve inventory conflicts first'
                                            : selectable.isEmpty
                                                ? 'No available bunk positions'
                                                : 'Select a bunk position';
                            return _dropdown(
                              key: ValueKey('bed-$_roomId'),
                              value: selectable.contains(_bed) ? _bed : null,
                              hint: hint,
                              items: [
                                for (final b in selectable)
                                  DropdownMenuItem(
                                      value: b,
                                      child: Text(
                                          '${_bedspaceChoiceLabel(room, b)}${isCurrentBed && b.toLowerCase() == _bed?.toLowerCase() ? ' · Current' : ''}'))
                              ],
                              onChanged: selectable.isEmpty ||
                                      inventorySnap.hasError ||
                                      !inventorySnap.hasData
                                  ? null
                                  : (b) => setState(() => _bed = b),
                            );
                          },
                        ),
                ),
              ),
              const SizedBox(height: 14),
              _addressSection(),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _kLine)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Emergency Contact',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    _two(
                      _labeled(
                          'Contact Name',
                          TextField(
                              controller: _emName,
                              textCapitalization: TextCapitalization.words,
                              decoration: _deco(hint: 'Gloria Cruz'))),
                      _labeled(
                        'Relationship',
                        _dropdown(
                          value: _relationship,
                          hint: 'Select relationship',
                          items: [
                            const DropdownMenuItem(
                                value: '', child: Text('None (clear contact)')),
                            for (final r in relationships)
                              DropdownMenuItem(value: r, child: Text(r))
                          ],
                          onChanged: (v) => setState(() => _relationship = v),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _labeled(
                        'Contact Number',
                        TextField(
                            controller: _emNumber,
                            keyboardType: TextInputType.phone,
                            decoration: _deco(hint: '09**********'))),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _two(
                _labeled(
                  'Status',
                  _editing
                      ? InputDecorator(
                          decoration: _deco(),
                          child: Text(_status == 'unknown'
                              ? 'Needs status review'
                              : _cap(_status.replaceAll('_', ' '))),
                        )
                      : _dropdown(
                          value: _status,
                          hint: 'Status',
                          items: [
                            for (final s in _kCreateStatuses)
                              DropdownMenuItem(value: s, child: Text(_cap(s)))
                          ],
                          onChanged: (v) =>
                              setState(() => _status = v ?? 'pending'),
                        ),
                ),
                _labeled('Move-in Date', _moveInField()),
              ),
              if (!_editing) ...[
                const SizedBox(height: 12),
                const Text(
                  'DormEase creates the sign-in account and reserves the selected bed first. Afterward, it requests a password setup email; delivery is not guaranteed.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
              if (_busy && !_editing) ...[
                const SizedBox(height: 8),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Creating the sign-in account and saving the room/bed assignment. This can take several seconds.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.black54,
                        side: const BorderSide(color: Color(0xFFD4D4D4))),
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: _GradientButton(
                        label: _editing ? 'Save Changes' : 'Add Tenant',
                        busy: _busy,
                        onPressed: _busy ? null : _save)),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemoveTenantDialog extends StatelessWidget {
  final Tenant tenant;
  const _RemoveTenantDialog({required this.tenant});

  @override
  Widget build(BuildContext context) {
    final room = (tenant.roomNumber ?? '').trim();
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
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                    color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                child: const Icon(Icons.error_outline,
                    color: Color(0xFFC00000), size: 28),
              ),
              const SizedBox(height: 16),
              Text(
                  room.isEmpty
                      ? 'Remove ${tenant.fullName}?'
                      : 'Remove ${tenant.fullName} from $room?',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text(
                  'This permanently removes the tenant account and frees their bed. Tenants with billing or maintenance history must use Process Move-Out so their records are preserved.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54, fontSize: 12.5)),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: const Color(0xFFF4F4F5),
                        foregroundColor: Colors.black87,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: const Color(0xFFC00000),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete'),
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
