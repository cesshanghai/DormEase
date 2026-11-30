import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'notices.dart';

class NotificationsScreen extends StatefulWidget {
  final AppUser user;
  final String? currentRoomNumber;
  final ValueChanged<int>? onNavigateTab;
  final Stream<List<Bill>>? billsStream;
  final Stream<List<Announcement>>? announcementsStream;
  final Stream<List<Maintenance>>? maintenanceStream;

  const NotificationsScreen({
    super.key,
    required this.user,
    this.currentRoomNumber,
    this.onNavigateTab,
    this.billsStream,
    this.announcementsStream,
    this.maintenanceStream,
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
    final readStore = TenantNotificationReadStore.forUser(widget.user.uid);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: StreamBuilder<List<Bill>>(
        key: ValueKey('tenant-bills-$generation'),
        stream: widget.billsStream ?? Db.tenantBills(widget.user.uid),
        builder: (context, bSnap) => StreamBuilder<List<Announcement>>(
          key: ValueKey('tenant-announcements-$generation'),
          stream: widget.announcementsStream ?? Db.announcements(),
          builder: (context, aSnap) => StreamBuilder<List<Maintenance>>(
            key: ValueKey('tenant-maintenance-$generation'),
            stream:
                widget.maintenanceStream ?? Db.tenantMaintenance(widget.user.uid),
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
              return AnimatedBuilder(
                animation: readStore,
                builder: (context, _) {
                  final unread = readStore.unreadCount(notices);
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (notices.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Row(
                                children: [
                                  Text(
                                    unread > 0
                                        ? '$unread unread'
                                        : 'All notifications read',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: kTextSecondary,
                                    ),
                                  ),
                                  const Spacer(),
                                  if (unread > 0)
                                    TextButton.icon(
                                      onPressed: () => readStore.markAllRead(
                                          notices.map((n) => n.id)),
                                      icon: const Icon(Icons.done_all, size: 16),
                                      label: const Text('Mark all as read'),
                                    ),
                                ],
                              ),
                            ),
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
                        _TenantNoticeTile(
                          notice: notice,
                          isRead: readStore.isRead(notice.id),
                          onTap: () {
                            readStore.markRead(notice.id);
                            final tab = notice.destinationTab;
                            if (tab != null && widget.onNavigateTab != null) {
                              Navigator.pop(context);
                              widget.onNavigateTab!(tab);
                            }
                          },
                        ),
                    ],
                  ),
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
}

class _TenantNoticeTile extends StatelessWidget {
  final Notice notice;
  final bool isRead;
  final VoidCallback onTap;

  const _TenantNoticeTile({
    required this.notice,
    required this.isRead,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isRead ? Colors.white : const Color(0xFFFFF8F9),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isRead ? kBorder : const Color(0xFFF3D0D8),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: notice.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(notice.icon, color: notice.fg, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        notice.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              isRead ? FontWeight.w500 : FontWeight.w700,
                          color: isRead ? Colors.black87 : kTextPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        notice.body,
                        style: const TextStyle(
                          fontSize: 13,
                          color: kTextSecondary,
                          height: 1.35,
                        ),
                      ),
                      if (notice.time != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          fmtDate(notice.time!),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black45,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!isRead)
                  Container(
                    margin: const EdgeInsets.only(top: 6, left: 8),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: kMaroon,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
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
