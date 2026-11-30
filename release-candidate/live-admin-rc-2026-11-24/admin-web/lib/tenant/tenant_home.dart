import 'package:flutter/material.dart';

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
import 'qr_report_screen.dart';
import 'report_issue_screen.dart';
import 'tenant_utils.dart';
import 'upload_proof_screen.dart';

/// The resident app: bottom navigation with Home, History, Ask AI, Profile
/// and a centre QR button (scan the room code to report an issue).
class TenantHome extends StatefulWidget {
  final AppUser user;
  const TenantHome({super.key, required this.user});

  @override
  State<TenantHome> createState() => _TenantHomeState();
}

class _TenantHomeState extends State<TenantHome> {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    Db.refreshLateFees().catchError((_) {});
  }

  void _scan(Tenant? tenant) {
    if (tenant?.roomId == null) {
      toast(context, 'You are not assigned to a room yet.');
      return;
    }
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => QrReportScreen(tenant: tenant!)));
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
          stream: Db.tenantBills(user.uid),
          builder: (context, bSnap) {
            if (bSnap.hasError) {
              return const Scaffold(
                  body: Center(child: Text('Could not load your data.')));
            }
            if (!bSnap.hasData) {
              return const Scaffold(
                  body: Center(child: CircularProgressIndicator()));
            }
            final tenant = tSnap.data!;
            final bills = bSnap.data!;
            // While typing (Ask AI), hide the bar so it does not ride on top of the keyboard.
            final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;

            return Scaffold(
              body: IndexedStack(
                index: _index,
                children: [
                  _HomeTab(
                    user: user,
                    tenant: tenant,
                    bills: bills,
                    onSeeHistory: () => setState(() => _index = 1),
                  ),
                  HistoryScreen(user: user, bills: bills),
                  AskAiScreen(
                      user: user,
                      tenant: tenant,
                      bills: bills,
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
                      tooltip: 'Scan QR to report an issue',
                      onPressed: () => _scan(tenant),
                      child: const Icon(Icons.qr_code_scanner, size: 28),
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
                              icon: Icons.home_outlined,
                              activeIcon: Icons.home,
                              label: 'Home',
                              selected: _index == 0,
                              onTap: () => setState(() => _index = 0)),
                          _NavItem(
                              icon: Icons.history,
                              activeIcon: Icons.history,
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
                              icon: Icons.auto_awesome_outlined,
                              activeIcon: Icons.auto_awesome,
                              label: 'Ask AI',
                              selected: _index == 2,
                              onTap: () => setState(() => _index = 2)),
                          _NavItem(
                              icon: Icons.person_outline,
                              activeIcon: Icons.person,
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
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? activeIcon : icon, color: color, size: 24),
            const SizedBox(height: 2),
            Text(label,
                style: TextStyle(
                    fontSize: 11,
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

// ======================================================================= Home tab

class _HomeTab extends StatelessWidget {
  final AppUser user;
  final Tenant? tenant;
  final List<Bill> bills;
  final VoidCallback onSeeHistory;
  const _HomeTab({
    required this.user,
    required this.tenant,
    required this.bills,
    required this.onSeeHistory,
  });

  void _push(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final open = openBill(bills);
    final shown = open ?? (bills.isNotEmpty ? bills.last : null);
    final canUpload = open != null && !open.hasProof;
    final recent = bills.reversed.take(3).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.apartment, color: kMaroon),
            SizedBox(width: 8),
            Text('DormEase', style: TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          Builder(builder: (context) {
            final n = buildBillNotices(bills).length;
            return IconButton(
              onPressed: () => _push(context, NotificationsScreen(user: user)),
              icon: Badge(
                isLabelVisible: n > 0,
                label: Text('$n'),
                child: const Icon(Icons.notifications_none),
              ),
            );
          }),
        ],
      ),
      body: ListView(
        // extra space at the bottom so the QR button never covers the last item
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
                    style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF6482)),
            onPressed: tenant?.roomId == null
                ? null
                : () => _push(context, ReportIssueScreen(tenant: tenant!)),
            icon: const Icon(Icons.build_outlined, size: 18),
            label: const Text('Report an Issue'),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Your Room',
                          style:
                              TextStyle(fontSize: 11, color: Colors.black54)),
                      const SizedBox(height: 8),
                      Text(
                        roomLabel(tenant?.roomNumber),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tenant?.bedNumber == null
                            ? 'per bed space'
                            : 'Bed ${tenant!.bedNumber}',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black45),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: _RentCard(bill: shown)),
            ],
          ),
          if (open != null) ..._notices(open),
          if (canUpload) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _push(context, UploadProofScreen(bill: open)),
              icon: const Icon(Icons.upload_outlined, size: 18),
              label: const Text('Upload Proof'),
            ),
          ],
          const SizedBox(height: 12),
          AppCard(
            onTap: () => _push(context, const AnnouncementsScreen()),
            child: const Row(
              children: [
                Icon(Icons.campaign_outlined, color: kMaroon),
                SizedBox(width: 12),
                Expanded(
                    child: Text('Announcements',
                        style: TextStyle(fontWeight: FontWeight.w600))),
                Icon(Icons.chevron_right, color: Colors.black38),
              ],
            ),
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
    );
  }

  List<Widget> _notices(Bill open) {
    final list = <Widget>[];
    if (!open.hasProof &&
        open.rejectionReason != null &&
        open.rejectionReason!.isNotEmpty) {
      list.add(NoticeBox(
        icon: Icons.error_outline,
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
        body: open.reminderMessage!,
      ));
    }
    return list;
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Rent Status',
                  style: TextStyle(fontSize: 11, color: Colors.black54)),
              if (b != null) StatePill(b.state),
            ],
          ),
          const SizedBox(height: 8),
          if (b != null)
            Text(
              b.isSettled ? 'Payment received' : 'Outstanding balance',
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
                : (b.isSettled
                    ? 'Payment verified'
                    : 'Due ${fmtDate(b.dueDate)}'),
            style: const TextStyle(fontSize: 12, color: Colors.black45),
          ),
          if (b != null) ...[
            const SizedBox(height: 4),
            Text(
              b.lateFeeOutstanding > 0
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
