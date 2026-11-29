import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'notices.dart';

class NotificationsScreen extends StatefulWidget {
  final AppUser user;
  final String? currentRoomNumber;
  const NotificationsScreen({
    super.key,
    required this.user,
    this.currentRoomNumber,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int _streamGeneration = 0;

  void _retry() => setState(() => _streamGeneration++);

  @override
  Widget build(BuildContext context) {
    final generation = _streamGeneration;
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: StreamBuilder<List<Bill>>(
        key: ValueKey('tenant-bills-$generation'),
        stream: Db.tenantBills(widget.user.uid),
        builder: (context, bSnap) => StreamBuilder<List<Announcement>>(
          key: ValueKey('tenant-announcements-$generation'),
          stream: Db.announcements(),
          builder: (context, aSnap) => StreamBuilder<List<Maintenance>>(
            key: ValueKey('tenant-maintenance-$generation'),
            stream: Db.tenantMaintenance(widget.user.uid),
            builder: (context, mSnap) {
              final billsLoading = !bSnap.hasData && !bSnap.hasError;
              final announcementsLoading = !aSnap.hasData && !aSnap.hasError;
              final maintenanceLoading = !mSnap.hasData && !mSnap.hasError;
              if (billsLoading && announcementsLoading && maintenanceLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              final notices = buildTenantNotifications(
                bills: bSnap.data,
                announcements: aSnap.data,
                maintenance: mSnap.data,
                currentRoomNumber: widget.currentRoomNumber,
              );
              final hasError =
                  bSnap.hasError || aSnap.hasError || mSnap.hasError;
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (bSnap.hasError)
                        _FeedError(
                          message: 'Billing notifications could not be loaded.',
                          onRetry: _retry,
                        ),
                      if (aSnap.hasError)
                        _FeedError(
                          message: 'Announcements could not be loaded.',
                          onRetry: _retry,
                        ),
                      if (mSnap.hasError)
                        _FeedError(
                          message:
                              'Maintenance notifications could not be loaded.',
                          onRetry: _retry,
                        ),
                      if (!bSnap.hasError && billsLoading)
                        const _FeedLoading(
                            message: 'Loading billing notifications…'),
                      if (!aSnap.hasError && announcementsLoading)
                        const _FeedLoading(message: 'Loading announcements…'),
                      if (!mSnap.hasError && maintenanceLoading)
                        const _FeedLoading(
                            message: 'Loading maintenance updates…'),
                      if (notices.isEmpty &&
                          hasError &&
                          !billsLoading &&
                          !announcementsLoading &&
                          !maintenanceLoading)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            hasError
                                ? 'No notifications are available from the feeds that loaded.'
                                : "You're all caught up.",
                            textAlign: TextAlign.center,
                          ),
                        ),
                      if (notices.isEmpty &&
                          !hasError &&
                          !billsLoading &&
                          !announcementsLoading &&
                          !maintenanceLoading)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: AppCard(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.notifications_none_rounded,
                                    color: kMaroon, size: 28),
                                const SizedBox(height: 8),
                                Text("You're all caught up.",
                                    style:
                                        Theme.of(context).textTheme.titleSmall),
                                const SizedBox(height: 4),
                                const Text(
                                  'New billing, announcement, and maintenance updates will appear here.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: kTextSecondary, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        ),
                      for (final notice in notices)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              NoticeBox(
                                icon: notice.icon,
                                bg: notice.bg,
                                fg: notice.fg,
                                title: notice.title,
                                body: notice.body,
                              ),
                              if (notice.time != null)
                                Padding(
                                  padding:
                                      const EdgeInsets.only(left: 4, top: 4),
                                  child: Text(
                                    fmtDate(notice.time!),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.black45,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FeedError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _FeedError({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: AppCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.error_outline, color: kError),
              const SizedBox(width: 10),
              Expanded(child: Text(message)),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      );
}

class _FeedLoading extends StatelessWidget {
  final String message;
  const _FeedLoading({required this.message});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: AppCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message,
                  style: const TextStyle(fontSize: 12, color: kTextSecondary)),
              const SizedBox(height: 8),
              const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
      );
}
