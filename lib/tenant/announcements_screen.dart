import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/widgets.dart';

class AnnouncementsScreen extends StatelessWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Announcements')),
      body: StreamBuilder<List<Announcement>>(
        stream: Db.announcements(),
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text('Could not load announcements.'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.data!;
          if (list.isEmpty) {
            return const Center(child: Text('No announcements yet.'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final a = list[i];
              return AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(a.message),
                    if (a.postedAt != null) ...[
                      const SizedBox(height: 8),
                      Text(fmtDate(a.postedAt!),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.black45)),
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
