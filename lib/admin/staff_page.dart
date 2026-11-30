import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/input_validation.dart';
import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_widgets.dart';
import 'account_email_errors.dart';

const _pageSize = 8;

// The only two positions the dorm uses.
const _positions = ['Maintenance Staff', 'Caretaker'];

/// Staff records (caretakers, cleaners ...). They can be assigned to maintenance reports.
class StaffPage extends StatefulWidget {
  const StaffPage({super.key});
  @override
  State<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends State<StaffPage> {
  String _search = '';
  final _searchController = TextEditingController();
  String _role = 'all';
  String _status = 'all'; // all | active | inactive
  int _page = 0;
  String? _flash;
  final Set<String> _busyStaffIds = {};
  final Set<String> _passwordEmailRetryStaffIds = {};
  final Set<String> _setupEmailRetryStaffIds = {};
  final Map<String, String> _passwordEmailRetryAddresses = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _search = '';
      _role = 'all';
      _status = 'all';
      _page = 0;
    });
  }

  /// Green message under the header ("Staff deleted.") that disappears by itself.
  void _showFlash(String msg) {
    setState(() => _flash = msg);
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (mounted && _flash == msg) setState(() => _flash = null);
    });
  }

  Future<void> _delete(BuildContext context, StaffMember s) async {
    if (_busyStaffIds.contains(s.id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RemoveStaffDialog(staff: s),
    );
    if (ok != true) return;
    if (!mounted) return;
    setState(() => _busyStaffIds.add(s.id));
    try {
      await Db.deleteStaff(s.id);
      if (mounted) _showFlash('Staff deleted.');
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        toast(
          context,
          error.message ??
              'Could not delete the Staff account. Retry Delete to continue cleanup.',
        );
      }
    } catch (_) {
      if (context.mounted) {
        toast(context,
            'Could not delete the Staff account. Retry Delete to continue cleanup.');
      }
    } finally {
      if (mounted) setState(() => _busyStaffIds.remove(s.id));
    }
  }

  Widget _staffActions(
          BuildContext context, StaffMember s, List<StaffMember> all) {
    final busy = _busyStaffIds.contains(s.id);
    final accountLabel = _passwordEmailRetryStaffIds.contains(s.id)
        ? (_setupEmailRetryStaffIds.contains(s.id)
            ? 'Retry Setup'
            : 'Reset Password')
        : s.authUid == null
            ? 'Set Up'
            : 'Reset Password';
    final accountTooltip = _passwordEmailRetryStaffIds.contains(s.id)
        ? (_setupEmailRetryStaffIds.contains(s.id)
            ? 'Retry Setup Email'
            : 'Retry Password Reset Email')
        : s.authUid == null
            ? 'Set Up Staff Account'
            : 'Send Password Reset Email';

    return Wrap(
      spacing: 4,
      runSpacing: 4,
      alignment: WrapAlignment.end,
      children: [
        Tooltip(
          message: accountTooltip,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              side: const BorderSide(color: Color(0xFFD4D4D4)),
              foregroundColor: const Color(0xFF404040),
            ),
            icon: Icon(
              s.authUid == null ? Icons.link : Icons.lock_reset_outlined,
              size: 14,
            ),
            label: Text(accountLabel),
            onPressed: !s.deletionPending && s.status == 'active' && !busy
                ? () => _manageAccount(context, s)
                : null,
          ),
        ),
        Tooltip(
          message: s.deletionPending
              ? 'Deletion pending; retry Delete to continue'
              : 'Edit staff member',
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              side: const BorderSide(color: Color(0xFFD4D4D4)),
              foregroundColor: const Color(0xFF404040),
            ),
            icon: const Icon(Icons.edit_outlined, size: 14),
            label: const Text('Edit'),
            onPressed: !s.deletionPending && !busy
                ? () => _openForm(context, all, existing: s)
                : null,
          ),
        ),
        Tooltip(
          message: s.deletionPending ? 'Retry deletion' : 'Remove staff',
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              side: const BorderSide(color: Color(0xFFFFCDD2)),
              foregroundColor: const Color(0xFFE11D48),
            ),
            icon: const Icon(Icons.delete_outline, size: 14),
            label: const Text('Remove'),
            onPressed: busy ? null : () => _delete(context, s),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StaffMember>>(
      stream: Db.staff(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: AppCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off_outlined, color: kError, size: 28),
                  const SizedBox(height: 10),
                  Text('Staff directory unavailable',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  const Text('Staff records could not be loaded right now.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: kTextSecondary)),
                ],
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Loading staff directory',
                    style: TextStyle(color: kTextSecondary)),
              ],
            ),
          );
        }
        final all = snap.data!;

        final total = all.length;
        final active = all.where((s) => s.status == 'active').length;
        final inactive = total - active;
        final coverage = total == 0 ? 0 : (active / total * 100).round();
        final maintenance =
            all.where((s) => s.position == 'Maintenance Staff').length;
        final desk = all.where((s) => s.position == 'Caretaker').length;

        // #STF-001, #STF-002 ... in the order they were hired.
        final byHire = [...all]..sort((a, b) {
            final c = (a.hiredDate ?? DateTime(2000))
                .compareTo(b.hiredDate ?? DateTime(2000));
            return c != 0 ? c : a.fullName.compareTo(b.fullName);
          });
        String code(StaffMember s) =>
            '#STF-${(byHire.indexWhere((x) => x.id == s.id) + 1).toString().padLeft(3, '0')}';

        final q = _search.trim().toLowerCase();
        final list = all.where((s) {
          final okSearch = q.isEmpty ||
              s.fullName.toLowerCase().contains(q) ||
              s.position.toLowerCase().contains(q) ||
              (s.phone ?? '').toLowerCase().contains(q);
          final okRole = _role == 'all' || s.position == _role;
          final okStatus = _status == 'all' ||
              (_status == 'active'
                  ? s.status == 'active'
                  : s.status != 'active');
          return okSearch && okRole && okStatus;
        }).toList();

        final pages = (list.length / _pageSize).ceil();
        final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
        final visible = list.skip(page * _pageSize).take(_pageSize).toList();

        Widget tab(String key, String label) {
          final on = _status == key;
          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => setState(() {
              _status = key;
              _page = 0;
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: on ? kMaroon : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border:
                    Border.all(color: on ? kMaroon : const Color(0xFFD4D4D4)),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      color: on ? Colors.white : const Color(0xFF525252))),
            ),
          );
        }

        return ListView(
          padding:
              EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 16 : 32),
          children: [
            PageHero(
              eyebrow: 'Dorm Operations',
              title: 'Staff',
              subtitle:
                  'Manage staff accounts who help run day-to-day dorm operations.',
              action: HeroButton(
                  label: 'Add Staff',
                  icon: Icons.add,
                  onPressed: () => _openForm(context, all)),
            ),
            if (_flash != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 16),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(_flash!,
                    style: const TextStyle(
                        color: Color(0xFF047857), fontSize: 13)),
              ),
            LayoutBuilder(builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1050
                  ? 4
                  : constraints.maxWidth >= 320
                      ? 2
                      : 1;
              const gap = 16.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final card in [
                    SummaryCard(
                        icon: Icons.groups_outlined,
                        label: 'Total Staff',
                        value: '$total',
                        note: 'Dorm residence team',
                        iconColor: const Color(0xFF2563EB),
                        iconBackgroundColor: const Color(0xFFEFF6FF)),
                    SummaryCard(
                        icon: Icons.verified_user_outlined,
                        label: 'Active on Duty',
                        value: '$active',
                        note: '$coverage% operational coverage',
                        iconColor: const Color(0xFF059669),
                        iconBackgroundColor: const Color(0xFFECFDF5)),
                    SummaryCard(
                        icon: Icons.build_outlined,
                        label: 'Maintenance',
                        value: '$maintenance',
                        note: 'Repairs & facilities',
                        iconColor: const Color(0xFFD97706),
                        iconBackgroundColor: const Color(0xFFFFFBEB)),
                    SummaryCard(
                        icon: Icons.headset_mic_outlined,
                        label: 'Caretakers',
                        value: '$desk',
                        note: 'Dorm caretaking',
                        iconColor: const Color(0xFF7C3AED),
                        iconBackgroundColor: const Color(0xFFF5F3FF)),
                  ])
                    SizedBox(width: width, child: card),
                ],
              );
            }),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SearchBox(
                      hint: 'Search staff by name, position, or phone...',
                      maxWidth: 448,
                      controller: _searchController,
                      onChanged: (v) => setState(() {
                            _search = v;
                            _page = 0;
                          })),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    tab('all', 'All ($total)'),
                    const SizedBox(width: 6),
                    tab('active', 'Active ($active)'),
                    const SizedBox(width: 6),
                    tab('inactive', 'Inactive / Review ($inactive)'),
                  ]),
                  SelectBox(
                    value: _role,
                    onChanged: (v) => setState(() {
                      _role = v ?? 'all';
                      _page = 0;
                    }),
                    items: [
                      const DropdownMenuItem(
                          value: 'all', child: Text('Filter Roles')),
                      for (final r in _positions)
                        DropdownMenuItem(value: r, child: Text(r)),
                    ],
                  ),
                  if (_search.isNotEmpty || _role != 'all' || _status != 'all')
                    TextButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                      label: const Text('Clear filters'),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Staff directory',
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w700)),
                        SizedBox(height: 3),
                        Text('Roles, availability, and account actions',
                            style: TextStyle(
                                fontSize: 12.5, color: kTextSecondary)),
                      ],
                    ),
                  ),
                  Text(
                      '${list.length} ${list.length == 1 ? 'match' : 'matches'}',
                      style: const TextStyle(
                          color: kTextSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth < 900
                  ? _compactDirectory(context, visible, all, code, list.length)
                  : DataCard(
                      alignLastColumnRight: true,
                      empty: all.isEmpty
                          ? 'No staff records yet. Use Add Staff to create the first account.'
                          : 'No staff match this search or filter. Adjust your criteria to see more records.',
                      columns: const [
                        'Full Name',
                        'Position',
                        'Contact Number',
                        'Status',
                        'Actions'
                      ],
                      footer:
                          'Showing ${visible.length} of ${list.length} matching staff',
                      rows: [
                        for (final s in visible)
                          DataRow(cells: [
                            DataCell(
                                Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                    color: Color(0xFFFFE4E6),
                                    shape: BoxShape.circle),
                                child: Text(initials(s.fullName),
                                    style: const TextStyle(
                                        color: kMaroon,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.fullName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w500,
                                            color: Color(0xFF171717))),
                                    Text(code(s),
                                        style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF9CA3AF))),
                                    if (s.accountEmail != null)
                                      Text(s.accountEmail!,
                                          style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF737373))),
                                  ]),
                            ])),
                            DataCell(Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                  color: const Color(0xFFF5F5F5),
                                  borderRadius: BorderRadius.circular(6)),
                              child: Text(s.position,
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF404040))),
                            )),
                            DataCell(Text(
                                s.phone == null || s.phone!.isEmpty
                                    ? '—'
                                    : s.phone!,
                                style:
                                    const TextStyle(color: Color(0xFF525252)))),
                            DataCell(Pill(
                              s.deletionPending
                                  ? 'Deletion Pending'
                                  : s.status == 'unknown'
                                      ? 'Needs review'
                                      : '${s.status[0].toUpperCase()}${s.status.substring(1)}',
                              bg: s.deletionPending
                                  ? const Color(0xFFFFF7ED)
                                  : s.status == 'active'
                                      ? const Color(0xFFECFDF5)
                                      : const Color(0xFFF5F5F5),
                              fg: s.deletionPending
                                  ? const Color(0xFFC2410C)
                                  : s.status == 'active'
                                      ? const Color(0xFF059669)
                                      : const Color(0xFF737373),
                            )),
                            DataCell(
                              Align(
                                alignment: Alignment.centerRight,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 12),
                                  child: _staffActions(context, s, all),
                                ),
                              ),
                            ),
                          ]),
                      ],
                    ),
            ),
            if (pages > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                        onPressed: page > 0
                            ? () => setState(() => _page = page - 1)
                            : null,
                        child: const Text('Previous')),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: kMaroon,
                          borderRadius: BorderRadius.circular(8)),
                      child: Text('${page + 1}',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                    ),
                    TextButton(
                        onPressed: page < pages - 1
                            ? () => setState(() => _page = page + 1)
                            : null,
                        child: const Text('Next')),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _compactDirectory(
      BuildContext context,
      List<StaffMember> visible,
      List<StaffMember> all,
      String Function(StaffMember) code,
      int matchCount) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: Column(
                children: [
                  Icon(
                    all.isEmpty ? Icons.groups_outlined : Icons.search_off,
                    color: kMaroon,
                    size: 30,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    all.isEmpty
                        ? 'No staff records yet'
                        : 'No staff match these filters',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    all.isEmpty
                        ? 'Add a staff member to build the dorm operations team.'
                        : 'Adjust the search or filters to see more staff.',
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(color: kTextSecondary, fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  if (all.isEmpty)
                    OutlinedButton.icon(
                      onPressed: () => _openForm(context, all),
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('Add Staff'),
                    )
                  else
                    TextButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                      label: const Text('Clear filters'),
                    ),
                ],
              ),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              _compactStaffRow(context, visible[i], all, code),
              if (i < visible.length - 1) const Divider(height: 1),
            ],
          if (visible.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: kBorder))),
              child: Text(
                'Showing ${visible.length} of $matchCount matching staff',
                style: const TextStyle(fontSize: 12, color: kTextSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _compactStaffRow(BuildContext context, StaffMember staff,
      List<StaffMember> all, String Function(StaffMember) code) {
    final statusLabel = staff.deletionPending
        ? 'Deletion Pending'
        : staff.status == 'unknown'
            ? 'Needs review'
            : staff.status[0].toUpperCase() + staff.status.substring(1);
    final statusColors = staff.deletionPending
        ? (kWarningSurface, kWarning)
        : staff.status == 'active'
            ? (kSuccessSurface, kSuccess)
            : staff.status == 'unknown'
                ? (kWarningSurface, kWarning)
                : (const Color(0xFFF3F4F6), kTextSecondary);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: kBrandTint, shape: BoxShape.circle),
                child: Text(initials(staff.fullName),
                    style: const TextStyle(
                        color: kMaroon,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(staff.fullName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: kTextPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(code(staff),
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 11.5)),
                    if (staff.accountEmail != null &&
                        staff.accountEmail!.isNotEmpty)
                      Text(staff.accountEmail!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: kTextSecondary, fontSize: 11.5)),
                  ],
                ),
              ),
              _staffActions(context, staff, all),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: kBrandTint,
                  borderRadius: BorderRadius.circular(DmRadius.control),
                ),
                child: Text(staff.position,
                    style: const TextStyle(
                        color: kMaroonDark,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600)),
              ),
              Pill(statusLabel, bg: statusColors.$1, fg: statusColors.$2),
              if (staff.phone != null && staff.phone!.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.call_outlined,
                        color: kTextSecondary, size: 15),
                    const SizedBox(width: 6),
                    Text(staff.phone!,
                        style: const TextStyle(
                            color: kTextSecondary, fontSize: 12)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _manageAccount(BuildContext context, StaffMember staff) async {
    final retryOnly = _passwordEmailRetryStaffIds.contains(staff.id);
    final setupEmailRetry =
        retryOnly && _setupEmailRetryStaffIds.contains(staff.id);
    final isLinked = staff.authUid != null || retryOnly;
    final setupFlow = !isLinked || setupEmailRetry;
    final retryActionLabel = setupFlow
        ? 'Retry setup email'
        : 'Retry password reset email';
    final controller = TextEditingController(
      text: staff.accountEmail ?? _passwordEmailRetryAddresses[staff.id] ?? '',
    );
    final request = await showDialog<_StaffAccountRequest>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(!isLinked
            ? 'Set Up Staff Account'
            : setupEmailRetry
                ? 'Retry Setup Email'
                : 'Staff Password Reset'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!isLinked) ...[
                Text(
                  'Create or link the sign-in account for ${staff.fullName}.',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Enter the Staff member’s email address. DormEase will create an account or link an eligible existing account, then request a password setup email. Tenant and Admin accounts cannot be linked.',
                  style: TextStyle(
                      fontSize: 12, color: kTextSecondary, height: 1.4),
                ),
                const SizedBox(height: 12),
              ] else ...[
                Text(
                  setupEmailRetry
                      ? 'The Staff account is linked. Retry sending the password setup email to ${staff.fullName}.'
                      : 'Send a password reset link to ${staff.fullName}\'s registered email.',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: controller,
                enabled: !isLinked,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText:
                      isLinked ? 'Staff email address' : 'Staff Email Address',
                  hintText: isLinked ? null : 'staff.member@gmail.com',
                  helperText: isLinked
                      ? 'This action only sends the password email; it does not create or relink an account.'
                      : 'The password is never shown to the Admin or stored in DormEase.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(
                dialogContext,
                _StaffAccountRequest(
                  isLinked
                      ? (staff.accountEmail ?? controller.text.trim())
                      : controller.text.trim(),
                )),
            child: Text(isLinked
                ? (setupEmailRetry
                    ? 'Retry Setup Email'
                    : 'Send Password Reset Email')
                : 'Set Up Account'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (request == null || request.email.isEmpty) return;
    final email = request.email.trim().toLowerCase();
    if (InputValidation.emailError(email) != null) {
      if (context.mounted) toast(context, 'Enter a valid Staff sign-in email.');
      return;
    }
    if (_busyStaffIds.contains(staff.id)) return;
    setState(() => _busyStaffIds.add(staff.id));
    try {
      if (!isLinked) {
        await Db.provisionStaffAccount(staffId: staff.id, email: email);
      } else if (!retryOnly && staff.authUid != null) {
        // Revalidate the existing link and refresh Auth displayName from the
        // Staff profile before Firebase generates its password-reset email.
        await Db.linkStaffAccount(staff.id, email);
      }
      try {
        // This separate retry path never calls account setup again.
        await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
        if (mounted) {
          setState(() {
            _passwordEmailRetryStaffIds.remove(staff.id);
            _setupEmailRetryStaffIds.remove(staff.id);
            _passwordEmailRetryAddresses.remove(staff.id);
          });
          _showFlash(isLinked
              ? 'Firebase accepted the password email request for $email.'
              : 'Staff account successfully set up. Firebase accepted the password setup email request for $email.');
        }
      } on FirebaseAuthException catch (error) {
        if (mounted) {
          setState(() {
            _passwordEmailRetryStaffIds.add(staff.id);
            if (isLinked && !setupEmailRetry) {
              _setupEmailRetryStaffIds.remove(staff.id);
            } else {
              _setupEmailRetryStaffIds.add(staff.id);
            }
            _passwordEmailRetryAddresses[staff.id] = email;
          });
        }
        if (mounted) {
          toast(
            context,
            '${setupFlow ? 'Staff account was successfully set up, but the password email could not be sent.' : 'The password reset email could not be sent.'} ${staffPasswordSetupEmailErrorMessage(code: error.code)} $retryActionLabel to try again.',
          );
        }
      } catch (_) {
        if (mounted) {
          setState(() {
            _passwordEmailRetryStaffIds.add(staff.id);
            if (isLinked && !setupEmailRetry) {
              _setupEmailRetryStaffIds.remove(staff.id);
            } else {
              _setupEmailRetryStaffIds.add(staff.id);
            }
            _passwordEmailRetryAddresses[staff.id] = email;
          });
          toast(
            context,
            '${setupFlow ? 'Staff account was successfully set up, but the password email could not be sent.' : 'The password reset email could not be sent.'} $retryActionLabel to try again.',
          );
        }
      }
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        toast(
          context,
          staffAccountSetupErrorMessage(
            code: error.code,
            message: error.message,
            details: error.details,
            staffProvisioning: !isLinked,
          ),
        );
      }
    } on FirebaseAuthException catch (error) {
      if (context.mounted) {
        toast(
          context,
          '${staffPasswordSetupEmailErrorMessage(code: error.code)} Retry the password setup email action to try again.',
        );
      }
    } catch (_) {
      if (context.mounted) {
        toast(
          context,
          isLinked
              ? 'Could not send the password reset email. Please try again.'
              : 'Could not set up the Staff account. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busyStaffIds.remove(staff.id));
    }
  }

  /// Add (existing == null) or edit a staff member.
  Future<void> _openForm(BuildContext context, List<StaffMember> all,
      {StaffMember? existing}) async {
    if (existing?.deletionPending == true) {
      toast(context, 'Deletion is pending. Retry Delete to continue cleanup.');
      return;
    }
    final r = await showDialog<_StaffForm>(
      context: context,
      builder: (_) => _StaffDialog(
        existing: existing,
        takenPhones: all
            .where((s) => s.id != existing?.id)
            .map((s) =>
                InputValidation.normalizePhilippineMobile(s.phone ?? '') ??
                (s.phone ?? '').trim())
            .where((p) => p.isNotEmpty)
            .toSet(),
      ),
    );
    if (r == null) return;

    try {
      if (existing?.status == 'active' && r.status == 'inactive') {
        final assignedJobs = await Db.assignedMaintenance(existing!.id).first;
        final openJobs = assignedJobs.where((job) => job.status != 'resolved');
        if (openJobs.isNotEmpty) {
          if (context.mounted) {
            toast(
              context,
              'Reassign or resolve ${openJobs.length} open job${openJobs.length == 1 ? '' : 's'} before deactivating this Staff member.',
            );
          }
          return;
        }
      }

      if (existing == null) {
        await Db.addStaff(
          fullName: r.fullName,
          position: r.position,
          phone: r.phone,
          hiredDate: r.hiredDate ?? DateTime.now(),
        );
      } else {
        if (_busyStaffIds.contains(existing.id)) return;
        setState(() => _busyStaffIds.add(existing.id));
        try {
          await Db.updateStaff(
            id: existing.id,
            fullName: r.fullName,
            position: r.position,
            phone: r.phone,
            status: r.status,
            hiredDate: r.hiredDate,
          );
        } on FirebaseFunctionsException catch (error) {
          if (context.mounted) {
            toast(context, error.message ?? 'Could not save Staff changes.');
          }
          return;
        } finally {
          if (mounted) setState(() => _busyStaffIds.remove(existing.id));
        }
      }
      if (mounted) {
        _showFlash(existing == null ? 'Staff added.' : 'Staff updated.');
      }
    } catch (e) {
      if (context.mounted) toast(context, 'Could not save: $e');
    }
  }
}

class _StaffForm {
  final String fullName, position, phone, status;
  final DateTime? hiredDate;
  const _StaffForm(
      {required this.fullName,
      required this.position,
      required this.phone,
      required this.status,
      required this.hiredDate});
}

class _StaffAccountRequest {
  final String email;
  const _StaffAccountRequest(this.email);
}

class _StaffDialog extends StatefulWidget {
  final StaffMember? existing;
  final Set<String> takenPhones;
  const _StaffDialog({this.existing, required this.takenPhones});

  @override
  State<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends State<_StaffDialog> {
  late final _name = TextEditingController(text: widget.existing?.fullName);
  late final _phone = TextEditingController(text: widget.existing?.phone);
  late String? _position = widget.existing?.position.trim().isNotEmpty == true
      ? widget.existing!.position
      : null;
  late String? _status = widget.existing == null
      ? 'active'
      : (widget.existing!.status == 'active' ||
              widget.existing!.status == 'inactive'
          ? widget.existing!.status
          : null);
  late DateTime? _hired = widget.existing?.hiredDate ??
      (widget.existing == null ? DateTime.now() : null);
  String? _nameErr, _phoneErr, _posErr, _statusErr;

  bool get _editing => widget.existing != null;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    setState(() {
      _nameErr = name.isEmpty ? 'Enter the full name.' : null;
      final normalizedPhone = InputValidation.normalizePhilippineMobile(phone);
      _phoneErr = InputValidation.contactError(phone, required: true) ??
          (normalizedPhone != null &&
                  widget.takenPhones.contains(normalizedPhone)
              ? 'This contact number is already used.'
              : null);
      _posErr = _position == null ? 'Select a position.' : null;
      _statusErr = _status == null ? 'Select a status.' : null;
    });
    if (_nameErr != null ||
        _phoneErr != null ||
        _posErr != null ||
        _statusErr != null) {
      return;
    }
    Navigator.pop(
        context,
        _StaffForm(
            fullName: name,
            position: _position!,
            phone: InputValidation.normalizePhilippineMobile(phone) ?? phone,
            status: _status!,
            hiredDate: _hired));
  }

  Future<void> _pickDate() async {
    final firstDate = DateTime(2000);
    final lastDate = DateTime(2036);
    final storedDate = _hired ?? DateTime.now();
    final initialDate = storedDate.isBefore(firstDate)
        ? firstDate
        : storedDate.isAfter(lastDate)
            ? lastDate
            : storedDate;
    final d = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: firstDate,
        lastDate: lastDate);
    if (d != null) setState(() => _hired = d);
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13)),
      );

  Widget _responsivePair(Widget first, Widget second) => LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 360
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [first, const SizedBox(height: 12), second],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: first),
                  const SizedBox(width: 12),
                  Expanded(child: second),
                ],
              ),
      );

  @override
  Widget build(BuildContext context) {
    // A position saved before the list was fixed must still be selectable.
    final positions = [
      ..._positions,
      if (_position != null && !_positions.contains(_position)) _position!,
    ];

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: kBrandTint,
                      borderRadius: BorderRadius.circular(DmRadius.control),
                    ),
                    child: const Icon(Icons.badge_outlined,
                        color: kMaroon, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_editing ? 'Edit Staff' : 'Add Staff',
                            style: const TextStyle(
                                fontSize: 20, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                            _editing
                                ? 'Update this team member’s details.'
                                : 'Register a team member for dorm operations.',
                            style: const TextStyle(
                                color: kTextSecondary, fontSize: 12.5)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 16),
              const Text('STAFF PROFILE',
                  style: TextStyle(
                      color: kTextSecondary,
                      fontSize: 10.5,
                      letterSpacing: .7,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              _label('Full Name'),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(isDense: true, errorText: _nameErr),
              ),
              const SizedBox(height: 14),
              _responsivePair(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Contact Number'),
                    TextField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: InputDecoration(
                          isDense: true,
                          hintText: '09171234567',
                          errorText: _phoneErr),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Position'),
                    DropdownButtonFormField<String>(
                      initialValue: _position,
                      isDense: true,
                      isExpanded: true,
                      hint: const Text('Select a position'),
                      decoration:
                          InputDecoration(isDense: true, errorText: _posErr),
                      items: [
                        for (final p in positions)
                          DropdownMenuItem(value: p, child: Text(p)),
                      ],
                      onChanged: (v) => setState(() => _position = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text('EMPLOYMENT',
                  style: TextStyle(
                      color: kTextSecondary,
                      fontSize: 10.5,
                      letterSpacing: .7,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              _responsivePair(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Status'),
                    DropdownButtonFormField<String>(
                      initialValue: _status,
                      isDense: true,
                      hint: const Text('Select a status'),
                      decoration: InputDecoration(
                        isDense: true,
                        errorText: _statusErr,
                      ),
                      items: const [
                        DropdownMenuItem(
                            value: 'active', child: Text('Active')),
                        DropdownMenuItem(
                            value: 'inactive', child: Text('Inactive')),
                      ],
                      onChanged: (v) => setState(() {
                        _status = v;
                        _statusErr = null;
                      }),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label('Hired Date'),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _pickDate,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                            isDense: true,
                            suffixIcon:
                                Icon(Icons.calendar_today_outlined, size: 16)),
                        child: Text(_hired == null
                            ? 'Not recorded · tap to set'
                            : '${_hired!.month.toString().padLeft(2, '0')}/${_hired!.day.toString().padLeft(2, '0')}/${_hired!.year}'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),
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
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: kMaroon,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: _save,
                      child: Text(_editing ? 'Save Changes' : 'Add Staff',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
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

class _RemoveStaffDialog extends StatelessWidget {
  final StaffMember staff;
  const _RemoveStaffDialog({required this.staff});

  @override
  Widget build(BuildContext context) {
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
              Text('Remove ${staff.fullName}?',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                  staff.deletionPending
                      ? 'Deletion cleanup is pending. Retry to continue removing the linked sign-in and Staff profile. Completed maintenance history is retained.'
                      : 'This removes the linked sign-in and Staff profile. Completed maintenance history is retained. To keep the Staff record, set the status to Inactive instead.',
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
                      label: Text(
                          staff.deletionPending ? 'Retry Delete' : 'Delete'),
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
