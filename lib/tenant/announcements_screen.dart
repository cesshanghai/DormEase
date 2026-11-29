import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class AnnouncementsScreen extends StatelessWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Announcements')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: StreamBuilder<List<Announcement>>(
            stream: Db.announcements(),
            builder: (context, snap) {
              if (snap.hasError) {
                return const _AnnouncementState(
                  icon: Icons.error_outline,
                  message: 'Announcements are temporarily unavailable.',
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
              final list = snap.data!;
              if (list.isEmpty) {
                return const _AnnouncementState(
                  icon: Icons.campaign_outlined,
                  message: 'There are no announcements right now.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final a = list[i];
                  return AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_validImageUrl(a.imageUrl)) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Image.network(
                                a.imageUrl!,
                                fit: BoxFit.cover,
                                loadingBuilder: (context, child, progress) =>
                                    progress == null
                                        ? child
                                        : const ColoredBox(
                                            color: kBrandTint,
                                            child: Center(
                                              child: SizedBox(
                                                width: 24,
                                                height: 24,
                                                child:
                                                    CircularProgressIndicator(
                                                        strokeWidth: 2),
                                              ),
                                            ),
                                          ),
                                errorBuilder: (context, error, stackTrace) =>
                                    const ColoredBox(
                                  color: kBrandTint,
                                  child: Center(
                                    child: Icon(Icons.broken_image_outlined,
                                        color: kTextSecondary, size: 32),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Text(a.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(color: kMaroonDark)),
                        const SizedBox(height: 6),
                        Text(a.message, style: const TextStyle(height: 1.45)),
                        if (a.postedAt != null) ...[
                          const SizedBox(height: 12),
                          Row(children: [
                            const Icon(Icons.schedule_outlined,
                                size: 14, color: kTextSecondary),
                            const SizedBox(width: 6),
                            Text(fmtDate(a.postedAt!),
                                style: const TextStyle(
                                    fontSize: 12, color: kTextSecondary)),
                          ]),
                        ],
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  bool _validImageUrl(String? value) {
    if (value == null || value.isEmpty) return false;
    final uri = Uri.tryParse(value);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}

class _AnnouncementState extends StatelessWidget {
  final IconData icon;
  final String message;
  const _AnnouncementState({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: AppCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 30, color: kTextSecondary),
                const SizedBox(height: 10),
                Text(message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kTextSecondary, height: 1.4)),
              ],
            ),
          ),
        ),
      );
}
