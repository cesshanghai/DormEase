import 'package:flutter/material.dart';

import '../core/bedspace.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

String roomDisplayName(Room room) {
  final normalized = room.roomNumber.trim().replaceFirst(
        RegExp(r'^room\s*', caseSensitive: false),
        '',
      );
  return normalized.isEmpty ? 'Room' : 'Room $normalized';
}

class RoomInventoryCard extends StatelessWidget {
  final Room room;
  final BedspaceOccupancy occupancy;
  final int residentCount;
  final VoidCallback onViewResidents;
  final VoidCallback onManageBedspaces;
  final VoidCallback onShowQr;
  final VoidCallback onPreview;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const RoomInventoryCard({
    super.key,
    required this.room,
    required this.occupancy,
    required this.residentCount,
    required this.onViewResidents,
    required this.onManageBedspaces,
    required this.onShowQr,
    required this.onPreview,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final visualState = roomOccupancyVisualState(
      occupancy,
      roomStatus: room.status,
    );
    final (status, statusColor, statusIcon) = switch (visualState) {
      RoomOccupancyVisualState.fullyOccupied => (
          'Fully occupied',
          kSuccess,
          Icons.people_alt_outlined
        ),
      RoomOccupancyVisualState.partiallyOccupied => (
          'Partially occupied',
          kWarning,
          Icons.people_outline
        ),
      RoomOccupancyVisualState.empty => (
          'Empty',
          kTextSecondary,
          Icons.meeting_room_outlined
        ),
      RoomOccupancyVisualState.maintenance => (
          'Maintenance',
          kWarning,
          Icons.build_outlined
        ),
      RoomOccupancyVisualState.unavailable => (
          'Unavailable',
          kTextSecondary,
          Icons.block_outlined
        ),
      RoomOccupancyVisualState.needsReview => (
          'Needs review',
          kError,
          Icons.error_outline
        ),
    };
    final capacity = room.capacity;
    final claimed = occupancy.assignedOrClaimed;
    final progress =
        capacity <= 0 ? 0.0 : (claimed / capacity).clamp(0.0, 1.0).toDouble();

    return AppCard(
      padding: const EdgeInsets.all(DmSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(roomDisplayName(room),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      '${room.capacity} bedspaces · ${money(room.monthlyRate)}/month',
                      style:
                          const TextStyle(color: kTextSecondary, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: DmSpace.sm),
              Container(
                constraints: const BoxConstraints(maxWidth: 144),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(DmRadius.control),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 14, color: statusColor),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (room.description.trim().isNotEmpty) ...[
            const SizedBox(height: DmSpace.sm),
            Text(
              room.description.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: kTextSecondary, fontSize: 12, height: 1.4),
            ),
          ],
          if (room.amenities.isNotEmpty) ...[
            const SizedBox(height: DmSpace.sm),
            Wrap(
              spacing: DmSpace.sm,
              runSpacing: DmSpace.xs,
              children: [
                for (final amenity in room.amenities.take(3))
                  _AmenityTag(label: amenity),
                if (room.amenities.length > 3)
                  _AmenityTag(label: '+${room.amenities.length - 3}'),
              ],
            ),
          ],
          const SizedBox(height: DmSpace.lg),
          Row(
            children: [
              Expanded(
                child: Text('Assigned or claimed',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: kTextSecondary,
                        )),
              ),
              Text('$claimed / $capacity',
                  style: const TextStyle(
                      color: kTextPrimary, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: DmSpace.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(DmRadius.pill),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: kBrandTint,
              valueColor: AlwaysStoppedAnimation<Color>(statusColor),
            ),
          ),
          const SizedBox(height: DmSpace.md),
          Wrap(
            spacing: DmSpace.sm,
            runSpacing: DmSpace.sm,
            children: [
              _CountTag(
                  icon: Icons.person_outline,
                  label: 'Occupied',
                  count: occupancy.occupied,
                  color: kSuccess),
              _CountTag(
                  icon: Icons.bookmark_border,
                  label: 'Reserved',
                  count: occupancy.reserved,
                  color: kWarning),
              _CountTag(
                  icon: Icons.schedule_outlined,
                  label: 'Pending',
                  count: occupancy.pendingApplication,
                  color: kInfo),
              _CountTag(
                  icon: Icons.bed_outlined,
                  label: 'Available',
                  count: occupancy.available,
                  color: kMaroon),
              if (occupancy.unavailable > 0)
                _CountTag(
                    icon: Icons.block_outlined,
                    label: 'Unavailable',
                    count: occupancy.unavailable,
                    color: kTextSecondary),
              if (occupancy.needsReview > 0)
                _CountTag(
                    icon: Icons.error_outline,
                    label: 'Review',
                    count: occupancy.needsReview,
                    color: kError),
            ],
          ),
          if (!occupancy.inventoryInitialized) ...[
            const SizedBox(height: DmSpace.md),
            const Text(
              'Bedspace inventory needs setup before availability can be managed.',
              style: TextStyle(color: kWarning, fontSize: 12, height: 1.4),
            ),
          ],
          const SizedBox(height: DmSpace.md),
          const Divider(height: 1),
          const SizedBox(height: DmSpace.sm),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: onViewResidents,
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.groups_outlined, size: 17),
                  label: Text('Assignments ($residentCount)'),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Room actions',
                onSelected: (action) {
                  switch (action) {
                    case 'qr':
                      onShowQr();
                      break;
                    case 'preview':
                      onPreview();
                      break;
                    case 'edit':
                      onEdit();
                      break;
                    case 'delete':
                      onDelete();
                      break;
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'qr', child: Text('Room QR code')),
                  PopupMenuItem(
                      value: 'preview', child: Text('Public preview')),
                  PopupMenuItem(value: 'edit', child: Text('Edit room')),
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, color: kError, size: 18),
                        SizedBox(width: 10),
                        Text('Delete room', style: TextStyle(color: kError)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onManageBedspaces,
              icon: const Icon(Icons.bed_outlined, size: 18),
              label: const Text('Manage bedspaces'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CountTag extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final Color color;

  const _CountTag({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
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
          Text('$count $label',
              style: TextStyle(
                  color: color, fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _AmenityTag extends StatelessWidget {
  final String label;
  const _AmenityTag({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(DmRadius.control),
      ),
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: kTextSecondary, fontSize: 10)),
    );
  }
}
