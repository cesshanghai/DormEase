import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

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

  /// Green message under the header ("Staff deleted.") that disappears by itself.
  void _showFlash(String msg) {
    setState(() => _flash = msg);
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (mounted && _flash == msg) setState(() => _flash = null);
    });
  }

  Future<void> _delete(BuildContext context, StaffMember s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _RemoveStaffDialog(staff: s),
    );
    if (ok != true) return;
    try {
      await Db.deleteStaff(s.id);
      if (mounted) _showFlash('Staff deleted.');
    } catch (_) {
      if (context.mounted) toast(context, 'Could not delete the staff member.');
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
          final okStatus = _status == 'all' || s.status == _status;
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
                    tab('inactive', 'Inactive ($inactive)'),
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
                      s.status.isEmpty
                          ? s.status
                          : '${s.status[0].toUpperCase()}${s.status.substring(1)}',
                      bg: s.status == 'active'
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFF5F5F5),
                      fg: s.status == 'active'
                          ? const Color(0xFF059669)
                          : const Color(0xFF737373),
                    )),
                    DataCell(Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ActionIcon(
                          icon: Icons.edit_outlined,
                          tooltip: 'Edit staff',
                          onPressed: () => _openForm(context, all, existing: s),
                        ),
                        ActionIcon(
                          icon: Icons.delete_outline,
                          tooltip: 'Delete',
                          color: const Color(0xFFF43F5E),
                          onPressed: () => _delete(context, s),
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

  /// Add (existing == null) or edit a staff member.
  Future<void> _openForm(BuildContext context, List<StaffMember> all,
      {StaffMember? existing}) async {
    final r = await showDialog<_StaffForm>(
      context: context,
      builder: (_) => _StaffDialog(
        existing: existing,
        takenPhones: all
            .where((s) => s.id != existing?.id)
            .map((s) => (s.phone ?? '').trim())
            .where((p) => p.isNotEmpty)
            .toSet(),
      ),
    );
    if (r == null) return;

    final fs = FirebaseFirestore.instance;
    try {
      if (existing == null) {
        await fs.collection('staff').add({
          'fullName': r.fullName,
          'position': r.position,
          'phone': r.phone,
          'status': r.status,
          'hiredDate': Timestamp.fromDate(r.hiredDate),
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        final batch = fs.batch();
        batch.update(fs.collection('staff').doc(existing.id), {
          'fullName': r.fullName,
          'position': r.position,
          'phone': r.phone,
          'status': r.status,
          'hiredDate': Timestamp.fromDate(r.hiredDate),
        });
        // Reports assigned to this person keep a copy of the name.
        if (existing.fullName != r.fullName) {
          final jobs = await fs
              .collection('maintenance')
              .where('assignedTo', isEqualTo: existing.id)
              .get();
          for (final d in jobs.docs) {
            batch.update(d.reference, {'assignedName': r.fullName});
          }
        }
        await batch.commit();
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
  final DateTime hiredDate;
  const _StaffForm(
      {required this.fullName,
      required this.position,
      required this.phone,
      required this.status,
      required this.hiredDate});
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
  late String? _position = widget.existing?.position;
  late String _status =
      widget.existing?.status == 'inactive' ? 'inactive' : 'active';
  late DateTime _hired = widget.existing?.hiredDate ?? DateTime.now();
  String? _nameErr, _phoneErr, _posErr;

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
      _phoneErr = phone.isEmpty
          ? 'Enter the contact number.'
          : widget.takenPhones.contains(phone)
              ? 'This contact number is already used.'
              : null;
      _posErr = _position == null ? 'Select a position.' : null;
    });
    if (_nameErr != null || _phoneErr != null || _posErr != null) return;
    Navigator.pop(
        context,
        _StaffForm(
            fullName: name,
            position: _position!,
            phone: phone,
            status: _status,
            hiredDate: _hired));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: _hired,
        firstDate: DateTime(2000),
        lastDate: DateTime(2036));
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
                          decoration: const InputDecoration(isDense: true),
                          items: const [
                            DropdownMenuItem(
                                value: 'active', child: Text('Active')),
                            DropdownMenuItem(
                                value: 'inactive', child: Text('Inactive')),
                          ],
                          onChanged: (v) =>
                              setState(() => _status = v ?? 'active'),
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
                            child: Text(
                                '${_hired.month.toString().padLeft(2, '0')}/${_hired.day.toString().padLeft(2, '0')}/${_hired.year}'),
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
              const Text(
                  'This will permanently delete their staff account. This cannot be undone. To keep the record, set their status to Inactive instead.',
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
