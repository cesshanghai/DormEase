import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/input_validation.dart';
import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'admin_widgets.dart';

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
  String _role = 'all';
  String _status = 'all'; // all | active | inactive
  int _page = 0;
  String? _flash;
  final Set<String> _busyStaffIds = {};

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

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StaffMember>>(
      stream: Db.staff(),
      builder: (context, snap) {
        if (snap.hasError) {
          return const Center(child: Text('Could not load staff.'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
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
          padding: const EdgeInsets.all(32),
          children: [
            PageHero(
              eyebrow: 'Tenant Inventory',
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
            CardGrid(children: [
              SummaryCard(
                  icon: Icons.groups_outlined,
                  label: 'Total Staff',
                  value: '$total',
                  note: 'Dorm residence team'),
              SummaryCard(
                  icon: Icons.verified_user_outlined,
                  label: 'Active on Duty',
                  value: '$active',
                  note: '$coverage% operational coverage'),
              SummaryCard(
                  icon: Icons.build_outlined,
                  label: 'Maintenance',
                  value: '$maintenance',
                  note: 'Repairs & facilities'),
              SummaryCard(
                  icon: Icons.headset_mic_outlined,
                  label: 'Caretakers',
                  value: '$desk',
                  note: 'Dorm caretaking'),
            ]),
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
                ],
              ),
            ),
            DataCard(
              empty: 'No staff found. Click "Add Staff" to create an account.',
              columns: const [
                'Full Name',
                'Position',
                'Contact Number',
                'Status',
                'Actions'
              ],
              footer: 'Showing ${visible.length} of $total staff',
              rows: [
                for (final s in visible)
                  DataRow(cells: [
                    DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(
                            color: Color(0xFFFFE4E6), shape: BoxShape.circle),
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
                                    fontSize: 12, color: Color(0xFF9CA3AF))),
                            if (s.accountEmail != null)
                              Text(s.accountEmail!,
                                  style: const TextStyle(
                                      fontSize: 11, color: Color(0xFF737373))),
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
                        s.phone == null || s.phone!.isEmpty ? '—' : s.phone!,
                        style: const TextStyle(color: Color(0xFF525252)))),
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
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ActionIcon(
                          icon: Icons.link,
                          tooltip: s.authUid == null
                              ? 'Link existing or create sign-in account'
                              : 'Request a password reset email',
                          onPressed: !s.deletionPending &&
                                  s.status == 'active' &&
                                  !_busyStaffIds.contains(s.id)
                              ? () => _manageAccount(context, s)
                              : null,
                        ),
                        ActionIcon(
                          icon: Icons.edit_outlined,
                          tooltip: s.deletionPending
                              ? 'Deletion pending; retry Delete to continue'
                              : 'Edit staff',
                          onPressed: !s.deletionPending &&
                                  !_busyStaffIds.contains(s.id)
                              ? () => _openForm(context, all, existing: s)
                              : null,
                        ),
                        ActionIcon(
                          icon: Icons.delete_outline,
                          tooltip:
                              s.deletionPending ? 'Retry deletion' : 'Delete',
                          color: const Color(0xFFF43F5E),
                          onPressed: _busyStaffIds.contains(s.id)
                              ? null
                              : () => _delete(context, s),
                        ),
                      ],
                    )),
                  ]),
              ],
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

  Future<void> _manageAccount(BuildContext context, StaffMember staff) async {
    final controller = TextEditingController(text: staff.accountEmail ?? '');
    final request = await showDialog<_StaffAccountRequest>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(staff.authUid == null
            ? 'Set up ${staff.fullName}\'s sign-in'
            : 'Request password reset'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: controller,
            enabled: staff.authUid == null,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(
              labelText: 'Staff sign-in email',
              helperText: staff.authUid == null
                  ? 'Create a new passwordless account or link an existing Firebase account.'
                  : 'This requests a password reset link. If the Staff member already has a password, they can choose a new one from the link.',
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel')),
          if (staff.authUid == null)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext,
                  _StaffAccountRequest(controller.text.trim(), false)),
              child: const Text('Link existing'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(
                dialogContext,
                _StaffAccountRequest(
                  staff.accountEmail ?? controller.text.trim(),
                  staff.authUid == null,
                )),
            child: Text(staff.authUid == null
                ? 'Create new account'
                : 'Send password reset email'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (request == null || request.email.isEmpty) return;
    final email = request.email.trim().toLowerCase();
    if (InputValidation.emailError(email) != null) {
      toast(context, 'Enter a valid Staff sign-in email.');
      return;
    }
    if (_busyStaffIds.contains(staff.id)) return;
    setState(() => _busyStaffIds.add(staff.id));
    try {
      if (staff.authUid == null && request.provisionNew) {
        await Db.provisionStaffAccount(staffId: staff.id, email: email);
        try {
          await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
          if (mounted) {
            _showFlash(
                'Staff account created. Password setup email request submitted; delivery is unconfirmed.');
          }
        } catch (error) {
          if (mounted) {
            toast(context,
                'Account created and linked, but setup email request failed. Use the password reset action to retry. $error');
          }
        }
      } else if (staff.authUid == null) {
        await Db.linkStaffAccount(staff.id, email);
        if (mounted) {
          _showFlash(
              'Existing Staff account linked. They can sign in with their current password; use Forgot Password if needed.');
        }
      } else {
        await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
        if (mounted) {
          _showFlash(
              'Password setup email request submitted; delivery is unconfirmed.');
        }
      }
    } on FirebaseFunctionsException catch (error) {
      if (context.mounted) {
        toast(context, error.message ?? 'Could not set up the Staff account.');
      }
    } catch (error) {
      if (context.mounted) {
        toast(context, 'Could not set up the Staff account: $error');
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
  final bool provisionNew;
  const _StaffAccountRequest(this.email, this.provisionNew);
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
  late String? _position =
      widget.existing?.position.trim().isNotEmpty == true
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
              Text(_editing ? 'Edit Staff' : 'Add Staff',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                  _editing
                      ? 'Update the staff member\'s details.'
                      : 'Register a new staff member for the dormitory.',
                  style: const TextStyle(color: Colors.black54, fontSize: 13)),
              const SizedBox(height: 18),
              _label('Full Name'),
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(isDense: true, errorText: _nameErr),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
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
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Position'),
                        DropdownButtonFormField<String>(
                          initialValue: _position,
                          isDense: true,
                          isExpanded: true,
                          hint: const Text('Select a position'),
                          decoration: InputDecoration(
                              isDense: true, errorText: _posErr),
                          items: [
                            for (final p in positions)
                              DropdownMenuItem(value: p, child: Text(p)),
                          ],
                          onChanged: (v) => setState(() => _position = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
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
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _label('Hired Date'),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _pickDate,
                          child: InputDecorator(
                            decoration: const InputDecoration(
                                isDense: true,
                                suffixIcon: Icon(Icons.calendar_today_outlined,
                                    size: 16)),
                            child: Text(_hired == null
                                ? 'Not recorded · tap to set'
                                : '${_hired!.month.toString().padLeft(2, '0')}/${_hired!.day.toString().padLeft(2, '0')}/${_hired!.year}'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
