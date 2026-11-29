import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/services/auth_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'announcements_page.dart';
import 'dashboard_page.dart';
import 'guest_applications_page.dart';
import 'maintenance_page.dart';
import 'payments_page.dart';
import 'rooms_page.dart';
import 'settings_page.dart';
import 'staff_page.dart';
import 'tenants_page.dart';

class _NavItem {
  final String label;
  final IconData icon;
  final int index;
  const _NavItem(this.label, this.icon, this.index);
}

const _sections = <String, List<_NavItem>>{
  'OVERVIEW': [_NavItem('Dashboard', DormEaseIcons.dashboard, 0)],
  'DORM MANAGEMENT': [
    _NavItem('Rooms', DormEaseIcons.rooms, 1),
    _NavItem('Tenants', DormEaseIcons.tenants, 2),
    _NavItem('Guest Applications', Icons.assignment_ind_outlined, 8),
    _NavItem('Staff', DormEaseIcons.staff, 3),
  ],
  'OPERATIONS': [
    _NavItem('Payments', DormEaseIcons.payments, 4),
    _NavItem('Maintenance', DormEaseIcons.maintenance, 5),
    _NavItem('Announcements', DormEaseIcons.announcements, 6),
  ],
  'SYSTEM': [_NavItem('Settings', DormEaseIcons.settings, 7)],
};

const _titles = [
  'Dashboard',
  'Rooms',
  'Tenants',
  'Staff',
  'Payments',
  'Maintenance',
  'Announcements',
  'Settings',
  'Guest Applications',
];

/// Breadcrumb text. The Laravel dashboard says "Overview", every other page uses its own name.
String _crumb(int i) => i == 0 ? 'Overview' : _titles[i];

enum _NoticeType { payment, overdue, maintenance }

class _Notice {
  final String id, title, body;
  final _NoticeType type;
  final int page; // admin page to open
  final DateTime? time;
  const _Notice(
      this.id, this.type, this.title, this.body, this.page, this.time);
}

String _ago(DateTime? t) {
  if (t == null) return '';
  final s = DateTime.now().difference(t).inSeconds;
  if (s < 60) return 'Just now';
  if (s < 3600) return '${s ~/ 60}m ago';
  if (s < 86400) return '${s ~/ 3600}h ago';
  if (s < 86400 * 30) return '${s ~/ 86400}d ago';
  return DateFormat('MMM d').format(t);
}

class AdminShell extends StatefulWidget {
  final AppUser user;
  const AdminShell({super.key, required this.user});
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  List<Bill> _bills = [];
  List<Maintenance> _repairs = [];
  final Set<String> _read = {};
  final List<StreamSubscription<dynamic>> _subs = [];

  void _go(int i) => setState(() => _index = i);

  @override
  void initState() {
    super.initState();
    _subs.add(Db.allBills().listen((v) {
      if (mounted) setState(() => _bills = v);
    }, onError: (_) {}));
    _subs.add(Db.allMaintenance().listen((v) {
      if (mounted) setState(() => _repairs = v);
    }, onError: (_) {}));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  // ---------------------------------------------------------- notifications
  /// Built from live data (nothing is stored), same three kinds as the Laravel bell.
  List<_Notice> _notices() {
    final out = <_Notice>[];
    for (final b in _bills) {
      if (b.isSettled) continue;
      final room = b.roomNumber.isEmpty ? '—' : b.roomNumber;
      final name = b.tenantName.isEmpty ? 'a tenant' : b.tenantName;
      switch (b.state) {
        case BillState.cancelled:
          break;
        case BillState.needsReview:
          out.add(_Notice(
              'payment-review-${b.id}',
              _NoticeType.payment,
              'Bill needs review: $name',
              'The saved bill status is unsupported. Review the billing record before taking payment action. Room $room.',
              4,
              b.dueDate));
        case BillState.overdue:
        case BillState.overduePartiallyPaid:
          out.add(_Notice(
              'payment-overdue-${b.id}',
              _NoticeType.overdue,
              'Overdue rent: $name',
              '${money(b.outstandingBalance)} outstanding · Room $room · due ${DateFormat('MMM dd, yyyy').format(b.dueDate)}',
              4,
              b.dueDate));
        case BillState.awaiting:
        case BillState.upcoming:
        case BillState.due:
        case BillState.gracePeriod:
        case BillState.partiallyPaid:
          out.add(_Notice(
              'payment-pending-${b.id}',
              _NoticeType.payment,
              (b.state == BillState.awaiting
                      ? 'Payment proof from '
                      : 'Pending payment from ') +
                  name,
              '${money(b.outstandingBalance)} outstanding · Room $room · ${b.state.label}',
              4,
              b.proofSubmittedAt ?? b.dueDate));
        case BillState.paid:
          break;
      }
    }
    for (final m in _repairs) {
      if (m.status == 'in_progress' || m.status == 'resolved') continue;
      final text = m.description.isEmpty ? m.category : m.description;
      out.add(_Notice(
          'maintenance-${m.id}',
          _NoticeType.maintenance,
          'New maintenance request',
          text.length > 70 ? '${text.substring(0, 70)}…' : text,
          5,
          m.createdAt));
    }
    out.sort((a, b) =>
        (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
    return out.take(20).toList();
  }

  Widget _bell() {
    final items = _notices();
    final unread = items.where((n) => !_read.contains(n.id)).length;
    final menuWidth =
        (MediaQuery.sizeOf(context).width - 24).clamp(180.0, 380.0).toDouble();

    (IconData, Color, Color) style(_NoticeType t) => switch (t) {
          _NoticeType.payment => (
              DormEaseIcons.payments,
              const Color(0xFFD97706),
              const Color(0xFFFFFBEB)
            ),
          _NoticeType.overdue => (
              DormEaseIcons.warning,
              const Color(0xFFE11D48),
              const Color(0xFFFFF1F2)
            ),
          _NoticeType.maintenance => (
              DormEaseIcons.maintenance,
              const Color(0xFF0284C7),
              const Color(0xFFF0F9FF)
            ),
        };

    return PopupMenuButton<String>(
      tooltip: 'Notifications',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      padding: EdgeInsets.zero,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      constraints: BoxConstraints(minWidth: menuWidth, maxWidth: menuWidth),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFE5E5E5))),
      onSelected: (v) {
        if (v == '__all__') {
          setState(() => _read.addAll(items.map((n) => n.id)));
          return;
        }
        final n = items.where((x) => x.id == v).firstOrNull;
        if (n == null) return;
        setState(() => _read.add(n.id));
        _go(n.page);
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          padding: EdgeInsets.zero,
          height: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF1F1F1)))),
            child: Row(children: [
              Text('Notifications',
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87)),
              if (unread > 0) ...[
                const SizedBox(width: 8),
                Text('$unread new',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFF9CA3AF))),
              ],
              const Spacer(),
            ]),
          ),
        ),
        if (items.isNotEmpty && unread > 0)
          PopupMenuItem<String>(
            value: '__all__',
            height: 36,
            child: Row(children: const [
              Icon(Icons.done_all, size: 14, color: kMaroon),
              SizedBox(width: 6),
              Text('Mark all as read',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: kMaroon)),
            ]),
          ),
        if (items.isEmpty)
          PopupMenuItem<String>(
            enabled: false,
            height: 0,
            padding: EdgeInsets.zero,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: const Center(
                  child: Text('You are all caught up.',
                      style:
                          TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)))),
            ),
          ),
        for (final n in items)
          PopupMenuItem<String>(
            value: n.id,
            padding: EdgeInsets.zero,
            height: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: _read.contains(n.id) ? null : const Color(0x66FFF1F2),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                      color: style(n.type).$3,
                      borderRadius: BorderRadius.circular(8)),
                  child:
                      Icon(style(n.type).$1, size: 16, color: style(n.type).$2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: _read.contains(n.id)
                                    ? FontWeight.w400
                                    : FontWeight.w600,
                                color: _read.contains(n.id)
                                    ? Colors.black54
                                    : Colors.black87)),
                        Text(n.body,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54)),
                        const SizedBox(height: 2),
                        Text(_ago(n.time),
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF9CA3AF))),
                      ]),
                ),
                if (!_read.contains(n.id))
                  Container(
                    margin: const EdgeInsets.only(top: 8, left: 8),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                        color: kMaroon, shape: BoxShape.circle),
                  ),
              ]),
            ),
          ),
      ],
      child: SizedBox(
        width: 36,
        height: 36,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            const Icon(DormEaseIcons.notifications,
                size: 20, color: Color(0xFF737373)),
            if (unread > 0)
              Positioned(
                top: -2,
                right: -2,
                child: Container(
                  constraints:
                      const BoxConstraints(minWidth: 18, minHeight: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: const Color(0xFFE11D48),
                      borderRadius: BorderRadius.circular(9)),
                  child: Text(unread > 9 ? '9+' : '$unread',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ avatar menu
  Widget _avatar() {
    final name = widget.user.fullName.trim();
    final initial = name.isEmpty ? 'A' : name[0].toUpperCase();
    return PopupMenuButton<String>(
      tooltip: 'Account menu',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      padding: EdgeInsets.zero,
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 240),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFFE5E5E5))),
      onSelected: (v) {
        if (v == 'settings') _go(7);
        if (v == 'signout') _signOut();
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          padding: EdgeInsets.zero,
          height: 0,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF1F1F1)))),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name.isEmpty ? 'Admin' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.black87)),
              Text(
                  widget.user.role.isEmpty
                      ? 'Admin'
                      : '${widget.user.role[0].toUpperCase()}${widget.user.role.substring(1)}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF))),
            ]),
          ),
        ),
        const PopupMenuItem<String>(
          value: 'settings',
          height: 42,
          child: Row(children: [
            Icon(DormEaseIcons.profile, size: 16, color: Color(0xFF9CA3AF)),
            SizedBox(width: 10),
            Text('Profile & settings', style: TextStyle(fontSize: 14))
          ]),
        ),
        const PopupMenuItem<String>(
          value: 'settings',
          height: 42,
          child: Row(children: [
            Icon(Icons.key_outlined, size: 16, color: Color(0xFF9CA3AF)),
            SizedBox(width: 10),
            Text('Change password', style: TextStyle(fontSize: 14))
          ]),
        ),
        const PopupMenuDivider(height: 1),
        const PopupMenuItem<String>(
          value: 'signout',
          height: 42,
          child: Row(children: [
            Icon(Icons.logout, size: 16, color: Color(0xFFE11D48)),
            SizedBox(width: 10),
            Text('Sign out',
                style: TextStyle(fontSize: 14, color: Color(0xFFE11D48)))
          ]),
        ),
      ],
      child: CircleAvatar(
        radius: 16,
        backgroundColor: kMaroon,
        child: Text(initial,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w500)),
      ),
    );
  }

  Widget _page() => switch (_index) {
        0 => DashboardPage(onNavigate: _go),
        1 => const RoomsPage(),
        2 => const TenantsPage(),
        3 => const StaffPage(),
        4 => PaymentsPage(admin: widget.user),
        5 => MaintenancePage(admin: widget.user),
        6 => const AnnouncementsPage(),
        7 => SettingsPage(user: widget.user),
        _ => const GuestApplicationsPage(),
      };

  Future<void> _signOut() async {
    final ok = await confirmDialog(context,
        title: 'Sign out?',
        message: 'You will need to sign in again.',
        yes: 'Sign out');
    if (ok) AuthService.signOut();
  }

  // ---------------------------------------------------------------- sidebar
  Widget _sidebar({required bool inDrawer}) {
    final name = widget.user.fullName.trim();
    return Container(
      width: 256,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [kMaroonDark, kMaroon],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                        color: const Color(0x26FFFFFF),
                        borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: const DormEaseMark(color: Colors.white, size: 21),
                  ),
                  const SizedBox(width: 8),
                  const Text('DormEase',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 4),
              const Text('ADMINISTRATION',
                  style: TextStyle(
                      color: Color(0x99FFFFFF),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.1)),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: const Color(0x1AFFFFFF),
                    borderRadius: BorderRadius.circular(DmRadius.card),
                    border: Border.all(color: const Color(0x24FFFFFF))),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                          color: Color(0x33FFFFFF), shape: BoxShape.circle),
                      child: Text(name.isEmpty ? 'A' : name[0],
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w500)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name.isEmpty ? 'Admin' : name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500)),
                          Text(
                              (widget.user.role.isEmpty
                                      ? 'admin'
                                      : widget.user.role)
                                  .toUpperCase(),
                              style: const TextStyle(
                                  color: Color(0x80FFFFFF),
                                  fontSize: 11,
                                  letterSpacing: 0.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (final entry in _sections.entries) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                        child: Text(entry.key,
                            style: const TextStyle(
                                color: Color(0x66FFFFFF),
                                fontSize: 11,
                                letterSpacing: 0.6)),
                      ),
                      for (final item in entry.value)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Material(
                            color: _index == item.index
                                ? kBrandTint
                                : Colors.transparent,
                            borderRadius:
                                BorderRadius.circular(DmRadius.control),
                            child: InkWell(
                              borderRadius:
                                  BorderRadius.circular(DmRadius.control),
                              hoverColor: const Color(0x14FFFFFF),
                              onTap: () {
                                _go(item.index);
                                if (inDrawer) Navigator.pop(context);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 11),
                                child: Row(
                                  children: [
                                    Icon(item.icon,
                                        size: 18,
                                        color: _index == item.index
                                            ? kMaroonDark
                                            : const Color(0xCCFFFFFF)),
                                    const SizedBox(width: 10),
                                    Text(item.label,
                                        style: TextStyle(
                                          color: _index == item.index
                                              ? kMaroonDark
                                              : const Color(0xCCFFFFFF),
                                          fontSize: 14,
                                          fontWeight: _index == item.index
                                              ? FontWeight.w600
                                              : FontWeight.w400,
                                        )),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                    ],
                  ],
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                hoverColor: const Color(0x1AFFFFFF),
                onTap: _signOut,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.logout, size: 16, color: Color(0xB3FFFFFF)),
                      SizedBox(width: 10),
                      Text('Sign Out',
                          style: TextStyle(
                              color: Color(0xB3FFFFFF), fontSize: 14)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = _page();
    const pageBg = Color(0xFFFAFAFA);
    return LayoutBuilder(
      builder: (context, cons) {
        final wide = cons.maxWidth >= 1000;
        if (!wide) {
          return Scaffold(
            backgroundColor: pageBg,
            appBar: AppBar(
              title: Text(_titles[_index],
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              actions: [
                _bell(),
                const SizedBox(width: 8),
                _avatar(),
                const SizedBox(width: 16)
              ],
            ),
            drawer: Drawer(width: 256, child: _sidebar(inDrawer: true)),
            body: content,
          );
        }
        return Scaffold(
          backgroundColor: pageBg,
          body: Row(
            children: [
              _sidebar(inDrawer: false),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 64,
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                              bottom: BorderSide(color: Color(0xFFE5E5E5)))),
                      child: Row(
                        children: [
                          const Text('Dormitory',
                              style: TextStyle(
                                  color: Color(0xFF737373), fontSize: 14)),
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4),
                            child: Text('/',
                                style: TextStyle(
                                    color: Color(0xFFD4D4D4), fontSize: 14)),
                          ),
                          Text(_crumb(_index),
                              style: const TextStyle(
                                  color: kMaroon,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500)),
                          const Spacer(),
                          Text(
                              DateFormat('EEEE, MMM d, yyyy')
                                  .format(DateTime.now()),
                              style: const TextStyle(
                                  color: Color(0xFF737373), fontSize: 14)),
                          const SizedBox(width: 12),
                          _bell(),
                          const SizedBox(width: 12),
                          _avatar(),
                        ],
                      ),
                    ),
                    Expanded(child: content),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
