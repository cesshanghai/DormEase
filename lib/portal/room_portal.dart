import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/public_room.dart';
import '../core/widgets.dart';
import '../guest/guest_application_screen.dart';
import '../guest/guest_application_confirmation_screen.dart';

// Public room pages, opened by scanning a room's QR code. No sign-in needed.
//   /portal/room/<roomId>        -> room details from the room QR code
//   /portal/rooms                -> public room browser
//   /portal/room/<roomId>/info   -> room details
//   /portal/announcements        -> announcements for visitors

const _kMaroon = Color(0xFF862846);
const _kMaroonDark = Color(0xFF4A1226);
const _kRose = Color(0xFFFFF1F2);
const _kLine = Color(0xFFE5E5E5);

/// Returns the page for a portal address, or null when the address is not a portal one
/// (so the app falls back to the admin site).
Route<dynamic>? portalRoute(RouteSettings settings) {
  final uri = Uri.tryParse(settings.name ?? '/');
  final path = uri?.pathSegments ?? const <String>[];
  Widget? page;
  if (path.length == 2 && path[0] == 'portal' && path[1] == 'rooms') {
    page = const PublicRoomBrowserPage();
  } else if (path.length == 2 &&
      path[0] == 'portal' &&
      path[1] == 'application-confirm') {
    final applicationId = uri?.queryParameters['applicationId']?.trim();
    final token = uri?.queryParameters['token']?.trim();
    if (applicationId != null &&
        applicationId.isNotEmpty &&
        token != null &&
        token.isNotEmpty) {
      page = GuestApplicationConfirmationScreen(
        applicationId: applicationId,
        token: token,
      );
    } else {
      page = Scaffold(
        appBar: AppBar(title: const Text('Application confirmation')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'This confirmation link is invalid or incomplete. Please open the original link from your approval email.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
  } else if (path.length == 3 && path[0] == 'portal' && path[1] == 'room') {
    page = RoomPortalPage(roomId: path[2]);
  } else if (path.length == 4 &&
      path[0] == 'portal' &&
      path[1] == 'room' &&
      path[3] == 'info') {
    page = RoomInfoPage(roomId: path[2]);
  } else if (path.length == 2 &&
      path[0] == 'portal' &&
      path[1] == 'announcements') {
    page = const PortalAnnouncementsPage();
  } else if (path.length == 2 && path[0] == 'portal' && path[1] == 'apply') {
    final selectedRoom = uri?.queryParameters['roomId'];
    page = selectedRoom == null
        ? const PublicRoomBrowserPage()
        : GuestApplicationScreen(initialRoomId: selectedRoom);
  } else if (path.length == 3 &&
      path[0] == 'portal' &&
      path[1] == 'apply' &&
      path[2] == 'form') {
    page = GuestApplicationScreen(initialRoomId: roomIdFromUri(uri));
  }
  if (page == null) return null;
  final shown = page;
  return MaterialPageRoute<void>(settings: settings, builder: (_) => shown);
}

// ───────────────────────────────────────────────────────── pages

class RoomPortalPage extends StatelessWidget {
  final String roomId;
  final Future<PublicRoom> Function(String roomId)? loadRoom;
  const RoomPortalPage({super.key, required this.roomId, this.loadRoom});

  @override
  Widget build(BuildContext context) {
    return _PortalShell(
      child: _RoomLoader(
        roomId: roomId,
        loadRoom: loadRoom,
        builder: (context, room) => _RoomDetails(room: room, qrEntry: true),
      ),
    );
  }
}

class RoomInfoPage extends StatelessWidget {
  final String roomId;
  final Future<PublicRoom> Function(String roomId)? loadRoom;
  const RoomInfoPage({super.key, required this.roomId, this.loadRoom});

  @override
  Widget build(BuildContext context) {
    return _PortalShell(
      child: _RoomLoader(
        roomId: roomId,
        loadRoom: loadRoom,
        builder: (context, room) => _RoomDetails(room: room),
      ),
    );
  }
}

Future<void> showPublicRoomPreview(BuildContext context, String roomId) =>
    showDialog<void>(
      context: context,
      builder: (_) => _PublicRoomPreviewDialog(roomId: roomId),
    );

class _PublicRoomPreviewDialog extends StatefulWidget {
  final String roomId;
  const _PublicRoomPreviewDialog({required this.roomId});

  @override
  State<_PublicRoomPreviewDialog> createState() =>
      _PublicRoomPreviewDialogState();
}

class _PublicRoomPreviewDialogState extends State<_PublicRoomPreviewDialog> {
  late Future<PublicRoom> _future = PublicRoomService.details(widget.roomId);

  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 740),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: const Text('Public room preview'),
                trailing: IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
              Flexible(
                child: FutureBuilder<PublicRoom>(
                  future: _future,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _Message(
                                'Could not load the public room preview.'),
                            TextButton.icon(
                              onPressed: () => setState(() => _future =
                                  PublicRoomService.details(widget.roomId)),
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return SingleChildScrollView(
                      child: _RoomDetails(room: snapshot.data!),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
}

class PublicRoomBrowserPage extends StatefulWidget {
  const PublicRoomBrowserPage({super.key});

  @override
  State<PublicRoomBrowserPage> createState() => _PublicRoomBrowserPageState();
}

String? roomIdFromUri(Uri? uri) => uri?.queryParameters['roomId'];

class _PublicRoomBrowserPageState extends State<PublicRoomBrowserPage> {
  late Future<List<PublicRoom>> _rooms;

  @override
  void initState() {
    super.initState();
    _rooms = _loadRooms();
  }

  Future<List<PublicRoom>> _loadRooms() => PublicRoomService.list();

  void _retry() => setState(() => _rooms = _loadRooms());

  @override
  Widget build(BuildContext context) => _PortalShell(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _HeroCard(
                title: 'Find your room',
                subtitle: 'Explore rooms and sleeping-space availability',
                icon: Icons.apartment_outlined,
              ),
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: () =>
                    Navigator.pushNamed(context, '/portal/announcements'),
                icon: const Icon(Icons.campaign_outlined),
                label: const Text('Public announcements'),
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<PublicRoom>>(
                future: _rooms,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _LoadError(onRetry: _retry);
                  }
                  if (!snapshot.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(36),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.data!.isEmpty) {
                    return const _Message(
                        'No rooms are available to browse right now.');
                  }
                  return Column(
                    children: snapshot.data!
                        .map((room) => _RoomCard(
                              room: room,
                              onTap: () => Navigator.pushNamed(
                                  context, '/portal/room/${room.id}/info'),
                            ))
                        .toList(),
                  );
                },
              ),
              const SizedBox(height: 8),
              const _Message(
                  'Choose a room to see its information and available bed positions before applying.'),
            ],
          ),
        ),
      );
}

class _RoomDetails extends StatelessWidget {
  final PublicRoom room;
  final bool qrEntry;
  const _RoomDetails({required this.room, this.qrEntry = false});

  @override
  Widget build(BuildContext context) {
    final occupied = room.activeTenantCount;
    final reserved = room.bedspaces.where((b) => b.status == 'reserved').length;
    final pending =
        room.bedspaces.where((b) => b.status == 'pending_application').length;
    final unavailable =
        room.bedspaces.where((b) => b.status == 'unavailable').length;
    final available =
        room.bedspaces.where((b) => b.status == 'available').length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HeroCard(title: room.roomNumber, subtitle: 'Room Details'),
          const SizedBox(height: 16),
          _RoomImageGallery(room: room),
          if (room.description.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(room.description, style: const TextStyle(height: 1.45)),
          ],
          if (room.amenities.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: room.amenities
                  .map((item) => Chip(
                        label: Text(item),
                        visualDensity: VisualDensity.compact,
                      ))
                  .toList(growable: false),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border.all(color: _kLine),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _RoomStatusChip(room: room),
                const SizedBox(height: 12),
                Text(
                    '${room.capacity} total bedspaces · ${room.activeTenantCount} active tenants',
                    style:
                        const TextStyle(fontSize: 15, color: Colors.black87)),
                const SizedBox(height: 4),
                Text(room.monthlyRate == null
                    ? 'Monthly rate unavailable'
                    : '₱${NumberFormat('#,##0.00').format(room.monthlyRate)} / month'),
                const SizedBox(height: 12),
                if (!room.inventoryInitialized)
                  const _InfoNotice(
                      'Bedspace availability has not been set up for public viewing yet.')
                else if (!room.availabilityReliable)
                  const _InfoNotice(
                      'Availability needs an admin review. No spaces are being offered here.')
                else ...[
                  Text(
                      '$occupied occupied · $reserved reserved · $pending pending · $available available · $unavailable unavailable',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 4),
                  Text(
                      'Upper available: ${room.availablePositionCount('upper')} · Lower available: ${room.availablePositionCount('lower')}',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.black54)),
                  const SizedBox(height: 12),
                  for (var i = 0; i < room.bedspaces.length; i += 2)
                    _BunkRow(
                      bunkNumber: room.bedspaces[i].bunkNumber,
                      upper: room.bedspaces[i],
                      lower: i + 1 < room.bedspaces.length
                          ? room.bedspaces[i + 1]
                          : null,
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (qrEntry)
            OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/portal/rooms'),
              icon: const Icon(Icons.apartment_outlined),
              label: const Text('View Other Rooms'),
            )
          else
            OutlinedButton(
              onPressed: () => Navigator.canPop(context)
                  ? Navigator.pop(context)
                  : Navigator.pushReplacementNamed(context, '/portal/rooms'),
              child: const Text('Back to rooms'),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () =>
                Navigator.pushNamed(context, '/portal/announcements'),
            icon: const Icon(Icons.campaign_outlined),
            label: const Text('Public announcements'),
          ),
          const SizedBox(height: 8),
          _ApplyButton(
            label: 'Apply for ${room.roomNumber}',
            enabled: room.canSelectPreference,
            onPressed: () => Navigator.pushNamed(
              context,
              '/portal/apply/form?roomId=${Uri.encodeQueryComponent(room.id)}',
            ),
          ),
          if (!room.canSelectPreference) ...[
            const SizedBox(height: 8),
            const _Message(
                'This room cannot accept a room preference right now. Browse another room or check back later.'),
            OutlinedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/portal/rooms'),
              icon: const Icon(Icons.apartment_outlined),
              label: const Text('Browse other rooms'),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  final PublicRoom room;
  final VoidCallback onTap;
  const _RoomCard({required this.room, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final occupied =
        room.bedspaces.where((space) => space.status == 'occupied').length;
    final available =
        room.bedspaces.where((space) => space.status == 'available').length;
    final reserved =
        room.bedspaces.where((space) => space.status == 'reserved').length;
    final pending = room.bedspaces
        .where((space) => space.status == 'pending_application')
        .length;
    final unavailable =
        room.bedspaces.where((space) => space.status == 'unavailable').length;
    final label = _occupancyLabel(
      room: room,
      occupied: occupied,
      reserved: reserved,
      pending: pending,
      available: available,
      unavailable: unavailable,
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _kLine),
        borderRadius: BorderRadius.circular(15),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                  color: _kRose, borderRadius: BorderRadius.circular(13)),
              clipBehavior: Clip.antiAlias,
              child: room.coverImageUrl == null
                  ? const Icon(Icons.meeting_room_outlined, color: _kMaroon)
                  : Image.network(room.coverImageUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const Icon(
                          Icons.meeting_room_outlined,
                          color: _kMaroon)),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(room.roomNumber,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 4),
                    Text(
                        '${room.activeTenantCount} of ${room.capacity} active · $label',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 4),
                    Text(
                        '${room.availablePositionCount('upper')} Upper · ${room.availablePositionCount('lower')} Lower available',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 4),
                    Text(
                        room.monthlyRate == null
                            ? 'Monthly rate unavailable'
                            : '₱${NumberFormat('#,##0.00').format(room.monthlyRate)} / month',
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                  ]),
            ),
            const Icon(Icons.chevron_right, color: Colors.black45),
          ]),
        ),
      ),
    );
  }
}

class _RoomImageGallery extends StatefulWidget {
  final PublicRoom room;
  const _RoomImageGallery({required this.room});

  @override
  State<_RoomImageGallery> createState() => _RoomImageGalleryState();
}

class _RoomImageGalleryState extends State<_RoomImageGallery> {
  late final PageController _controller = PageController();
  int _index = 0;

  List<String> get _images {
    final urls = <String>[];
    if (widget.room.coverImageUrl case final cover?) urls.add(cover);
    for (final url in widget.room.galleryImageUrls) {
      if (!urls.contains(url)) urls.add(url);
    }
    return urls;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = _images;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 220,
        child: images.isEmpty
            ? const ColoredBox(
                color: Color(0xFFF5F1F2),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.meeting_room_outlined,
                          size: 42, color: _kMaroon),
                      SizedBox(height: 8),
                      Text('Room photos coming soon',
                          style: TextStyle(color: Colors.black54)),
                    ],
                  ),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    controller: _controller,
                    itemCount: images.length,
                    onPageChanged: (value) => setState(() => _index = value),
                    itemBuilder: (context, index) => GestureDetector(
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => Dialog.fullscreen(
                          child: Stack(
                            children: [
                              Center(
                                child: InteractiveViewer(
                                  child: Image.network(images[index],
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) => const Icon(
                                          Icons.broken_image_outlined,
                                          size: 56)),
                                ),
                              ),
                              Positioned(
                                top: 12,
                                right: 12,
                                child: IconButton.filledTonal(
                                  onPressed: () => Navigator.pop(context),
                                  icon: const Icon(Icons.close),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      child: Image.network(
                        images[index],
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: Color(0xFFF5F1F2),
                          child: Center(
                              child: Icon(Icons.broken_image_outlined,
                                  size: 42, color: _kMaroon)),
                        ),
                      ),
                    ),
                  ),
                  if (images.length > 1)
                    Positioned(
                      left: 8,
                      right: 8,
                      top: 0,
                      bottom: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton.filledTonal(
                            onPressed: _index == 0
                                ? null
                                : () => _controller.previousPage(
                                    duration: const Duration(milliseconds: 180),
                                    curve: Curves.easeOut),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton.filledTonal(
                            onPressed: _index == images.length - 1
                                ? null
                                : () => _controller.nextPage(
                                    duration: const Duration(milliseconds: 180),
                                    curve: Curves.easeOut),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ),
                  if (images.length > 1)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(20)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          child: Text('${_index + 1} / ${images.length}',
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _RoomStatusChip extends StatelessWidget {
  final PublicRoom room;
  const _RoomStatusChip({required this.room});

  @override
  Widget build(BuildContext context) {
    final occupied =
        room.bedspaces.where((space) => space.status == 'occupied').length;
    final reserved =
        room.bedspaces.where((space) => space.status == 'reserved').length;
    final pending = room.bedspaces
        .where((space) => space.status == 'pending_application')
        .length;
    final available =
        room.bedspaces.where((space) => space.status == 'available').length;
    final unavailable =
        room.bedspaces.where((space) => space.status == 'unavailable').length;
    final text = _occupancyLabel(
      room: room,
      occupied: occupied,
      reserved: reserved,
      pending: pending,
      available: available,
      unavailable: unavailable,
    );
    final color = room.status == 'maintenance'
        ? const Color(0xFFB45309)
        : available > 0 && room.availabilityReliable
            ? const Color(0xFF166534)
            : const Color(0xFF6B7280);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 12, color: color, fontWeight: FontWeight.w600)),
    );
  }
}

String _occupancyLabel({
  required PublicRoom room,
  required int occupied,
  required int reserved,
  required int pending,
  required int available,
  required int unavailable,
}) {
  if (!room.inventoryInitialized) return 'Availability not set up';
  if (!room.availabilityReliable) return 'Availability under review';
  if (room.status == 'maintenance') return 'Under maintenance';
  final usableCapacity = room.capacity - unavailable;
  if (usableCapacity <= 0) return 'No usable bedspaces';
  if (occupied >= usableCapacity) return 'Fully occupied';
  if (available == 0) return 'No available bedspaces';
  if (occupied == 0 && reserved == 0 && pending == 0) {
    return 'Empty · $available available';
  }
  if (occupied == 0) return 'No occupants · $available available';
  return 'Partially occupied · $available available';
}

class _BunkRow extends StatelessWidget {
  final int bunkNumber;
  final PublicBedspace upper;
  final PublicBedspace? lower;
  const _BunkRow(
      {required this.bunkNumber, required this.upper, required this.lower});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFFAFAFA),
          border: Border.all(color: _kLine),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Bunk $bunkNumber',
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 7),
          _SpaceStatus(space: upper),
          if (lower != null) ...[
            const SizedBox(height: 6),
            _SpaceStatus(space: lower!),
          ],
        ]),
      );
}

class _SpaceStatus extends StatelessWidget {
  final PublicBedspace space;
  const _SpaceStatus({required this.space});

  @override
  Widget build(BuildContext context) {
    final title =
        '${space.position[0].toUpperCase()}${space.position.substring(1)}';
    final color = switch (space.status) {
      'available' => const Color(0xFF166534),
      'occupied' => const Color(0xFF4B5563),
      'reserved' => const Color(0xFF92400E),
      _ => const Color(0xFF6B7280),
    };
    final status = switch (space.status) {
      'pending_application' => 'Pending application',
      _ => space.status[0].toUpperCase() + space.status.substring(1),
    };
    return Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: 12))),
      Text(status,
          style: TextStyle(
              fontSize: 12, color: color, fontWeight: FontWeight.w600)),
    ]);
  }
}

class _InfoNotice extends StatelessWidget {
  final String text;
  const _InfoNotice(this.text);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: const Color(0xFFF5F5F5),
            borderRadius: BorderRadius.circular(10)),
        child: Text(text,
            style: const TextStyle(
                fontSize: 12, color: Colors.black54, height: 1.4)),
      );
}

class _LoadError extends StatelessWidget {
  final VoidCallback onRetry;
  final bool showBrowse;
  const _LoadError({required this.onRetry, this.showBrowse = false});

  @override
  Widget build(BuildContext context) => Column(children: [
        _Message(showBrowse
            ? 'We could not load this room right now. Check your connection and try again.'
            : 'We could not load room availability. Check your connection and try again.'),
        TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again')),
        if (showBrowse)
          OutlinedButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/portal/rooms'),
            icon: const Icon(Icons.apartment_outlined),
            label: const Text('Browse other rooms'),
          ),
      ]);
}

class _ApplyButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String label;
  final bool enabled;
  const _ApplyButton(
      {required this.onPressed,
      this.label = 'Choose a Room',
      this.enabled = true});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: _kMaroon,
          minimumSize: const Size.fromHeight(48),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onPressed: enabled ? onPressed : null,
        icon: const Icon(Icons.assignment_outlined),
        label: Text(label),
      );
}

bool _isValidAnnouncementImageUrl(String? value) {
  if (value == null || value.isEmpty) return false;
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty;
}

class PortalAnnouncementsPage extends StatelessWidget {
  const PortalAnnouncementsPage({super.key});

  // Anonymous visitors may see public and guest-only posts. A signed-in
  // session can query only public posts under the current Firestore Rules.
  // Tenant-only announcements never appear in this public portal.
  Stream<List<Announcement>> _stream() => FirebaseAuth.instance
          .authStateChanges()
          .asyncExpand((user) => FirebaseFirestore.instance
              .collection('announcements')
              .where('audience',
                  whereIn: user == null ? ['public', 'guests'] : ['public'])
              .snapshots())
          .map((s) {
        final list = s.docs.map((d) => Announcement.fromDoc(d)).toList();
        list.sort((a, b) {
          final x = a.postedAt, y = b.postedAt;
          if (x == null && y == null) return 0;
          if (x == null) return 1;
          if (y == null) return -1;
          return y.compareTo(x);
        });
        return list;
      });

  @override
  Widget build(BuildContext context) {
    final df = DateFormat('MMM dd, y');
    return _PortalShell(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (Navigator.canPop(context))
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  onTap: () => Navigator.pop(context),
                  child: const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.chevron_left, size: 18, color: _kMaroon),
                      Text('Back',
                          style: TextStyle(
                              color: _kMaroon,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                    ]),
                  ),
                ),
              ),
            const _HeroCard(
              title: 'Announcements',
              subtitle: 'Latest news from the dormitory',
              icon: Icons.campaign_outlined,
            ),
            const SizedBox(height: 18),
            StreamBuilder<List<Announcement>>(
              stream: _stream(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return const _Message(
                      'Announcements are not available right now.');
                }
                if (!snap.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 36),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFD4D4D4)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Center(
                      child: Text('No announcements yet.',
                          style: TextStyle(color: Colors.black54)),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final a in list)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: _kLine),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_isValidAnnouncementImageUrl(a.imageUrl)) ...[
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => showImageDialog(
                                    context, a.title, a.imageUrl),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: Image.network(
                                      a.imageUrl!,
                                      fit: BoxFit.cover,
                                      loadingBuilder: (_, child, progress) =>
                                          progress == null
                                              ? child
                                              : const ColoredBox(
                                                  color: _kRose,
                                                  child: Center(
                                                    child: SizedBox(
                                                      width: 22,
                                                      height: 22,
                                                      child:
                                                          CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                      errorBuilder: (_, __, ___) =>
                                          const ColoredBox(
                                        color: _kRose,
                                        child: Center(
                                          child: Icon(
                                            Icons.broken_image_outlined,
                                            color: Colors.black38,
                                            size: 28,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: const BoxDecoration(
                                      color: _kRose, shape: BoxShape.circle),
                                  child: const Icon(Icons.campaign_outlined,
                                      size: 18, color: _kMaroon),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(a.title,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14.5)),
                                      if (a.postedAt != null)
                                        Text(df.format(a.postedAt!),
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Colors.black38)),
                                      const SizedBox(height: 6),
                                      Text(a.message,
                                          style: const TextStyle(
                                              fontSize: 13.5,
                                              color: Colors.black54,
                                              height: 1.4)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────────────────── shared pieces

/// Loads one room live. Shows a message when it does not exist.
class _RoomLoader extends StatefulWidget {
  final String roomId;
  final Future<PublicRoom> Function(String roomId)? loadRoom;
  final Widget Function(BuildContext context, PublicRoom room) builder;
  const _RoomLoader({
    required this.roomId,
    this.loadRoom,
    required this.builder,
  });

  @override
  State<_RoomLoader> createState() => _RoomLoaderState();
}

class _RoomLoaderState extends State<_RoomLoader> {
  late Future<PublicRoom> _room;

  @override
  void initState() {
    super.initState();
    _room = _loadRoom();
  }

  @override
  void didUpdateWidget(covariant _RoomLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) _room = _loadRoom();
  }

  Future<PublicRoom> _loadRoom() =>
      (widget.loadRoom ?? PublicRoomService.details)(widget.roomId);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PublicRoom>(
      future: _room,
      builder: (context, snap) {
        if (snap.hasError) {
          final error = snap.error;
          if (error is FirebaseFunctionsException &&
              (error.code == 'not-found' ||
                  error.code == 'failed-precondition')) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _Message(
                    'This room page is no longer available. Browse other rooms to continue.'),
                OutlinedButton.icon(
                  onPressed: () =>
                      Navigator.pushNamed(context, '/portal/rooms'),
                  icon: const Icon(Icons.apartment_outlined),
                  label: const Text('Browse other rooms'),
                ),
              ],
            );
          }
          return _LoadError(
            showBrowse: true,
            onRetry: () => setState(() => _room = _loadRoom()),
          );
        }
        if (snap.connectionState != ConnectionState.done || !snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(60),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return widget.builder(context, snap.data!);
      },
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  const _Message(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54, height: 1.4)),
        ),
      );
}

class _PortalShell extends StatelessWidget {
  final Widget child;
  const _PortalShell({required this.child});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final wide = media.size.width >= 600;
    return Scaffold(
      backgroundColor: wide ? const Color(0xFFF5F5F5) : Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(wide ? 24 : 0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 440,
                minHeight:
                    wide ? 0 : media.size.height - media.padding.vertical,
              ),
              child: Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(wide ? 22 : 0),
                  boxShadow: wide
                      ? const [
                          BoxShadow(
                              color: Color(0x22000000),
                              blurRadius: 30,
                              offset: Offset(0, 12))
                        ]
                      : null,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      color: const Color(0x99FFF1F2),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 14),
                      child: const Row(
                        children: [
                          DormEaseBrand(iconSize: 28),
                        ],
                      ),
                    ),
                    child,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  const _HeroCard({required this.title, this.subtitle, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_kMaroon, _kMaroonDark],
        ),
      ),
      child: Column(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 26, color: const Color(0xFFFECDD3)),
            const SizedBox(height: 8),
          ],
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w600)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle!,
                style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12)),
          ],
        ],
      ),
    );
  }
}
