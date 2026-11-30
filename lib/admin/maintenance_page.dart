import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/services/classifier.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_ui.dart';
import 'admin_widgets.dart';

// ----------------------------------------------------------------- helpers

class _CatStyle {
  final Color color;
  final IconData icon;
  const _CatStyle(this.color, this.icon);
}

_CatStyle _catStyle(String c) => switch (c) {
      'Plumbing' => const _CatStyle(Color(0xFFE11D48), Icons.plumbing),
      'Electrical' => const _CatStyle(Color(0xFFD97706), Icons.bolt),
      'Furniture' => const _CatStyle(Color(0xFFC026D3), Icons.chair_outlined),
      'Cleaning' =>
        const _CatStyle(Color(0xFF059669), Icons.cleaning_services_outlined),
      _ => const _CatStyle(Color(0xFF6B7280), Icons.build_outlined),
    };

/// "room 5" stays "room 5" (already has the word); "5" becomes "Room 5".
String _roomLabel(String n) {
  final t = n.trim();
  if (t.isEmpty) return '—';
  return t.toLowerCase().startsWith('room') ? t : 'Room $t';
}

const _kRose = Color(0xFFE11D48);
const _kAmber = Color(0xFFF59E0B);
const _kGreen = Color(0xFF10B981);

class _CatChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
  final bool dense;
  const _CatChip(
      {required this.label,
      required this.icon,
      required this.color,
      this.selected = false,
      this.onTap,
      this.dense = false});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
            horizontal: dense ? 10 : 14, vertical: dense ? 4 : 7),
        decoration: BoxDecoration(
          color: color.withAlpha(selected ? 36 : 18),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? color : color.withAlpha(90),
              width: selected ? 1.6 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: dense ? 13 : 15, color: color),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: dense ? 11 : 12.5,
                  fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

// ================================================================== page

class MaintenancePage extends StatefulWidget {
  final AppUser admin;
  const MaintenancePage({super.key, required this.admin});

  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends State<MaintenancePage> {
  final _search = TextEditingController();
  String? _category; // null = all
  bool _showAllResolved = false;
  String? _flash;
  Timer? _flashTimer;

  @override
  void dispose() {
    _flashTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _showFlash(String m) {
    _flashTimer?.cancel();
    setState(() => _flash = m);
    _flashTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _flash = null);
    });
  }

  Future<void> _logWorkOrder() async {
    final rooms = await Db.rooms().first;
    final tenants = await Db.tenants().first;
    final staff = (await Db.staff().first)
        .where((s) =>
            s.status == 'active' && s.authUid != null && !s.deletionPending)
        .toList();
    if (!mounted) return;
    if (rooms.isEmpty) {
      toast(context, 'Add a room first (Rooms page).');
      return;
    }
    final ticket = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WorkOrderDialog(
          rooms: rooms, tenants: tenants, staff: staff, admin: widget.admin),
    );
    if (ticket != null && mounted) _showFlash('Work order $ticket logged.');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Maintenance>>(
      stream: Db.allMaintenance(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: _maintenanceState(
                icon: Icons.error_outline,
                title: 'Maintenance requests unavailable',
                message:
                    'We could not load requests right now. Try again shortly.',
                color: kError,
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          );
        }

        final q = _search.text.trim().toLowerCase();
        final visible = snap.data!.where((m) {
          if (_category != null && m.category != _category) return false;
          if (q.isEmpty) return true;
          return m.roomNumber.toLowerCase().contains(q) ||
              m.tenantName.toLowerCase().contains(q) ||
              m.description.toLowerCase().contains(q) ||
              m.category.toLowerCase().contains(q) ||
              m.ticket.toLowerCase().contains(q);
        }).toList()
          ..sort((a, b) {
            final r = (a.priority == 'urgent' ? 0 : 1) -
                (b.priority == 'urgent' ? 0 : 1);
            if (r != 0) return r;
            return (b.createdAt ?? DateTime(2000))
                .compareTo(a.createdAt ?? DateTime(2000));
          });

        final fresh = visible
            .where((m) => m.status != 'in_progress' && m.status != 'resolved')
            .toList();
        final working =
            visible.where((m) => m.status == 'in_progress').toList();
        final resolvedAll =
            visible.where((m) => m.status == 'resolved').toList();
        final cutoff = DateTime.now().subtract(const Duration(hours: 48));
        final resolvedRecent = resolvedAll
            .where((m) =>
                (m.resolvedAt ?? m.createdAt ?? DateTime.now()).isAfter(cutoff))
            .toList();
        final resolved = _showAllResolved ? resolvedAll : resolvedRecent;
        final olderCount = resolvedAll.length - resolvedRecent.length;

        return ListView(
          padding: EdgeInsets.all(
            MediaQuery.sizeOf(context).width < 700 ? 16 : 24,
          ),
          children: [
            if (_flash != null)
              FlashBanner(_flash!,
                  onClose: () => setState(() => _flash = null)),
            PageHero(
              eyebrow: 'Facilities Operations',
              eyebrowIcon: Icons.apartment_outlined,
              title: 'Maintenance Requests',
              subtitle: 'Resolve room issues and repairs submitted by tenants.',
              action: HeroButton(
                label: 'Log Work Order',
                icon: Icons.add,
                onPressed: _logWorkOrder,
              ),
            ),
            _filterBar(fresh.length, working.length, resolved.length),
            const SizedBox(height: 16),
            if (snap.data!.isEmpty)
              _maintenanceState(
                icon: Icons.handyman_outlined,
                title: 'No maintenance requests yet',
                message: 'New tenant and staff requests will appear here.',
                color: kTextSecondary,
              )
            else if (visible.isEmpty)
              _maintenanceState(
                icon: Icons.search_off_outlined,
                title: 'No matching requests',
                message:
                    'Try another search term or clear the category filter.',
                color: kTextSecondary,
                action: TextButton.icon(
                  onPressed: _clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Clear filters'),
                ),
              )
            else
              _board(fresh, working, resolved, olderCount),
          ],
        );
      },
    );
  }

  Widget _maintenanceState({
    required IconData icon,
    required String title,
    required String message,
    required Color color,
    Widget? action,
  }) =>
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
        child: Column(
          children: [
            Icon(icon, size: 30, color: color),
            const SizedBox(height: 10),
            Text(title,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 5),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: kTextSecondary, height: 1.4)),
            if (action != null) ...[const SizedBox(height: 10), action],
          ],
        ),
      );

  void _clearFilters() {
    _search.clear();
    setState(() => _category = null);
  }

  // ------------------------------------------------------------ filter bar
  Widget _filterBar(int nNew, int nWorking, int nResolved) {
    Widget count(String text, Color c) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
              color: c.withAlpha(22),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.withAlpha(80))),
          child: Text('● $text',
              style: TextStyle(
                  fontSize: 11, color: c, fontWeight: FontWeight.w600)),
        );

    final left = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 260,
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search room, tenant, or item...',
              hintStyle: kHintStyle.copyWith(fontSize: 13),
              prefixIcon: const Icon(Icons.search, size: 18),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF7F7F7),
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none),
            ),
          ),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => setState(() => _category = null),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: _category == null ? kMaroon : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: _category == null ? kMaroon : const Color(0xFFD4D4D4)),
            ),
            child: Text('All Requests',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _category == null ? Colors.white : Colors.black87)),
          ),
        ),
        for (final c in maintenanceCategories)
          _CatChip(
            label: c,
            icon: _catStyle(c).icon,
            color: _catStyle(c).color,
            selected: _category == c,
            onTap: () => setState(() => _category = _category == c ? null : c),
          ),
        if (_category != null || _search.text.isNotEmpty)
          TextButton.icon(
            onPressed: _clearFilters,
            icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
            label: const Text('Clear'),
          ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kLineColor)),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 10,
        spacing: 12,
        children: [
          left,
          Wrap(spacing: 6, runSpacing: 6, children: [
            count('$nNew New', _kRose),
            count('$nWorking In Progress', _kAmber),
            count('$nResolved Resolved', _kGreen),
          ]),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ board
  Widget _board(List<Maintenance> fresh, List<Maintenance> working,
      List<Maintenance> resolved, int olderCount) {
    final cols = [
      _column('New', _kRose, 'TRIAGE', fresh),
      _column('In Progress', _kAmber, 'ACTIVE CREWS', working),
      _column(
        'Resolved',
        _kGreen,
        _showAllResolved ? 'ALL' : 'PAST 48H',
        resolved,
        footer: (olderCount > 0 || _showAllResolved)
            ? TextButton(
                onPressed: () =>
                    setState(() => _showAllResolved = !_showAllResolved),
                child: Text(
                    _showAllResolved
                        ? 'Show last 48h only'
                        : '$olderCount older · Show all',
                    style: const TextStyle(fontSize: 12)),
              )
            : null,
      ),
    ];
    return LayoutBuilder(
      builder: (context, cons) {
        if (cons.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < cols.length; i++) ...[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: cols[i]),
              ],
            ],
          );
        }
        return Column(children: [
          for (final c in cols)
            Padding(padding: const EdgeInsets.only(bottom: 16), child: c)
        ]);
      },
    );
  }

  Widget _column(
      String title, Color dot, String caption, List<Maintenance> items,
      {Widget? footer}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kBorder)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kBorder),
            ),
            child: Row(children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: kTextPrimary)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                    color: dot.withAlpha(24),
                    borderRadius: BorderRadius.circular(10)),
                child: Text('${items.length}',
                    style: TextStyle(
                        fontSize: 11, color: dot, fontWeight: FontWeight.w700)),
              ),
              const Spacer(),
              Text(caption,
                  style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: kTextSecondary,
                      letterSpacing: 0.6)),
            ]),
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                    child: Text('No requests here.',
                        style: TextStyle(fontSize: 12.5, color: kTextSecondary))))
          else
            for (final m in items)
              Padding(
                  padding: const EdgeInsets.only(bottom: 12), child: _card(m)),
          if (footer != null) footer,
        ],
      ),
    );
  }

  Widget _card(Maintenance m) {
    final cs = _catStyle(m.category);
    final urgent = m.priority == 'urgent';
    final reporter =
        m.internal ? 'Staff observation · ${m.tenantName}' : m.tenantName;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: urgent ? _kRose.withAlpha(115) : kBorder,
          width: urgent ? 1.2 : 1,
        ),
        boxShadow: const [
          BoxShadow(
              color: Color(0x08000000), blurRadius: 8, offset: Offset(0, 2))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text(m.ticket,
                style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: kTextSecondary,
                    letterSpacing: 0.5)),
            const SizedBox(width: 8),
            _statusPill(m),
            const Spacer(),
            Pill(
              m.priority.toUpperCase(),
              bg: urgent ? const Color(0xFFFFE4E6) : const Color(0xFFF1F5F9),
              fg: urgent ? _kRose : const Color(0xFF475569),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _CatChip(
                  label: m.category,
                  icon: cs.icon,
                  color: cs.color,
                  dense: true),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: kBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.meeting_room_outlined,
                        size: 13, color: kTextSecondary),
                    const SizedBox(width: 4),
                    Text(
                      _roomLabel(m.roomNumber),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: kTextPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(m.description.isEmpty ? '—' : m.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13.5, height: 1.4, color: kTextPrimary)),
          if (m.photoUrl != null) ...[
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => showImageDialog(
                  context, '${m.ticket} · ${m.category}', m.photoUrl),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 128,
                      child: Image.network(
                        m.photoUrl!,
                        fit: BoxFit.cover,
                        loadingBuilder: (_, child, progress) => progress == null
                            ? child
                            : const ColoredBox(
                                color: kBrandTint,
                                child: Center(
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  ),
                                ),
                              ),
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: kBrandTint,
                          child: Center(
                            child: Icon(Icons.broken_image_outlined,
                                color: kTextSecondary),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xAA000000),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.zoom_in, size: 13, color: Colors.white),
                            SizedBox(width: 4),
                            Text(
                              'View photo',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.person_outline, size: 14, color: kTextSecondary),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                m.createdAt == null
                    ? reporter
                    : '$reporter · ${fmtDate(m.createdAt!)}',
                style: const TextStyle(fontSize: 11.5, color: kTextSecondary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
          if (m.assignedName != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF8FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.engineering_outlined,
                    size: 13, color: Color(0xFF0369A1)),
                const SizedBox(width: 5),
                Flexible(
                    child: Text('Assigned to ${m.assignedName}',
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0369A1)),
                        overflow: TextOverflow.ellipsis)),
              ]),
            ),
          ],
          const SizedBox(height: 10),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 4),
          Row(children: [
            if (m.photoUrl == null)
              const Text(
                'No photo attached',
                style: TextStyle(fontSize: 11, color: Colors.black38),
              ),
            const Spacer(),
            if (m.status == 'pending_admin_verification')
              ActionIcon(
                  icon: Icons.fact_check_outlined,
                  tooltip: 'Review Staff completion',
                  color: const Color(0xFF0284C7),
                  onPressed: () => _reviewCompletion(m)),
            if (const {
              'pending',
              'assigned',
              'in_progress',
              'correction_requested',
            }.contains(m.status))
              ActionIcon(
                  icon: Icons.person_add_alt_1_outlined,
                  tooltip: m.assignedName == null
                      ? 'Assign staff'
                      : 'Reassign staff',
                  onPressed: () => _assign(m)),
            if (m.assignedTo == null && m.status == 'pending')
              ActionIcon(
                  icon: Icons.check_circle_outline,
                  tooltip: 'Mark resolved',
                  color: const Color(0xFF059669),
                  onPressed: () => _resolve(m)),
            ActionIcon(
                icon: Icons.delete_outline,
                tooltip: 'Delete',
                color: _kRose,
                onPressed: () => _delete(m)),
          ]),
        ],
      ),
    );
  }

  Widget _statusPill(Maintenance maintenance) {
    final color = switch (maintenance.status) {
      'assigned' => const Color(0xFF2563EB),
      'in_progress' => _kAmber,
      'pending_admin_verification' => const Color(0xFF0284C7),
      'correction_requested' => _kRose,
      'resolved' => _kGreen,
      'pending' => _kRose,
      _ => Colors.black54,
    };
    return Pill(maintenance.statusLabel, bg: color.withAlpha(24), fg: color);
  }

  Future<void> _reviewCompletion(Maintenance m) async {
    final decision = await showDialog<String>(
      context: context,
      builder: (_) => _MaintenanceReviewDialog(maintenance: m),
    );
    if (decision == null || !mounted) return;
    var feedback = '';
    if (decision == 'request_correction') {
      final controller = TextEditingController();
      feedback = await showDialog<String>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('Request correction'),
              content: TextField(
                controller: controller,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'What should Staff correct?',
                  border: OutlineInputBorder(),
                ),
              ),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Cancel')),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, controller.text.trim()),
                  child: const Text('Send feedback'),
                ),
              ],
            ),
          ) ??
          '';
      controller.dispose();
      if (feedback.trim().isEmpty) {
        if (mounted) {
          toast(context, 'Add feedback before requesting a correction.');
        }
        return;
      }
    }
    try {
      await Db.reviewMaintenanceCompletion(
        jobId: m.id,
        decision: decision,
        feedback: feedback,
      );
      if (mounted) {
        _showFlash(decision == 'approve'
            ? '${m.ticket} verified and resolved.'
            : 'Correction requested for ${m.ticket}.');
      }
    } catch (_) {
      if (mounted) {
        toast(context,
            'Could not review this work. Refresh the request and try again.');
      }
    }
  }

  // ------------------------------------------------------------ actions
  Future<void> _resolve(Maintenance m) async {
    final ok = await confirmDialog(context,
        title: 'Mark as resolved?',
        message: '${m.ticket} · ${m.category} · ${_roomLabel(m.roomNumber)}',
        yes: 'Resolve');
    if (!ok) return;
    try {
      await Db.resolveMaintenance(m.id);
      if (mounted) _showFlash('${m.ticket} marked as resolved.');
    } catch (_) {
      if (mounted) toast(context, 'Could not resolve this request. Try again.');
    }
  }

  Future<void> _delete(Maintenance m) async {
    final ok = await confirmDialog(context,
        title: 'Delete request?',
        message: '${m.ticket} will be removed.',
        yes: 'Delete',
        danger: true);
    if (!ok) return;
    try {
      await Db.deleteMaintenance(m.id);
      if (mounted) _showFlash('Request deleted.');
    } catch (_) {
      if (mounted) toast(context, 'Could not delete this request. Try again.');
    }
  }

  Future<void> _assign(Maintenance m) async {
    final staff = (await Db.staff().first)
        .where((s) =>
            s.status == 'active' && s.authUid != null && !s.deletionPending)
        .toList();
    if (!mounted) return;
    if (staff.isEmpty) {
      toast(
          context, 'Link an active Staff sign-in account first (Staff page).');
      return;
    }
    final picked = await showDialog<StaffMember>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Assign ${m.ticket}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final s in staff)
                ListTile(
                  leading: InitialsAvatar(s.fullName),
                  title: Text(s.fullName),
                  subtitle: Text(s.position),
                  onTap: () => Navigator.pop(c, s),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Cancel'))
        ],
      ),
    );
    if (picked == null) return;
    try {
      await Db.assignMaintenance(m.id, picked);
      if (mounted) _showFlash('${m.ticket} assigned to ${picked.fullName}.');
    } catch (_) {
      if (mounted) {
        toast(context,
            'Could not assign this job. Verify the Staff account is active and linked, then retry.');
      }
    }
  }
}

// ================================================================== Log Work Order

class _MaintenanceReviewDialog extends StatelessWidget {
  final Maintenance maintenance;
  const _MaintenanceReviewDialog({required this.maintenance});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final priorityColor = maintenance.priority == 'urgent'
        ? const Color(0xFFB4233B)
        : const Color(0xFF52616B);
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: size.width < 600 ? 12 : 32,
        vertical: 16,
      ),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 1080,
          maxHeight: size.height * .92,
        ),
        child: SizedBox(
          width: size.width < 600 ? size.width - 40 : 1000,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 14, 14),
                child: Row(children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFFF4E8EC),
                    child: Icon(Icons.fact_check_outlined, color: kMaroon),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Review ${maintenance.ticket}',
                            style: const TextStyle(
                                fontSize: 19, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 3),
                        Text('Maintenance completion review',
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close review',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ]),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _ReviewTag(
                            icon: Icons.person_outline,
                            label: maintenance.tenantName),
                        _ReviewTag(
                            icon: Icons.meeting_room_outlined,
                            label: _roomLabel(maintenance.roomNumber)),
                        _ReviewTag(
                            icon: Icons.build_outlined,
                            label: maintenance.category),
                        _ReviewTag(
                            icon: Icons.flag_outlined,
                            label: maintenance.priority.toUpperCase(),
                            color: priorityColor),
                        _ReviewTag(
                            icon: Icons.sync_outlined,
                            label: maintenance.statusLabel),
                      ]),
                      const SizedBox(height: 18),
                      _ReviewSection(
                        title: 'Original request',
                        icon: Icons.description_outlined,
                        child: Text(maintenance.description,
                            style: const TextStyle(height: 1.45)),
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(builder: (context, constraints) {
                        final sideBySide = constraints.maxWidth >= 700;
                        final original = _ReviewEvidencePanel(
                          title: 'Original report photo',
                          subtitle: 'Submitted with the request',
                          url: maintenance.photoUrl,
                          emptyMessage: 'No original photo was attached.',
                        );
                        final completion = _ReviewEvidencePanel(
                          title: 'Staff completion proof',
                          subtitle: maintenance.assignedName == null
                              ? 'Staff submission'
                              : 'Submitted by ${maintenance.assignedName}',
                          url: maintenance.completionPhotoUrl,
                          emptyMessage: 'No completion photo is available.',
                        );
                        return sideBySide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: original),
                                  const SizedBox(width: 14),
                                  Expanded(child: completion),
                                ],
                              )
                            : Column(children: [original, completion]);
                      }),
                      const SizedBox(height: 14),
                      _ReviewSection(
                        title: 'Staff completion notes',
                        icon: Icons.notes_rounded,
                        trailing: maintenance.completionSubmittedAt == null
                            ? null
                            : Text(
                                DateFormat('MMM d, y · h:mm a')
                                    .format(maintenance.completionSubmittedAt!),
                                style: Theme.of(context).textTheme.bodySmall),
                        child: Text(
                          maintenance.completionNotes?.trim().isNotEmpty == true
                              ? maintenance.completionNotes!.trim()
                              : 'No completion notes were provided.',
                          style: const TextStyle(height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, 'request_correction'),
                      icon: const Icon(Icons.replay_outlined),
                      label: const Text('Request Correction'),
                    ),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context, 'approve'),
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Verify and Resolve'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewTag extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _ReviewTag({
    required this.icon,
    required this.label,
    this.color = kMaroonDark,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      );
}

class _ReviewSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;
  const _ReviewSection({
    required this.title,
    required this.icon,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: const Color(0xFFFCFAFB),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFECE6E8)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 18, color: kMaroon),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      color: kMaroonDark, fontWeight: FontWeight.w700)),
            ),
            if (trailing != null) trailing!,
          ]),
          const SizedBox(height: 10),
          child,
        ]),
      );
}

class _ReviewEvidencePanel extends StatelessWidget {
  final String title, subtitle, emptyMessage;
  final String? url;
  const _ReviewEvidencePanel({
    required this.title,
    required this.subtitle,
    required this.url,
    required this.emptyMessage,
  });

  @override
  Widget build(BuildContext context) => _ReviewSection(
        title: title,
        icon: Icons.image_outlined,
        trailing: null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.black54,
                  )),
          const SizedBox(height: 10),
          if (url == null || url!.isEmpty)
            Container(
              width: double.infinity,
              height: 176,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF4F1F2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.image_not_supported_outlined,
                    color: Colors.black38, size: 28),
                const SizedBox(height: 7),
                Text(emptyMessage,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54)),
              ]),
            )
          else
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => showImageDialog(context, title, url),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Image.network(
                    url!,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) =>
                        progress == null
                            ? child
                            : const Center(child: CircularProgressIndicator()),
                    errorBuilder: (_, __, ___) => Container(
                      color: const Color(0xFFF4F1F2),
                      alignment: Alignment.center,
                      child: const Text('Photo could not be loaded.'),
                    ),
                  ),
                ),
              ),
            ),
          if (url != null && url!.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Text('Select photo to enlarge',
                style: TextStyle(fontSize: 11, color: Colors.black54)),
          ],
        ]),
      );
}

class _WorkOrderDialog extends StatefulWidget {
  final List<Room> rooms;
  final List<Tenant> tenants;
  final List<StaffMember> staff;
  final AppUser admin;
  const _WorkOrderDialog(
      {required this.rooms,
      required this.tenants,
      required this.staff,
      required this.admin});

  @override
  State<_WorkOrderDialog> createState() => _WorkOrderDialogState();
}

class _WorkOrderDialogState extends State<_WorkOrderDialog> {
  final _desc = TextEditingController();
  String? _roomId;
  String _reportedBy = 'internal'; // 'internal' or a tenant id
  String _category = maintenanceCategories.first;
  String _priority = 'routine';
  String _staffId = '';
  Uint8List? _photo;
  String? _photoName;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Room? get _room {
    for (final r in widget.rooms) {
      if (r.id == _roomId) return r;
    }
    return null;
  }

  List<Tenant> get _reporters => widget.tenants
      .where((t) =>
          t.status != 'inactive' && (_roomId == null || t.roomId == _roomId))
      .toList();

  Future<void> _pickPhoto() async {
    try {
      final file = await ImagePicker().pickImage(
          source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
      if (file == null) return;
      final n = file.name.toLowerCase();
      if (!(n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.png'))) {
        setState(() => _error = 'The photo must be a JPG or PNG image.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) {
        setState(() => _error = 'The photo is larger than 5MB.');
        return;
      }
      setState(() {
        _photo = bytes;
        _photoName = file.name;
        _error = null;
      });
    } catch (_) {
      setState(() => _error = 'Could not open that image.');
    }
  }

  Future<void> _save() async {
    final room = _room;
    if (room == null) return setState(() => _error = 'Select a room.');
    if (_desc.text.trim().isEmpty) {
      return setState(() => _error = 'Describe the issue.');
    }

    Tenant? reporter;
    if (_reportedBy != 'internal') {
      for (final t in widget.tenants) {
        if (t.id == _reportedBy) reporter = t;
      }
    }
    StaffMember? assignee;
    for (final s in widget.staff) {
      if (s.id == _staffId) assignee = s;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      String? url;
      if (_photo != null) {
        url = await CloudinaryService.uploadImage(_photo!,
            folder: 'dormease/maintenance',
            filename: _photoName ?? 'photo.jpg');
      }
      final ticket = await Db.logWorkOrder(
        room: room,
        reporter: reporter,
        category: _category,
        priority: _priority,
        description: _desc.text,
        photoUrl: url,
        assignee: assignee,
      );
      if (mounted) Navigator.pop(context, ticket);
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'permission-denied'
            ? 'You are not allowed to create this work order.'
            : 'Could not save the work order (${e.code}).');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().contains('not configured')
            ? 'Cloudinary is not set up yet. Edit lib/core/config.dart, or log it without a photo.'
            : 'Could not save the work order. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------ UI
  Widget _dropdown(
      {required String? value,
      required String hint,
      required List<DropdownMenuItem<String>> items,
      required ValueChanged<String?> onChanged}) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: fieldDecoration(),
      hint: Text(hint, style: kHintStyle),
      style: const TextStyle(fontSize: 14, color: Colors.black87),
      items: items,
      onChanged: _busy ? null : onChanged,
    );
  }

  Widget _label(String text, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child:
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(text,
              style:
                  const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
          if (trailing != null) trailing,
        ]),
      );

  Widget _priorityCard({
    required String value,
    required String title,
    required Color titleColor,
    required String badge,
    required Color badgeColor,
    required String sub,
  }) {
    final on = _priority == value;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _busy ? null : () => setState(() => _priority = value),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFFFF5F7) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: on ? kMaroon : const Color(0xFFD4D4D4),
                width: on ? 1.6 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(
                    on
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                    color: on ? kMaroon : Colors.black38),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(title,
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: titleColor))),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                      color: badgeColor.withAlpha(28),
                      borderRadius: BorderRadius.circular(6)),
                  child: Text(badge,
                      style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                          letterSpacing: 0.4)),
                ),
              ]),
              const SizedBox(height: 6),
              Text(sub,
                  style:
                      const TextStyle(fontSize: 11.5, color: Colors.black54)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoBox() {
    return Container(
      decoration: BoxDecoration(
          color: const Color(0xFFF7F7F7),
          borderRadius: BorderRadius.circular(10)),
      child: DashedBox(
        onTap: _busy ? null : _pickPhoto,
        child: _photo == null
            ? Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                      color: kPinkBg, borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.photo_camera_outlined,
                      size: 18, color: _kRose),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Drop photo here or browse',
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        Text('Document condition before dispatch',
                            style: TextStyle(
                                fontSize: 11.5, color: Colors.black45)),
                      ]),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.black87,
                    side: const BorderSide(color: Color(0xFFD4D4D4)),
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  onPressed: _busy ? null : _pickPhoto,
                  icon: const Icon(Icons.attach_file, size: 15),
                  label: const Text('Upload', style: TextStyle(fontSize: 12.5)),
                ),
              ])
            : Row(children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(_photo!,
                        width: 44, height: 44, fit: BoxFit.cover)),
                const SizedBox(width: 12),
                Expanded(
                    child: Text(_photoName ?? 'photo',
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _photo = null;
                            _photoName = null;
                          }),
                ),
              ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reporters = _reporters;
    final reporterValue =
        _reportedBy == 'internal' || reporters.any((t) => t.id == _reportedBy)
            ? _reportedBy
            : 'internal';

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 560,
            maxHeight: MediaQuery.of(context).size.height * 0.94),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 6),
              child: Row(children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                      gradient: kButtonGradient,
                      borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.build_outlined,
                      color: Colors.white, size: 21),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Log Work Order',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                        SizedBox(height: 2),
                        Text('MAINTENANCE TICKETING',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: _kRose,
                                letterSpacing: 0.8)),
                      ]),
                ),
                IconButton(
                    icon: const Icon(Icons.close,
                        size: 20, color: Colors.black38),
                    onPressed: _busy ? null : () => Navigator.pop(context)),
              ]),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Use this to log an issue that wasn't reported through a tenant's app — staff observations, walk-in reports, or scheduled upkeep.",
                      style: TextStyle(
                          fontSize: 12.5, color: Colors.black54, height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    _label('Location / Unit *'),
                    _dropdown(
                      value: _roomId,
                      hint: 'Select room',
                      items: [
                        for (final r in widget.rooms)
                          DropdownMenuItem(
                              value: r.id,
                              child: Text(_roomLabel(r.roomNumber)))
                      ],
                      onChanged: (v) => setState(() => _roomId = v),
                    ),
                    const SizedBox(height: 16),
                    _label('Reported By *'),
                    _dropdown(
                      value: reporterValue,
                      hint: 'Select reporter',
                      items: [
                        DropdownMenuItem(
                            value: 'internal',
                            child: Text(
                                'Staff observation (Internal - ${widget.admin.fullName})',
                                overflow: TextOverflow.ellipsis)),
                        for (final t in reporters)
                          DropdownMenuItem(
                              value: t.id,
                              child: Text(
                                  '${t.fullName}${t.roomNumber == null ? '' : ' (${_roomLabel(t.roomNumber!)})'}',
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) =>
                          setState(() => _reportedBy = v ?? 'internal'),
                    ),
                    const SizedBox(height: 16),
                    _label('Category *'),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final c in maintenanceCategories)
                        _CatChip(
                          label: c,
                          icon: _catStyle(c).icon,
                          color: _catStyle(c).color,
                          selected: _category == c,
                          onTap: _busy
                              ? null
                              : () => setState(() => _category = c),
                        ),
                    ]),
                    const SizedBox(height: 16),
                    _label('Priority Level *'),
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _priorityCard(
                            value: 'urgent',
                            title: 'Urgent',
                            titleColor: _kRose,
                            badge: 'CRITICAL',
                            badgeColor: _kRose,
                            sub: 'Target resolution: <3 Hours',
                          ),
                          const SizedBox(width: 12),
                          _priorityCard(
                            value: 'routine',
                            title: 'Routine',
                            titleColor: Colors.black87,
                            badge: 'STANDARD',
                            badgeColor: Colors.black54,
                            sub: 'Scheduled during workday',
                          ),
                        ]),
                    const SizedBox(height: 16),
                    _label('Issue Details *',
                        trailing: const Text('Specifics help faster diagnosis',
                            style: TextStyle(fontSize: 11, color: _kRose))),
                    TextField(
                        controller: _desc,
                        minLines: 3,
                        maxLines: 5,
                        decoration:
                            fieldDecoration(hint: 'Describe the issue...')),
                    const SizedBox(height: 16),
                    _label(
                      'Attach Inspection Photo',
                      trailing: const Text('JPG, PNG max 5MB',
                          style: TextStyle(fontSize: 11, color: _kRose)),
                    ),
                    _photoBox(),
                    const SizedBox(height: 16),
                    _label('Assign Personnel'),
                    _dropdown(
                      value: widget.staff.any((s) => s.id == _staffId)
                          ? _staffId
                          : '',
                      hint: 'Unassigned',
                      items: [
                        const DropdownMenuItem(
                            value: '', child: Text('Unassigned')),
                        for (final s in widget.staff)
                          DropdownMenuItem(
                              value: s.id,
                              child: Text('${s.fullName} · ${s.position}',
                                  overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _staffId = v ?? ''),
                    ),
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
            const Divider(height: 1, color: kLineColor),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  style: TextButton.styleFrom(foregroundColor: Colors.black87),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 12),
                SizedBox(
                    width: 180,
                    child: GradientButton(
                        label: 'Log Work Order',
                        icon: Icons.build_outlined,
                        busy: _busy,
                        onPressed: _busy ? null : _save)),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
