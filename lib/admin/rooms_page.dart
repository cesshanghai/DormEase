import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'add_room_dialog.dart';
import 'admin_widgets.dart';
import 'room_qr_dialog.dart';

const _pageSize = 10;

/// What the table shows. Maintenance is set by the admin; otherwise a room is
/// Occupied as soon as it has an active tenant.
String roomStatus(Room room, int tenantCount) {
  if (room.status == 'maintenance') return 'maintenance';
  return tenantCount > 0 ? 'occupied' : 'available';
}

class RoomsPage extends StatefulWidget {
  const RoomsPage({super.key});

  @override
  State<RoomsPage> createState() => _RoomsPageState();
}

class _RoomsPageState extends State<RoomsPage> {
  final _search = TextEditingController();
  String _filter = 'all';
  int _page = 0;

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
            if (rSnap.hasError || tSnap.hasError) {
              return const Center(child: Text('Could not load rooms.'));
            }
            if (!rSnap.hasData || !tSnap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final rooms = rSnap.data!;
            final tenants =
                tSnap.data!.where((t) => t.status == 'active').toList();
            List<Tenant> inRoom(Room r) =>
                tenants.where((t) => t.roomId == r.id).toList();

            final occupied = rooms.where((r) => inRoom(r).isNotEmpty).length;
            final underRepair =
                rooms.where((r) => r.status == 'maintenance').length;
            final avgRate = rooms.isEmpty
                ? 0.0
                : rooms.fold(0.0, (t, r) => t + r.monthlyRate) / rooms.length;
            final pct =
                rooms.isEmpty ? 0 : (occupied / rooms.length * 100).round();

            final q = _search.text.trim().toLowerCase();
            final shown = rooms.where((r) {
              if (q.isNotEmpty && !r.roomNumber.toLowerCase().contains(q)) {
                return false;
              }
              return _filter == 'all' ||
                  roomStatus(r, inRoom(r).length) == _filter;
            }).toList();
            final pages = (shown.length / _pageSize).ceil();
            final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
            final visible =
                shown.skip(page * _pageSize).take(_pageSize).toList();

            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                PageHero(
                  eyebrow: 'Tenant inventory',
                  title: 'Rooms Management',
                  subtitle:
                      'Manage room inventories, occupancy rates, and assigned tenants.',
                  action: HeroButton(
                      label: 'Add Room',
                      icon: Icons.add,
                      onPressed: () => _addRoom(context, rooms)),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                          child: _Summary(
                              value: '$pct%',
                              label: 'Active occupancy',
                              note:
                                  '$occupied of ${rooms.length} rooms occupied')),
                      const SizedBox(width: 16),
                      Expanded(
                          child: _Summary(
                              value: money(avgRate),
                              label: 'Average monthly rate',
                              note: 'Across registered units')),
                      const SizedBox(width: 16),
                      Expanded(
                          child: _Summary(
                              value:
                                  '$underRepair Room${underRepair == 1 ? '' : 's'}',
                              label: 'Maintenance queue',
                              note: 'Currently under repair')),
                    ],
                  ),
                ),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 280,
                              child: TextField(
                                controller: _search,
                                onChanged: (_) => setState(() => _page = 0),
                                decoration: const InputDecoration(
                                  hintText: 'Search by room number...',
                                  prefixIcon: Icon(Icons.search, size: 18),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            SizedBox(
                              width: 170,
                              child: DropdownButtonFormField<String>(
                                initialValue: _filter,
                                isDense: true,
                                decoration:
                                    const InputDecoration(isDense: true),
                                items: const [
                                  DropdownMenuItem(
                                      value: 'all',
                                      child: Text('All Statuses')),
                                  DropdownMenuItem(
                                      value: 'available',
                                      child: Text('Available')),
                                  DropdownMenuItem(
                                      value: 'occupied',
                                      child: Text('Occupied')),
                                  DropdownMenuItem(
                                      value: 'maintenance',
                                      child: Text('Maintenance')),
                                ],
                                onChanged: (v) => setState(() {
                                  _filter = v ?? 'all';
                                  _page = 0;
                                }),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (visible.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(40),
                          child: Center(
                              child: Text(
                                  rooms.isEmpty
                                      ? 'No rooms yet. Click "Add Room" to create one.'
                                      : 'No rooms match your search.',
                                  style:
                                      const TextStyle(color: Colors.black54))),
                        )
                      else
                        _table(context, rooms, visible, inRoom),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                  'Showing ${visible.length} of ${rooms.length} registered rooms',
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.black45)),
                            ),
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
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _table(BuildContext context, List<Room> all, List<Room> visible,
      List<Tenant> Function(Room) inRoom) {
    return LayoutBuilder(
      builder: (context, cons) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: cons.maxWidth),
          child: DataTable(
            headingRowHeight: 44,
            dataRowMinHeight: 56,
            dataRowMaxHeight: 72,
            columnSpacing: 24,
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
                  label: Text(c.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black45,
                          letterSpacing: 0.5,
                          fontWeight: FontWeight.w600)),
                ),
            ],
            rows: [for (final r in visible) _row(context, all, r, inRoom(r))],
          ),
        ),
      ),
    );
  }

  DataRow _row(
      BuildContext context, List<Room> all, Room room, List<Tenant> here) {
    final status = roomStatus(room, here.length);
    final (label, bg, fg) = switch (status) {
      'occupied' => (
          'Occupied',
          const Color(0xFFE0F2FE),
          const Color(0xFF0284C7)
        ),
      'maintenance' => (
          'Maintenance',
          const Color(0xFFFEF3C7),
          const Color(0xFFB45309)
        ),
      _ => ('Available', const Color(0xFFE8F8F0), const Color(0xFF059669)),
    };
    return DataRow(cells: [
      DataCell(Text(room.roomNumber,
          style: const TextStyle(fontWeight: FontWeight.w600))),
      DataCell(Text(
          '${room.capacity} ${room.capacity == 1 ? 'Person' : 'Persons'}')),
      DataCell(Text(money(room.monthlyRate))),
      DataCell(
        InkWell(
          onTap: () => _residents(context, room, here),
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
                        child: InitialsAvatar(t.fullName, size: 28)),
                  if (here.length > 3)
                    Text('+${here.length - 3} more',
                        style: const TextStyle(
                            fontSize: 11, color: Color(0xFFF43F5E))),
                  if (here.isEmpty)
                    const Text('No tenants',
                        style: TextStyle(color: Colors.black38)),
                ],
              ),
              Text('${here.length} of ${room.capacity} beds occupied',
                  style: const TextStyle(fontSize: 11, color: Colors.black45)),
            ],
          ),
        ),
      ),
      DataCell(Pill(label, bg: bg, fg: fg)),
      DataCell(Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ActionIcon(
              icon: Icons.qr_code_2,
              tooltip: 'Room QR code',
              color: kMaroon,
              onPressed: () => showRoomQrDialog(context, room)),
          ActionIcon(
              icon: Icons.edit_outlined,
              tooltip: 'Edit room',
              onPressed: () => _editRoom(context, all, room, here.length)),
          ActionIcon(
            icon: Icons.delete_outline,
            tooltip: 'Delete room',
            color: Colors.red,
            onPressed: () => _deleteRoom(context, room, here.length),
          ),
        ],
      )),
    ]);
  }

  Future<void> _deleteRoom(
      BuildContext context, Room room, int tenantCount) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => _DeleteRoomDialog(room: room, tenantCount: tenantCount),
    );
    if (ok != true) return;
    try {
      await Db.deleteRoom(room.id);
      if (context.mounted) toast(context, 'Room ${room.roomNumber} deleted.');
    } catch (e) {
      if (context.mounted) toast(context, 'Could not delete the room: $e');
    }
  }

  Future<void> _editRoom(BuildContext context, List<Room> rooms, Room room,
      int tenantCount) async {
    final r = await showRoomDialog(
      context,
      room: room,
      minCapacity: tenantCount,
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
      );
      if (context.mounted) toast(context, 'Room ${r.roomNumber} updated.');
    } catch (e) {
      if (context.mounted) toast(context, 'Could not update the room: $e');
    }
  }

  void _residents(BuildContext context, Room room, List<Tenant> here) {
    final rows = <Widget>[];
    for (final bed in bedLabels(room.capacity)) {
      Tenant? t;
      for (final x in here) {
        if ((x.bedNumber ?? '').trim().toLowerCase() == bed.toLowerCase()) {
          t = x;
        }
      }
      rows.add(ListTile(
        contentPadding: EdgeInsets.zero,
        leading: t == null
            ? const CircleAvatar(
                backgroundColor: Color(0xFFF1F1F1),
                child:
                    Icon(Icons.bed_outlined, size: 18, color: Colors.black38))
            : InitialsAvatar(t.fullName),
        title: Text(t?.fullName ?? 'Unassigned'),
        subtitle: Text('Bed $bed'),
        trailing: t == null
            ? const Pill('Available', bg: Color(0xFFE5E5E5), fg: Colors.black54)
            : const Pill('Occupied',
                bg: Color(0xFFE8F8F0), fg: Color(0xFF059669)),
      ));
    }
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Room ${room.roomNumber} — Residents'),
        content: SizedBox(
            width: 380, child: ListView(shrinkWrap: true, children: rows)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Close'))
        ],
      ),
    );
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
      );
      if (context.mounted) toast(context, 'Room ${r.roomNumber} added.');
    } catch (e) {
      if (context.mounted) toast(context, 'Could not add the room: $e');
    }
  }
}

class _Summary extends StatelessWidget {
  final String value, label, note;
  const _Summary(
      {required this.value, required this.label, required this.note});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value,
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(label.toUpperCase(),
                style: const TextStyle(
                    fontSize: 10, color: Colors.black45, letterSpacing: 0.5)),
            const SizedBox(height: 2),
            Text(note,
                style: const TextStyle(fontSize: 11, color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class _DeleteRoomDialog extends StatelessWidget {
  final Room room;
  final int tenantCount;
  const _DeleteRoomDialog({required this.room, required this.tenantCount});

  @override
  Widget build(BuildContext context) {
    final blocked = tenantCount > 0;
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
                      'This room still has $tenantCount active tenant${tenantCount > 1 ? 's' : ''} assigned. Please reassign them before deleting.',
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
