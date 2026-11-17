import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/widgets.dart';
import 'notices.dart';

class NotificationsScreen extends StatelessWidget {
  final AppUser user;
  const NotificationsScreen({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: StreamBuilder<List<Bill>>(
        stream: Db.tenantBills(user.uid),
        builder: (context, bSnap) {
          return StreamBuilder<List<Announcement>>(
            stream: Db.announcements(),
            builder: (context, aSnap) {
              if (!bSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final notices = [
                ...buildBillNotices(bSnap.data!),
                for (final a in (aSnap.data ?? const <Announcement>[]).take(10))
                  Notice(
                    icon: Icons.campaign_outlined,
                    bg: const Color(0xFFF1F5F9),
                    fg: const Color(0xFF334155),
                    title: a.title,
                    body: a.message,
                    time: a.postedAt,
                  ),
              ];
              if (notices.isEmpty) {
                return const Center(child: Text("You're all caught up."));
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final n in notices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          NoticeBox(
                              icon: n.icon,
                              bg: n.bg,
                              fg: n.fg,
                              title: n.title,
                              body: n.body),
                          if (n.time != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 4, top: 4),
                              child: Text(fmtDate(n.time!),
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.black45)),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
