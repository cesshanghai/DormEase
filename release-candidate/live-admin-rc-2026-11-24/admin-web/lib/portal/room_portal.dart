import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../guest/guest_application_screen.dart';

// Public room pages, opened by scanning a room's QR code. No sign-in needed.
//   /portal/room/<roomId>        -> menu
//   /portal/room/<roomId>/info   -> room details
//   /portal/announcements        -> announcements for visitors

const _kMaroon = Color(0xFF862846);
const _kMaroonDark = Color(0xFF4A1226);
const _kRose = Color(0xFFFFF1F2);
const _kLine = Color(0xFFE5E5E5);

/// Returns the page for a portal address, or null when the address is not a portal one
/// (so the app falls back to the admin site).
Route<dynamic>? portalRoute(RouteSettings settings) {
  final path =
      Uri.tryParse(settings.name ?? '/')?.pathSegments ?? const <String>[];
  Widget? page;
  if (path.length == 3 && path[0] == 'portal' && path[1] == 'room') {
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
    page = const GuestApplicationScreen();
  }
  if (page == null) return null;
  final shown = page;
  return MaterialPageRoute<void>(settings: settings, builder: (_) => shown);
}

// ───────────────────────────────────────────────────────── pages

class RoomPortalPage extends StatelessWidget {
  final String roomId;
  const RoomPortalPage({super.key, required this.roomId});

  @override
  Widget build(BuildContext context) {
    return _PortalShell(
      child: _RoomLoader(
        roomId: roomId,
        builder: (context, room) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _HeroCard(title: room.roomNumber),
              const SizedBox(height: 24),
              _MenuButton(
                icon: Icons.meeting_room_outlined,
                label: 'View Room Info',
                onTap: () =>
                    Navigator.pushNamed(context, '/portal/room/$roomId/info'),
              ),
              const SizedBox(height: 12),
              _MenuButton(
                icon: Icons.campaign_outlined,
                label: 'View Announcements',
                onTap: () =>
                    Navigator.pushNamed(context, '/portal/announcements'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RoomInfoPage extends StatelessWidget {
  final String roomId;
  const RoomInfoPage({super.key, required this.roomId});

  @override
  Widget build(BuildContext context) {
    return _PortalShell(
      child: _RoomLoader(
        roomId: roomId,
        builder: (context, room) {
          final maintenance = room.status == 'maintenance';
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HeroCard(title: room.roomNumber, subtitle: 'Room Details'),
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
                      if (maintenance)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text('Under Maintenance',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFFB45309),
                                  fontWeight: FontWeight.w600)),
                        ),
                      Text(
                        '${room.capacity} bed ${room.capacity == 1 ? 'space' : 'spaces'}',
                        style: const TextStyle(
                            fontSize: 15, color: Colors.black87),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.black87,
                    side: const BorderSide(color: Color(0xFFD4D4D4)),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => Navigator.canPop(context)
                      ? Navigator.pop(context)
                      : Navigator.pushReplacementNamed(
                          context, '/portal/room/$roomId'),
                  child: const Text('Back'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class PortalAnnouncementsPage extends StatelessWidget {
  const PortalAnnouncementsPage({super.key});

  // Visitors see Public and Guests-only announcements (never Private ones).
  Stream<List<Announcement>> _stream() => FirebaseFirestore.instance
      .collection('announcements')
      .where('audience', whereIn: ['public', 'guests'])
      .snapshots()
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
                        child: Row(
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
                                crossAxisAlignment: CrossAxisAlignment.start,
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
  final Widget Function(BuildContext context, Room room) builder;
  const _RoomLoader({required this.roomId, required this.builder});

  @override
  State<_RoomLoader> createState() => _RoomLoaderState();
}

class _RoomLoaderState extends State<_RoomLoader> {
  late Future<Room> _room;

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

  Future<Room> _loadRoom() async {
    final response = await FirebaseFunctions.instance
        .httpsCallable('getPublicRoomDetails')
        .call<Map<Object?, Object?>>({'roomId': widget.roomId});
    final data = response.data;
    return Room(
      id: widget.roomId,
      roomNumber: data['roomNumber'] as String,
      capacity: (data['capacity'] as num).toInt(),
      status: data['status'] as String,
      monthlyRate: 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Room>(
      future: _room,
      builder: (context, snap) {
        if (snap.hasError) {
          if (snap.error is FirebaseFunctionsException &&
              (snap.error as FirebaseFunctionsException).code == 'not-found') {
            return const _Message(
                'Room not found. Please scan the QR code again.');
          }
          return const _Message('This room page is not available right now.');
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
                          horizontal: 20, vertical: 16),
                      child: Row(
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                                color: _kMaroon,
                                borderRadius: BorderRadius.circular(7)),
                            child: const Icon(Icons.apartment_outlined,
                                size: 16, color: Colors.white),
                          ),
                          const SizedBox(width: 8),
                          const Text('DormEase',
                              style: TextStyle(
                                  color: _kMaroon,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16)),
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

class _MenuButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _MenuButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const StadiumBorder(side: BorderSide(color: _kLine)),
      elevation: 0.5,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration:
                    const BoxDecoration(color: _kRose, shape: BoxShape.circle),
                child: Icon(icon, size: 18, color: _kMaroon),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 14.5)),
              ),
              const Icon(Icons.chevron_right, size: 20, color: Colors.black38),
            ],
          ),
        ),
      ),
    );
  }
}
