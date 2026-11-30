import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:firebase_core/firebase_core.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'announcements_screen.dart';
import 'ask_ai_screen.dart';
import 'history_screen.dart';
import 'notices.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'report_issue_screen.dart';
import 'tenant_utils.dart';
import 'upload_proof_screen.dart';

/// The resident app: bottom navigation with Home, History, Ask AI, Profile,
/// and a centre Report button for the assigned room's maintenance form.
class TenantHome extends StatefulWidget {
  final AppUser user;
  const TenantHome({super.key, required this.user});

  @override
  State<TenantHome> createState() => _TenantHomeState();
}

class _TenantHomeState extends State<TenantHome> {
  int _index = 0;
  int _billingGeneration = 0;
  bool _refreshingLateFees = false;

  void _retryBillingStream() => setState(() => _billingGeneration++);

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
              'Could not refresh late fees. Your displayed balance may be out of date.',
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

  @override
  void initState() {
    super.initState();
    _refreshLateFees();
  }

  void _reportIssue(Tenant? tenant) {
    if (tenant?.roomId == null) {
      toast(context, 'You are not assigned to a room yet.');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportIssueScreen(tenant: tenant!)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    return StreamBuilder<Tenant?>(
      stream: Db.tenantProfile(user.uid),
      builder: (context, tSnap) {
        if (tSnap.hasError) {
          return _tenantProfileUnavailable(
            'Could not load your tenant profile. Check your connection and try again.',
          );
        }
        if (tSnap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        if (tSnap.data == null) {
          return _tenantProfileUnavailable(
            'Your tenant profile could not be found. Please contact the dorm administrator.',
          );
        }
        return StreamBuilder<List<Bill>>(
          key: ValueKey('tenant-home-bills-$_billingGeneration'),
          stream: Db.tenantBills(user.uid),
          builder: (context, bSnap) {
            if (bSnap.hasError && kDebugMode) {
              final error = bSnap.error;
              if (error is FirebaseException) {
                debugPrint(
                    'Db.tenantBills failed (${error.plugin}:${error.code}).');
              } else {
                debugPrint('Db.tenantBills failed (${error.runtimeType}).');
              }
            }
            if (!bSnap.hasData && !bSnap.hasError) {
              return const Scaffold(
                  body: Center(child: CircularProgressIndicator()));
            }
            final tenant = tSnap.data!;
            final bills = bSnap.data ?? const <Bill>[];
            final billingError = bSnap.hasError;
            // While typing (Ask AI), hide the bar so it does not ride on top of the keyboard.
            final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

            return Scaffold(
              body: IndexedStack(
                index: _index,
                children: [
                  billingError
                      ? _BillingFeedUnavailable(onRetry: _retryBillingStream)
                      : _HomeTab(
                          user: user,
                          tenant: tenant,
                          bills: bills,
                          onSeeHistory: () => setState(() => _index = 1),
                          onNavigateTab: (tab) => setState(() => _index = tab),
                        ),
                  HistoryScreen(
                    user: user,
                    bills: bills,
                    paymentError: billingError,
                    onRetryPayments: _retryBillingStream,
                  ),
                  AskAiScreen(
                      user: user,
                      tenant: tenant,
                      bills: bills,
                      billingDataUnavailable: billingError,
                      bottomGap: keyboardOpen ? 10 : 36),
                  ProfileScreen(user: user, tenant: tenant),
                ],
              ),
              floatingActionButtonLocation:
                  FloatingActionButtonLocation.centerDocked,
              floatingActionButton: keyboardOpen
                  ? null
                  : FloatingActionButton(
                      backgroundColor: kMaroon,
                      foregroundColor: Colors.white,
                      elevation: 3,
                      shape: const CircleBorder(),
                      tooltip: 'Report an issue',
                      onPressed: () => _reportIssue(tenant),
                      child: const Icon(DormEaseIcons.maintenance, size: 28),
                    ),
              bottomNavigationBar: keyboardOpen
                  ? null
                  : BottomAppBar(
                      color: Colors.white,
                      surfaceTintColor: Colors.transparent,
                      shape: const CircularNotchedRectangle(),
                      notchMargin: 8,
                      height: 64,
                      padding: EdgeInsets.zero,
                      child: Row(
                        children: [
                          _NavItem(
                              icon: DormEaseIcons.home,
                              activeIcon: DormEaseIcons.home,
                              label: 'Home',
                              selected: _index == 0,
                              onTap: () => setState(() => _index = 0)),
                          _NavItem(
                              icon: DormEaseIcons.history,
                              activeIcon: DormEaseIcons.history,
                              label: 'History',
                              selected: _index == 1,
                              onTap: () => setState(() => _index = 1)),
                          const Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: EdgeInsets.only(bottom: 6),
                                child: Text('Report',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: kMaroon,
                                        fontWeight: FontWeight.w600)),
                              ),
                            ),
                          ),
                          _NavItem(
                              icon: DormEaseIcons.assistant,
                              activeIcon: DormEaseIcons.assistant,
                              label: 'Ask AI',
                              selected: _index == 2,
                              onTap: () => setState(() => _index = 2)),
                          _NavItem(
                              icon: DormEaseIcons.profile,
                              activeIcon: DormEaseIcons.profile,
                              label: 'Profile',
                              selected: _index == 3,
                              onTap: () => setState(() => _index = 3)),
                        ],
                      ),
                    ),
            );
          },
        );
      },
    );
  }

  Widget _tenantProfileUnavailable(String message) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => setState(() {}),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _BillingFeedUnavailable extends StatelessWidget {
  final VoidCallback onRetry;
  const _BillingFeedUnavailable({required this.onRetry});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.receipt_long_outlined,
                    size: 44, color: Colors.black38),
                const SizedBox(height: 12),
                const Text('Billing information is temporarily unavailable',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                const Text(
                  'We could not load your bills. Your payment records have not been changed.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _NavItem extends StatelessWidget {
  final IconData icon, activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? kMaroon : Colors.black45;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    width: selected ? 44 : 40,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? kBrandTint : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(selected ? activeIcon : icon,
                        color: color, size: 22),
                  ),
                  const SizedBox(height: 2),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10.5,
                          color: color,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TenantRoomCard extends StatefulWidget {
  final Tenant? tenant;
  final Stream<Room?>? roomStream;

  const TenantRoomCard({super.key, required this.tenant, this.roomStream});

  @override
  State<TenantRoomCard> createState() => _TenantRoomCardState();
}

class _TenantRoomCardState extends State<TenantRoomCard> {
  Stream<Room?>? _roomStream;

  @override
  void initState() {
    super.initState();
    _updateRoomStream();
  }

  @override
  void didUpdateWidget(covariant TenantRoomCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tenant?.roomId != widget.tenant?.roomId ||
        oldWidget.roomStream != widget.roomStream) {
      _updateRoomStream();
    }
  }

  void _updateRoomStream() {
    if (widget.roomStream != null) {
      _roomStream = widget.roomStream;
      return;
    }
    final roomId = widget.tenant?.roomId;
    _roomStream = roomId == null || roomId.isEmpty ? null : Db.room(roomId);
  }

  @override
  Widget build(BuildContext context) {
    if (_roomStream == null) {
      return _card(
        roomNumber: widget.tenant?.roomNumber,
        bedNumber: widget.tenant?.bedNumber,
        detail: 'No room assignment yet',
        room: null,
      );
    }

    return StreamBuilder<Room?>(
      stream: _roomStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _card(
            roomNumber: widget.tenant?.roomNumber,
            bedNumber: widget.tenant?.bedNumber,
            detail: 'Room details unavailable',
            room: null,
          );
        }
        if (!snapshot.hasData) {
          return _card(
            roomNumber: widget.tenant?.roomNumber,
            bedNumber: widget.tenant?.bedNumber,
            detail: 'Loading room details…',
            loading: true,
            room: null,
          );
        }

        final room = snapshot.data;
        if (room == null) {
          return _card(
            roomNumber: widget.tenant?.roomNumber,
            bedNumber: widget.tenant?.bedNumber,
            detail: 'Room record unavailable',
            room: null,
          );
        }
        final details = <String>[];
        if (room.capacity > 0) {
          details
              .add('${room.capacity} ${room.capacity == 1 ? 'bed' : 'beds'}');
        }
        if (room.monthlyRate > 0) {
          details.add('${money(room.monthlyRate)}/month');
        }
        return _card(
          roomNumber: room.roomNumber.isEmpty
              ? widget.tenant?.roomNumber
              : room.roomNumber,
          bedNumber: widget.tenant?.bedNumber,
          detail:
              details.isEmpty ? 'Accommodation details' : details.join(' · '),
          room: room,
        );
      },
    );
  }

  Widget _card({
    required String? roomNumber,
    required String? bedNumber,
    required String detail,
    required Room? room,
    bool loading = false,
  }) =>
      AppCard(
        key: const ValueKey('tenant-room-card'),
        onTap: () => _showRoomDetails(
          context,
          room: room,
          loading: loading,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Expanded(
                  child: Text('Your Room',
                      style: TextStyle(fontSize: 11, color: Colors.black54)),
                ),
                Icon(Icons.chevron_right, size: 18, color: Colors.black38),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              roomLabel(roomNumber),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              bedNumber == null || bedNumber.isEmpty
                  ? 'No bed assigned'
                  : 'Bed $bedNumber',
              style: const TextStyle(fontSize: 12, color: Colors.black45),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (loading) ...[
              const SizedBox(height: 6),
              const LinearProgressIndicator(minHeight: 2),
            ],
          ],
        ),
      );

  Future<void> _showRoomDetails(
    BuildContext context, {
    required Room? room,
    required bool loading,
  }) {
    final tenant = widget.tenant;
    final roomNumber = room?.roomNumber.trim().isNotEmpty == true
        ? room!.roomNumber
        : tenant?.roomNumber;
    final bedNumber = tenant?.bedNumber?.trim();
    final hasAssignment = tenant?.roomId?.trim().isNotEmpty == true ||
        tenant?.roomNumber?.trim().isNotEmpty == true;
    final amenities = room?.amenities
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList(growable: false) ??
        const <String>[];

    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: .78,
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFD1D5DB),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Room details',
                          style: TextStyle(
                              fontSize: 19, fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close room details',
                        onPressed: () => Navigator.pop(sheetContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasAssignment ? roomLabel(roomNumber) : 'No room assigned',
                    style: const TextStyle(
                        fontSize: 22,
                        color: kMaroon,
                        fontWeight: FontWeight.w700),
                  ),
                  if (hasAssignment) ...[
                    const SizedBox(height: 16),
                    _roomDetailRow(
                      Icons.bed_outlined,
                      'Your assigned bed',
                      bedNumber == null || bedNumber.isEmpty
                          ? 'Not recorded'
                          : 'Bed $bedNumber',
                    ),
                    if (room != null && room.capacity > 0)
                      _roomDetailRow(
                        DormEaseIcons.tenants,
                        'Room capacity',
                        '${room.capacity} ${room.capacity == 1 ? 'bed' : 'beds'}',
                      ),
                    if (room != null && room.monthlyRate > 0)
                      _roomDetailRow(
                        Icons.payments_outlined,
                        'Monthly rent',
                        '${money(room.monthlyRate)}/month',
                      ),
                    if (room != null && room.status != 'unknown')
                      _roomDetailRow(
                        Icons.info_outline,
                        'Room status',
                        room.status == 'maintenance'
                            ? 'Under maintenance'
                            : room.status == 'available'
                                ? 'Available'
                                : room.status,
                      ),
                    if (loading) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(minHeight: 2),
                      const SizedBox(height: 8),
                      const Text('Loading the latest room information…'),
                    ] else if (room == null) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Some room details are unavailable right now. Your saved assignment is shown above.',
                        style: TextStyle(color: Colors.black54, height: 1.4),
                      ),
                    ],
                    if (room?.description.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 18),
                      const Text('About this room',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(room!.description.trim(),
                          style: const TextStyle(
                              color: Colors.black54, height: 1.45)),
                    ],
                    if (amenities.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const Text('Room features',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: amenities
                            .map((amenity) => Chip(label: Text(amenity)))
                            .toList(growable: false),
                      ),
                    ],
                  ] else ...[
                    const SizedBox(height: 8),
                    const Text(
                      'There is no room assignment on your tenant profile yet. Contact the front desk if you expected a room to be assigned.',
                      style: TextStyle(color: Colors.black54, height: 1.45),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _roomDetailRow(IconData icon, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: kMaroon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
        ),
      );
}

// ======================================================================= Home tab

class _HomeTab extends StatelessWidget {
  final AppUser user;
  final Tenant? tenant;
  final List<Bill> bills;
  final VoidCallback onSeeHistory;
  final ValueChanged<int> onNavigateTab;
  const _HomeTab({
    required this.user,
    required this.tenant,
    required this.bills,
    required this.onSeeHistory,
    required this.onNavigateTab,
  });

  void _push(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final open = openBill(bills);
    final shown = open ?? (bills.isNotEmpty ? bills.last : null);
    final canUpload = open?.canSubmitProof ?? false;
    final recent = bills.reversed.take(3).toList();

    return Scaffold(
      appBar: AppBar(
        title: const DormEaseBrand(iconSize: 26),
        actions: [
          _TenantNotificationBell(
            user: user,
            bills: bills,
            currentRoomNumber: tenant?.roomNumber,
            onOpen: () => _push(
              context,
              NotificationsScreen(
                user: user,
                currentRoomNumber: tenant?.roomNumber,
                onNavigateTab: onNavigateTab,
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            // Extra space at the bottom keeps the Report button clear of the last item.
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF7A1F3C), kMaroonDark],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('TENANT PORTAL',
                        style: TextStyle(
                            color: Color(0x99FFFFFF),
                            fontSize: 10,
                            letterSpacing: 1)),
                    const SizedBox(height: 8),
                    Text('Welcome back, ${user.firstName}',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    const Text('Ladies Residence',
                        style:
                            TextStyle(color: Color(0xCCFFFFFF), fontSize: 12)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, constraints) {
                final roomCard = TenantRoomCard(tenant: tenant);
                final rentCard = _RentCard(bill: shown);
                if (constraints.maxWidth < 560) {
                  return Column(
                    children: [
                      roomCard,
                      const SizedBox(height: 12),
                      rentCard,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: roomCard),
                    const SizedBox(width: 12),
                    Expanded(child: rentCard),
                  ],
                );
              }),
              if (open != null) ..._notices(open),
              if (canUpload && open != null) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () =>
                      _push(context, UploadProofScreen(bill: open)),
                  icon: const Icon(Icons.upload_outlined, size: 18),
                  label: const Text('Upload Proof'),
                ),
              ],
              const SizedBox(height: 12),
              StreamBuilder<List<Announcement>>(
                stream: Db.announcements(),
                builder: (context, snapshot) {
                  final latest = snapshot.data?.isNotEmpty == true
                      ? snapshot.data!.first
                      : null;
                  final imageUrl = _validAnnouncementImageUrl(latest?.imageUrl)
                      ? latest!.imageUrl
                      : null;
                  return AppCard(
                    padding: const EdgeInsets.all(12),
                    onTap: () => _push(context, const AnnouncementsScreen()),
                    child: Row(
                      children: [
                        if (imageUrl != null) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: Image.network(
                              imageUrl,
                              width: 76,
                              height: 76,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                width: 76,
                                height: 76,
                                color: kBrandTint,
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.broken_image_outlined,
                                  color: kMaroon,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ] else ...[
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: kBrandTint,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              DormEaseIcons.announcements,
                              color: kMaroon,
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                latest == null
                                    ? 'Announcements'
                                    : 'LATEST ANNOUNCEMENT',
                                style: const TextStyle(
                                  color: kTextSecondary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: .5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                latest?.title ?? 'Open announcements',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: kTextPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (latest != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  latest.message,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: kTextSecondary,
                                    fontSize: 12,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right, color: Colors.black38),
                      ],
                    ),
                  );
                },
              ),
              Row(
                children: [
                  const Expanded(child: SectionTitle('Recent payments')),
                  if (bills.length > 3)
                    TextButton(
                        onPressed: onSeeHistory, child: const Text('View all')),
                ],
              ),
              if (bills.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                      'No bills yet. Your admin will generate your monthly bill.',
                      style: TextStyle(color: Colors.black54)),
                ),
              for (final b in recent) BillTile(bill: b),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _notices(Bill open) {
    final list = <Widget>[];
    if (open.state == BillState.needsReview) {
      list.add(const NoticeBox(
        icon: Icons.help_outline,
        bg: Color(0xFFE5E7EB),
        fg: Color(0xFF4B5563),
        title: 'Billing status needs review',
        body: 'Contact the dorm admin before paying this bill.',
      ));
      return list;
    }
    if (!open.hasProof &&
        open.rejectionReason != null &&
        open.rejectionReason!.isNotEmpty) {
      list.add(NoticeBox(
        icon: DormEaseIcons.error,
        bg: const Color(0xFFFFE4E6),
        fg: const Color(0xFFE11D48),
        title: 'Your proof was rejected',
        body: '${open.rejectionReason} Please upload a new proof.',
      ));
    }
    if (!open.hasProof && open.reminderMessage != null) {
      list.add(NoticeBox(
        icon: Icons.notifications_active_outlined,
        bg: const Color(0xFFFFF7ED),
        fg: const Color(0xFFC2410C),
        title: 'Reminder from the admin',
        body: reminderForCurrentRoom(open, tenant?.roomNumber),
      ));
    }
    return list;
  }

  bool _validAnnouncementImageUrl(String? value) {
    if (value == null || value.isEmpty) return false;
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}

class _RentCard extends StatelessWidget {
  final Bill? bill;
  const _RentCard({required this.bill});

  @override
  Widget build(BuildContext context) {
    final b = bill;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 220;
            final title = const Text('Rent Status',
                style: TextStyle(fontSize: 11, color: Colors.black54));
            if (b == null) return title;
            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  const SizedBox(height: 6),
                  StatePill(b.state)
                ],
              );
            }
            return Row(
              children: [
                const Expanded(
                  child: Text('Rent Status',
                      style: TextStyle(fontSize: 11, color: Colors.black54)),
                ),
                StatePill(b.state),
              ],
            );
          }),
          const SizedBox(height: 8),
          if (b != null)
            Text(
              b.isSettled
                  ? 'Payment received'
                  : b.state == BillState.needsReview
                      ? 'Billing status needs Admin review'
                      : b.hasProof
                          ? 'Proof submitted · awaiting verification'
                          : 'Outstanding balance',
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          Text(
            b == null
                ? 'No bill yet'
                : money(b.isSettled
                    ? b.verifiedPaymentAmount
                    : b.outstandingBalance),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            b == null
                ? 'Your admin will generate your monthly bill.'
                : (b.state == BillState.needsReview
                    ? 'Recorded balance · not confirmed as payable'
                    : b.isSettled
                        ? 'Payment verified'
                        : 'Due ${fmtDate(b.dueDate)}'),
            style: const TextStyle(fontSize: 12, color: Colors.black45),
          ),
          if (b != null && b.state == BillState.awaiting) ...[
            const SizedBox(height: 4),
            Text(
              b.proofAmount == null
                  ? 'Submitted proof is not counted as paid yet.'
                  : 'Submitted ${money(b.proofAmount!)} · not counted as paid yet.',
              style: const TextStyle(fontSize: 10, color: Colors.black54),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (b != null) ...[
            const SizedBox(height: 4),
            Text(
              b.state == BillState.needsReview
                  ? 'Fee details need Admin review'
                  : b.lateFeeOutstanding > 0
                      ? 'Late fees: ${money(b.lateFeeOutstanding)} outstanding'
                      : (b.state == BillState.gracePeriod
                          ? 'Grace period · no late fee yet'
                          : 'Late fee: ${money(b.lateFee)}'),
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ],
        ],
      ),
    );
  }
}

class _TenantNotificationBell extends StatelessWidget {
  final AppUser user;
  final List<Bill> bills;
  final String? currentRoomNumber;
  final VoidCallback onOpen;

  const _TenantNotificationBell({
    required this.user,
    required this.bills,
    required this.currentRoomNumber,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final readStore = TenantNotificationReadStore.forUser(user.uid);
    return StreamBuilder<List<Announcement>>(
      stream: Db.announcements(),
      builder: (context, aSnap) => StreamBuilder<List<Maintenance>>(
        stream: Db.tenantMaintenance(user.uid),
        builder: (context, mSnap) {
          final notices = buildTenantNotifications(
            bills: bills,
            announcements: aSnap.data,
            maintenance: mSnap.data,
            currentRoomNumber: currentRoomNumber,
          );
          return AnimatedBuilder(
            animation: readStore,
            builder: (context, _) {
              final unread = readStore.unreadCount(notices);
              return IconButton(
                tooltip: 'Notifications',
                onPressed: onOpen,
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text(unread > 9 ? '9+' : '$unread'),
                  child: const Icon(DormEaseIcons.notifications),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
