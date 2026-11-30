import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

enum StaffNoticeType {
  assignment,
  correction,
  verification,
  resolved,
  announcement,
}

class StaffNotice {
  final String id;
  final StaffNoticeType type;
  final String title;
  final String body;
  final DateTime? time;
  final int destinationTab; // 1 = My Work, 2 = Updates

  const StaffNotice({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.time,
    required this.destinationTab,
  });
}

String _staffRoomLabel(String rawRoom) {
  final room = rawRoom.trim();
  if (room.isEmpty) return 'Room —';
  final match = RegExp(r'^room\s*(.*)$', caseSensitive: false).firstMatch(room);
  if (match == null) return 'Room $room';
  final suffix = match.group(1)!.trim();
  return suffix.isEmpty ? 'Room —' : 'Room $suffix';
}

/// Builds deduplicated, newest-first notifications for a Staff member from
/// their assigned maintenance jobs and public dorm announcements.
List<StaffNotice> buildStaffNotifications({
  List<Maintenance>? jobs,
  List<Announcement>? announcements,
}) {
  final out = <StaffNotice>[];
  final seenIds = <String>{};

  void addNotice(StaffNotice notice) {
    if (seenIds.add(notice.id)) {
      out.add(notice);
    }
  }

  for (final job in jobs ?? const <Maintenance>[]) {
    final room = _staffRoomLabel(job.roomNumber);
    final summary =
        job.description.trim().isEmpty ? job.category : job.description.trim();
    final shortSummary =
        summary.length > 72 ? '${summary.substring(0, 72)}…' : summary;
    final (type, title, body, time) = switch (job.status) {
      'assigned' => (
          StaffNoticeType.assignment,
          'New work assigned · $room',
          '${job.category}: $shortSummary',
          job.assignedAt ?? job.createdAt,
        ),
      'correction_requested' => (
          StaffNoticeType.correction,
          'Correction requested · $room',
          job.adminFeedback?.trim().isNotEmpty == true
              ? job.adminFeedback!.trim()
              : 'Admin requested a follow-up on ${job.category}.',
          job.reviewedAt ?? job.createdAt,
        ),
      'in_progress' => (
          StaffNoticeType.assignment,
          'Work in progress · $room',
          '${job.category}: $shortSummary',
          job.workStartedAt ?? job.assignedAt ?? job.createdAt,
        ),
      'pending_admin_verification' => (
          StaffNoticeType.verification,
          'Submitted for admin review · $room',
          '${job.category} completion is awaiting admin verification.',
          job.completionSubmittedAt ?? job.createdAt,
        ),
      'resolved' => (
          StaffNoticeType.resolved,
          'Work verified & resolved · $room',
          '${job.category} request was marked resolved.',
          job.resolvedAt ?? job.reviewedAt ?? job.createdAt,
        ),
      _ => (null, null, null, null),
    };
    if (type == null || title == null || body == null) continue;
    final stamp = time?.millisecondsSinceEpoch ?? 0;
    addNotice(StaffNotice(
      id: 'staff-job-${job.id}-${job.status}-$stamp',
      type: type,
      title: title,
      body: body,
      time: time,
      destinationTab: 1,
    ));
  }

  for (final announcement
      in (announcements ?? const <Announcement>[]).take(10)) {
    if (announcement.audience != 'public') continue;
    addNotice(StaffNotice(
      id: 'staff-announcement-${announcement.id}',
      type: StaffNoticeType.announcement,
      title: announcement.title,
      body: announcement.message,
      time: announcement.postedAt,
      destinationTab: 2,
    ));
  }

  out.sort(
      (a, b) => (b.time ?? DateTime(2000)).compareTo(a.time ?? DateTime(2000)));
  return out;
}

/// Session-scoped read-state store keyed by user UID so read state persists
/// across screen navigations without leaking between accounts.
class StaffNotificationReadStore extends ChangeNotifier {
  static final Map<String, StaffNotificationReadStore> _byUid = {};

  static StaffNotificationReadStore forUser(String uid) =>
      _byUid.putIfAbsent(uid, () => StaffNotificationReadStore._());

  StaffNotificationReadStore._();

  final Set<String> _readIds = <String>{};

  bool isRead(String id) => _readIds.contains(id);

  int unreadCount(List<StaffNotice> items) =>
      items.where((item) => !_readIds.contains(item.id)).length;

  void markRead(String id) {
    if (_readIds.add(id)) {
      notifyListeners();
    }
  }

  void markAllRead(Iterable<String> ids) {
    final before = _readIds.length;
    _readIds.addAll(ids);
    if (_readIds.length != before) {
      notifyListeners();
    }
  }
}

class StaffNotificationsScreen extends StatefulWidget {
  final String uid;
  final Future<List<Maintenance>>? jobsFuture;
  final VoidCallback onRetryJobs;
  final ValueChanged<int> onNavigateTab;
  final Stream<List<Announcement>>? announcementsStream;

  const StaffNotificationsScreen({
    super.key,
    required this.uid,
    required this.jobsFuture,
    required this.onRetryJobs,
    required this.onNavigateTab,
    this.announcementsStream,
  });

  @override
  State<StaffNotificationsScreen> createState() =>
      _StaffNotificationsScreenState();
}

class _StaffNotificationsScreenState extends State<StaffNotificationsScreen> {
  int _announcementGeneration = 0;

  void _retryAll() {
    widget.onRetryJobs();
    if (widget.announcementsStream == null) {
      setState(() => _announcementGeneration++);
    } else {
      setState(() {});
    }
  }

  (IconData, Color, Color) _style(StaffNoticeType type) => switch (type) {
        StaffNoticeType.assignment => (
            Icons.build_outlined,
            const Color(0xFF0284C7),
            const Color(0xFFE0F2FE),
          ),
        StaffNoticeType.correction => (
            Icons.error_outline,
            const Color(0xFFE11D48),
            const Color(0xFFFFE4E6),
          ),
        StaffNoticeType.verification => (
            Icons.hourglass_top_rounded,
            const Color(0xFFD97706),
            const Color(0xFFFEF3C7),
          ),
        StaffNoticeType.resolved => (
            Icons.check_circle_outline,
            const Color(0xFF059669),
            const Color(0xFFECFDF5),
          ),
        StaffNoticeType.announcement => (
            Icons.campaign_outlined,
            const Color(0xFF334155),
            const Color(0xFFF1F5F9),
          ),
      };

  @override
  Widget build(BuildContext context) {
    final readStore = StaffNotificationReadStore.forUser(widget.uid);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
      ),
      body: FutureBuilder<List<Maintenance>>(
        future: widget.jobsFuture,
        builder: (context, jSnap) {
          return StreamBuilder<List<Announcement>>(
            key: ValueKey('staff-announcements-$_announcementGeneration'),
            stream: widget.announcementsStream ?? Db.publicAnnouncements(),
            builder: (context, aSnap) {
              final jobsLoading =
                  widget.jobsFuture != null && !jSnap.hasData && !jSnap.hasError;
              final announcementsLoading = !aSnap.hasData && !aSnap.hasError;
              if (jobsLoading && announcementsLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              final notices = buildStaffNotifications(
                jobs: jSnap.data,
                announcements: aSnap.data,
              );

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
                          Row(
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
                          const SizedBox(height: 6),
                          if (jSnap.hasError)
                            _ErrorBanner(
                              message:
                                  'Assigned work updates could not be loaded.',
                              onRetry: _retryAll,
                            ),
                          if (aSnap.hasError)
                            _ErrorBanner(
                              message: 'Public announcements could not be loaded.',
                              onRetry: _retryAll,
                            ),
                          if (notices.isEmpty &&
                              !jobsLoading &&
                              !announcementsLoading)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: AppCard(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.notifications_none_rounded,
                                      color: kMaroon,
                                      size: 28,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      "You're all caught up.",
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'Assigned work updates and dorm announcements will appear here.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: kTextSecondary,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          for (final notice in notices)
                            _StaffNoticeCard(
                              notice: notice,
                              isRead: readStore.isRead(notice.id),
                              style: _style(notice.type),
                              onTap: () {
                                readStore.markRead(notice.id);
                                Navigator.pop(context);
                                widget.onNavigateTab(notice.destinationTab);
                              },
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class _StaffNoticeCard extends StatelessWidget {
  final StaffNotice notice;
  final bool isRead;
  final (IconData, Color, Color) style;
  final VoidCallback onTap;

  const _StaffNoticeCard({
    required this.notice,
    required this.isRead,
    required this.style,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, fg, bg) = style;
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
                    color: bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: fg, size: 19),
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
                          DateFormat('MMM d, yyyy · h:mm a')
                              .format(notice.time!.toLocal()),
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

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorBanner({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFFC2410C)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(fontSize: 13, color: Color(0xFF9A3412)),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}
