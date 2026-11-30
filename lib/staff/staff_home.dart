import 'dart:typed_data';
import 'dart:developer' as developer;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import '../core/models.dart';
import '../core/services/auth_service.dart';
import '../core/services/cloudinary_service.dart';
import '../core/services/db.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'staff_change_password_dialog.dart';
import 'staff_dashboard_state.dart';
import 'staff_notifications.dart';

class StaffHome extends StatefulWidget {
  final AppUser user;
  final Future<List<Maintenance>>? jobsFuture;
  final Future<Map<String, dynamic>>? profileFuture;
  final Stream<List<Announcement>>? announcementsStream;
  const StaffHome({
    super.key,
    required this.user,
    this.jobsFuture,
    this.profileFuture,
    this.announcementsStream,
  });

  @override
  State<StaffHome> createState() => _StaffHomeState();
}

class _StaffHomeState extends State<StaffHome> {
  Future<List<Maintenance>>? _assignedJobs;
  Future<Map<String, dynamic>>? _staffProfile;
  int _selectedDestination = 0;
  String _workFilter = 'All';

  @override
  void initState() {
    super.initState();
    final staffId = widget.user.staffId;
    if (staffId != null && staffId.isNotEmpty) {
      _assignedJobs = widget.jobsFuture ?? Db.myAssignedMaintenance();
      _staffProfile = widget.profileFuture ?? Db.myStaffProfile();
    }
  }

  void _retryAssignments() {
    final staffId = widget.user.staffId;
    if (staffId == null || staffId.isEmpty) return;
    setState(() => _assignedJobs = widget.jobsFuture ?? Db.myAssignedMaintenance());
  }

  void _retryProfile() => setState(
      () => _staffProfile = widget.profileFuture ?? Db.myStaffProfile());

  void _openMyWork([String filter = 'All']) {
    setState(() {
      _workFilter = filter;
      _selectedDestination = 1;
    });
  }

  Future<void> _confirmSignOut() async {
    final shouldSignOut = await confirmDialog(
      context,
      title: 'Sign out?',
      message: 'You will need to sign in again.',
      yes: 'Sign out',
    );
    if (shouldSignOut) await AuthService.signOut();
  }

  Widget _selectedPage() => switch (_selectedDestination) {
        0 => _StaffOverview(
            name: widget.user.firstName,
            stream: _assignedJobs!,
            onRetry: _retryAssignments,
            onViewWork: () => _openMyWork('All'),
            onSelectFilter: _openMyWork,
            announcementsStream: widget.announcementsStream,
          ),
        1 => _AssignedWorkPage(
            stream: _assignedJobs!,
            filter: _workFilter,
            onFilterChanged: (filter) => setState(() => _workFilter = filter),
            onRetry: _retryAssignments,
          ),
        2 => _StaffAnnouncements(stream: widget.announcementsStream),
        _ => _StaffProfilePage(
            profile: _staffProfile!,
            onRetry: _retryProfile,
            onSignOut: _confirmSignOut),
      };

  @override
  Widget build(BuildContext context) {
    final staffId = widget.user.staffId;
    if (staffId == null || staffId.isEmpty) {
      return const Scaffold(
          body: Center(
              child: Text(
                  'Staff account is not linked. Contact the dorm administrator.')));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DormEaseBrand(iconSize: 30),
            SizedBox(width: 10),
            _StaffBadge(),
          ],
        ),
        actions: [
          _StaffNotificationBell(
            uid: widget.user.uid,
            jobsFuture: _assignedJobs,
            announcementsStream: widget.announcementsStream,
            onOpen: () {
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => StaffNotificationsScreen(
                    uid: widget.user.uid,
                    jobsFuture: _assignedJobs,
                    onRetryJobs: _retryAssignments,
                    announcementsStream: widget.announcementsStream,
                    onNavigateTab: (tab) {
                      if (mounted) {
                        setState(() => _selectedDestination = tab);
                      }
                    },
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: _selectedPage(),
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedDestination,
        onDestinationSelected: (index) =>
            setState(() => _selectedDestination = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(DormEaseIcons.dashboard),
            selectedIcon: Icon(DormEaseIcons.dashboard),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(DormEaseIcons.maintenance),
            selectedIcon: Icon(DormEaseIcons.maintenance),
            label: 'My Work',
          ),
          NavigationDestination(
            icon: Icon(DormEaseIcons.announcements),
            selectedIcon: Icon(DormEaseIcons.announcements),
            label: 'Updates',
          ),
          NavigationDestination(
            icon: Icon(DormEaseIcons.profile),
            selectedIcon: Icon(DormEaseIcons.profile),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class _StaffOverview extends StatelessWidget {
  final String name;
  final Future<List<Maintenance>> stream;
  final VoidCallback onRetry, onViewWork;
  final ValueChanged<String> onSelectFilter;
  final Stream<List<Announcement>>? announcementsStream;
  const _StaffOverview({
    required this.name,
    required this.stream,
    required this.onRetry,
    required this.onViewWork,
    required this.onSelectFilter,
    this.announcementsStream,
  });

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.only(bottom: 20),
        children: [
          _WelcomeCard(name: name),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
            child: Row(children: [
              Expanded(
                child: Text('Your work at a glance',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: kMaroonDark,
                          fontWeight: FontWeight.w700,
                        )),
              ),
              IconButton(
                tooltip: 'Refresh assignments',
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
              ),
            ]),
          ),
          FutureBuilder<List<Maintenance>>(
            future: stream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                _logAssignmentLoadFailure(snapshot.error!);
                return _AssignmentsErrorCard(
                  message: staffAssignmentsErrorMessage(snapshot.error!),
                  onRetry: onRetry,
                );
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final jobs = snapshot.data!;
              final open = jobs
                  .where((job) => staffMaintenanceGroup(job.status) == 'To start')
                  .length;
              final progress = jobs
                  .where(
                      (job) => staffMaintenanceGroup(job.status) == 'In progress')
                  .length;
              final review = jobs
                  .where(
                      (job) => staffMaintenanceGroup(job.status) == 'For review')
                  .length;
              final completed = jobs
                  .where(
                      (job) => staffMaintenanceGroup(job.status) == 'Completed')
                  .length;
              final activeCount =
                  jobs.where((job) => job.status != 'resolved').length;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [
                  LayoutBuilder(builder: (context, constraints) {
                    const gap = 8.0;
                    final columns = constraints.maxWidth < 600 ? 2 : 4;
                    final cardWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        SizedBox(
                          width: cardWidth,
                          child: _MetricCard(
                            label: 'Open',
                            value: open,
                            icon: Icons.assignment_outlined,
                            accent: const Color(0xFF9B4962),
                            onTap: () => onSelectFilter('To start'),
                          ),
                        ),
                        SizedBox(
                          width: cardWidth,
                          child: _MetricCard(
                            label: 'In progress',
                            value: progress,
                            icon: Icons.handyman_outlined,
                            accent: const Color(0xFFD97706),
                            onTap: () => onSelectFilter('In progress'),
                          ),
                        ),
                        SizedBox(
                          width: cardWidth,
                          child: _MetricCard(
                            label: 'For review',
                            value: review,
                            icon: Icons.fact_check_outlined,
                            accent: const Color(0xFF0284C7),
                            onTap: () => onSelectFilter('For review'),
                          ),
                        ),
                        SizedBox(
                          width: cardWidth,
                          child: _MetricCard(
                            label: 'Completed',
                            value: completed,
                            icon: Icons.check_circle_outline,
                            accent: const Color(0xFF059669),
                            onTap: () => onSelectFilter('Completed'),
                          ),
                        ),
                      ],
                    );
                  }),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: onViewWork,
                      icon: const Icon(Icons.arrow_forward),
                      label: const Text('View assigned maintenance'),
                    ),
                  ),
                  if (activeCount == 0)
                    const _AssignmentsEmptyState(compact: true),
                ]),
              );
            },
          ),
          const SizedBox(height: 12),
          _StaffAnnouncements(limit: 1, stream: announcementsStream),
        ],
      );
}

class _MetricCard extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(
            children: [
              Icon(icon, size: 19, color: accent),
              const Spacer(),
              Icon(Icons.chevron_right_rounded,
                  size: 16, color: accent.withValues(alpha: .75)),
            ],
          ),
          const SizedBox(height: 7),
          Text('$value',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: kMaroonDark,
                    fontWeight: FontWeight.w700,
                  )),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.black54,
                    fontWeight: FontWeight.w600,
                  )),
        ]),
      );
}

class _AssignedWorkPage extends StatelessWidget {
  final Future<List<Maintenance>> stream;
  final String filter;
  final ValueChanged<String> onFilterChanged;
  final VoidCallback onRetry;
  const _AssignedWorkPage({
    required this.stream,
    required this.filter,
    required this.onFilterChanged,
    required this.onRetry,
  });

  bool _matches(Maintenance job) =>
      filter == 'All' || staffMaintenanceGroup(job.status) == filter;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Maintenance>>(
        future: stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            _logAssignmentLoadFailure(snapshot.error!);
            return _AssignmentsErrorCard(
              message: staffAssignmentsErrorMessage(snapshot.error!),
              onRetry: onRetry,
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final allJobs = snapshot.data!;
          final jobs = allJobs.where(_matches).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              Text('My Maintenance',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: kMaroonDark,
                        fontWeight: FontWeight.w700,
                      )),
              const SizedBox(height: 4),
              Text(
                '${allJobs.length} assigned ${allJobs.length == 1 ? 'task' : 'tasks'}',
                style: const TextStyle(color: Colors.black54),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh assignments'),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    'All',
                    'To start',
                    'In progress',
                    'For review',
                    'Completed',
                  ])
                    ChoiceChip(
                      label: Text(option),
                      selected: filter == option,
                      onSelected: (_) => onFilterChanged(option),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (jobs.isEmpty)
                _AssignmentsEmptyState(
                  compact: true,
                  message: allJobs.isEmpty
                      ? 'No maintenance tasks have been assigned to you yet. '
                          'New assignments will appear here.'
                      : 'There are no tasks in this section.',
                )
              else
                for (final job in jobs) ...[
                  _JobCard(
                    key: ValueKey(job.id),
                    job: job,
                    onRefresh: onRetry,
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          );
        },
      );
}

void _logAssignmentLoadFailure(Object error) {
  if (error is FirebaseFunctionsException) {
    developer.log(
      'Assigned maintenance request failed (${error.code}).',
      name: 'DormEase.Staff.Assignments',
    );
  } else if (error is FirebaseException) {
    developer.log(
      'Assigned maintenance request failed (${error.code}).',
      name: 'DormEase.Staff.Assignments',
    );
  } else {
    developer.log(
      'Assigned maintenance request failed (${error.runtimeType}).',
      name: 'DormEase.Staff.Assignments',
    );
  }
}

class _StaffProfilePage extends StatelessWidget {
  final Future<Map<String, dynamic>> profile;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;
  const _StaffProfilePage({
    required this.profile,
    required this.onRetry,
    required this.onSignOut,
  });

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
        future: profile,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _AssignmentsErrorCard(
              title: 'Unable to Load Your Profile',
              message: 'Your Staff profile could not be refreshed.',
              onRetry: onRetry,
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data!;
          final name = _profileValue(data['fullName'], fallback: 'Staff');
          final position = data['position'] as String? ?? '';
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('My Profile',
                      style:
                          Theme.of(context).textTheme.headlineSmall?.copyWith(
                                color: kMaroonDark,
                                fontWeight: FontWeight.w700,
                              )),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(children: [
                        CircleAvatar(
                          radius: 32,
                          backgroundColor: const Color(0xFFF4E8EC),
                          child: Text(_initials(name),
                              style: const TextStyle(
                                  color: kMaroon, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(height: 10),
                        Text(name,
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                )),
                        if (position.isNotEmpty) ...[
                          Text(position),
                          const SizedBox(height: 4),
                          Text(staffPositionDescription(position),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ]),
                    ),
                  ),
                  Card(
                    child: Column(children: [
                      _ProfileRow(
                        'Staff ID',
                        _profileValue(data['staffId']),
                        Icons.badge_outlined,
                      ),
                      _ProfileRow(
                        'Email',
                        _profileValue(data['email']),
                        Icons.email_outlined,
                      ),
                      _ProfileRow(
                        'Contact number',
                        _profileValue(data['phone']),
                        Icons.phone_outlined,
                      ),
                      _ProfileRow(
                        'Account status',
                        _profileValue(data['status'], fallback: 'unknown')
                            .replaceAll('_', ' ')
                            .toUpperCase(),
                        Icons.verified_user_outlined,
                        isLast: true,
                      ),
                    ]),
                  ),
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      'Profile details are managed by the dorm administration. '
                      'Contact an administrator to request a change.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh profile'),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFFECE6E8)),
                    ),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF4E8EC),
                        child: Icon(Icons.lock_outline, color: kMaroon),
                      ),
                      title: const Text('Change password',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Update your Staff account password'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (_) => const StaffChangePasswordDialog(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFFECE6E8)),
                    ),
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFF4E8EC),
                        child: Icon(Icons.logout_rounded, color: kMaroon),
                      ),
                      title: const Text('Sign out',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: const Text('Sign out of your Staff account'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: onSignOut,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
}

String _initials(String value) {
  final parts =
      value.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
  final result = parts.take(2).map((part) => part[0].toUpperCase()).join();
  return result.isEmpty ? 'S' : result;
}

String _profileValue(Object? value, {String fallback = '—'}) =>
    value is String && value.trim().isNotEmpty ? value.trim() : fallback;

class _ProfileRow extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final bool isLast;
  const _ProfileRow(this.label, this.value, this.icon, {this.isLast = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              Icon(icon, color: kMaroon),
              const SizedBox(width: 12),
              Expanded(child: Text(label)),
              Flexible(
                child: Text(value,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
          if (!isLast) const Divider(height: 1),
        ]),
      );
}

class _WelcomeCard extends StatelessWidget {
  final String name;
  const _WelcomeCard({required this.name});

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 18
            ? 'Good afternoon'
            : 'Good evening';
    final displayName = name.trim().isEmpty ? 'Staff' : name.trim();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          colors: [kMaroon, kMaroonDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(children: [
        const CircleAvatar(
          radius: 25,
          backgroundColor: Colors.white24,
          child: Icon(Icons.handyman_outlined, color: Colors.white),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$greeting, $displayName',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      )),
              const SizedBox(height: 4),
              const Text("Here's your maintenance overview.",
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
            ],
          ),
        ),
      ]),
    );
  }
}

class _AssignmentsEmptyState extends StatelessWidget {
  final bool compact;
  final String message;
  const _AssignmentsEmptyState({
    this.compact = false,
    this.message =
        'No maintenance tasks have been assigned to you yet. New assignments will appear here.',
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: EdgeInsets.all(compact ? 8 : 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AppCard(
              padding: EdgeInsets.all(compact ? 16 : 24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (!compact)
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Color(0xFFF4E8EC),
                    child: Icon(Icons.task_alt, color: kMaroon, size: 30),
                  ),
                if (!compact) const SizedBox(height: 14),
                Text("You're all caught up!",
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        )),
                const SizedBox(height: 6),
                Text(message, textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      );
}

class _AssignmentsErrorCard extends StatelessWidget {
  final String message;
  final String title;
  final VoidCallback onRetry;
  const _AssignmentsErrorCard({
    required this.message,
    required this.onRetry,
    this.title = 'Unable to Load Your Assignments',
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AppCard(
              padding: const EdgeInsets.all(22),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.cloud_off_outlined,
                    color: Theme.of(context).colorScheme.error, size: 34),
                const SizedBox(height: 12),
                Text(title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        )),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ]),
            ),
          ),
        ),
      );
}

class _StaffAnnouncements extends StatefulWidget {
  final int? limit;
  final Stream<List<Announcement>>? stream;
  const _StaffAnnouncements({this.limit, this.stream});

  @override
  State<_StaffAnnouncements> createState() => _StaffAnnouncementsState();
}

class _StaffAnnouncementsState extends State<_StaffAnnouncements> {
  late Stream<List<Announcement>> _announcements;

  @override
  void initState() {
    super.initState();
    _announcements = widget.stream ?? Db.publicAnnouncements();
  }

  void _retry() =>
      setState(() => _announcements = widget.stream ?? Db.publicAnnouncements());

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Announcement>>(
        stream: _announcements,
        builder: (context, snapshot) {
          if (snapshot.hasError && widget.limit != null) {
            return _AnnouncementPanel(
              title: 'Latest announcement',
              child: Row(children: [
                const Expanded(child: Text('Announcements could not load.')),
                TextButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ]),
            );
          }
          if (snapshot.hasError) {
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('Dorm Announcements',
                  style: Theme.of(context).textTheme.headlineSmall),
              _AnnouncementPanel(
                title: 'Unable to load announcements',
                child: Row(children: [
                  const Expanded(
                      child: Text('The live updates are unavailable.')),
                  TextButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry')),
                ]),
              ),
            ]);
          }
          if (!snapshot.hasData) {
            return widget.limit != null
                ? const _AnnouncementPanel(
                    title: 'Latest announcement',
                    child: LinearProgressIndicator(),
                  )
                : const Center(child: CircularProgressIndicator());
          }
          final allAnnouncements = snapshot.data!;
          if (allAnnouncements.isEmpty) {
            final empty = _AnnouncementPanel(
              title: widget.limit == null
                  ? 'Dorm announcements'
                  : 'Latest announcement',
              child: const Text('No announcements right now.'),
            );
            return widget.limit != null
                ? empty
                : ListView(padding: const EdgeInsets.all(16), children: [
                    Text('Dorm Announcements',
                        style: Theme.of(context).textTheme.headlineSmall),
                    empty,
                  ]);
          }
          final announcements = widget.limit == null
              ? allAnnouncements
              : allAnnouncements.take(widget.limit!).toList();
          final cards = [
            for (final announcement in announcements)
              _AnnouncementCard(announcement: announcement),
          ];
          if (widget.limit != null) {
            return _AnnouncementPanel(
              title: 'Latest announcement',
              child: cards.first,
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Text('Dorm Announcements',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: kMaroonDark,
                        fontWeight: FontWeight.w700,
                      )),
              const SizedBox(height: 12),
              ...cards,
            ],
          );
        },
      );
}

class _AnnouncementCard extends StatelessWidget {
  final Announcement announcement;
  const _AnnouncementCard({required this.announcement});

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFECE6E8)),
        ),
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (announcement.imageUrl != null) ...[
                AspectRatio(
                  aspectRatio: 16 / 8,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      announcement.imageUrl!,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: const Color(0xFFF4E8EC),
                        alignment: Alignment.center,
                        child: const Icon(Icons.image_not_supported_outlined,
                            color: kMaroon),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Row(children: [
                const Icon(DormEaseIcons.announcements, color: kMaroon),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(announcement.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          )),
                ),
              ]),
              const SizedBox(height: 7),
              Text(announcement.message,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(height: 1.45)),
              if (announcement.postedAt != null) ...[
                const SizedBox(height: 8),
                Text(DateFormat('MMM d, y').format(announcement.postedAt!),
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
      );
}

class _AnnouncementPanel extends StatelessWidget {
  final String title;
  final Widget child;
  const _AnnouncementPanel({required this.title, required this.child});

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(DormEaseIcons.announcements, color: kMaroon),
                const SizedBox(width: 8),
                Text(title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        )),
              ]),
              const SizedBox(height: 8),
              child,
            ],
          ),
        ),
      );
}

class _JobCard extends StatefulWidget {
  final Maintenance job;
  final VoidCallback onRefresh;
  const _JobCard({super.key, required this.job, required this.onRefresh});

  @override
  State<_JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<_JobCard> {
  bool _busy = false;
  bool _uploadingEvidence = false;
  _CompletionForm? _completionDraft;
  String? _completionPhotoUrl;

  Maintenance get job => widget.job;

  Future<void> _run(Future<void> Function() action, String success) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        _message(success);
        widget.onRefresh();
      }
    } catch (error) {
      if (mounted) {
        _message(_friendlyActionError(error), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyActionError(Object error) {
    if (error is FirebaseFunctionsException) {
      return switch (error.code) {
        'permission-denied' => 'You are not authorized to update this job.',
        'not-found' => 'This job is no longer available. Refresh your list.',
        'failed-precondition' =>
          'This job has changed and can no longer be updated in this state. Refresh your list.',
        'unavailable' ||
        'deadline-exceeded' =>
          'The service is temporarily unavailable. Check your connection and try again.',
        _ => 'Could not update this job. Check your connection and try again.',
      };
    }
    return 'Could not update this job. Check your connection and try again.';
  }

  void _message(String value, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(value),
      backgroundColor: error ? Colors.red.shade700 : null,
    ));
  }

  Future<void> _start() => _run(
        () => Db.startAssignedMaintenance(job.id),
        'Work marked In Progress.',
      );

  Future<void> _submit() async {
    if (_busy) return;
    final form = await showDialog<_CompletionForm>(
      context: context,
      builder: (_) => _CompletionDialog(initialForm: _completionDraft),
    );
    if (form == null) return;
    final samePhoto = identical(form.bytes, _completionDraft?.bytes);
    setState(() {
      _completionDraft = form;
      if (!samePhoto) _completionPhotoUrl = null;
      _uploadingEvidence = _completionPhotoUrl == null;
    });
    await _run(() async {
      final cachedPhotoUrl = _completionPhotoUrl;
      final photoUrl = cachedPhotoUrl ??
          await CloudinaryService.uploadImage(
            form.bytes,
            folder: 'dormease/maintenance/completion',
            filename: form.filename,
          );
      if (cachedPhotoUrl == null && mounted) {
        setState(() => _completionPhotoUrl = photoUrl);
      }
      await Db.submitMaintenanceCompletion(
        jobId: job.id,
        notes: form.notes,
        photoUrl: photoUrl,
      );
      if (mounted) {
        setState(() {
          _completionDraft = null;
          _completionPhotoUrl = null;
          _uploadingEvidence = false;
        });
      }
    }, 'Work submitted to Admin for verification.');
    if (mounted) setState(() => _uploadingEvidence = false);
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(DormEaseIcons.maintenance),
        title: Text(job.ticket,
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_staffRoomLabel(job.roomNumber),
                  style: const TextStyle(
                      color: Colors.black87, fontWeight: FontWeight.w600)),
              Text('· ${job.category}',
                  style: const TextStyle(color: Colors.black54)),
              _TaskStatusChip(status: job.status, label: job.statusLabel),
              if (job.priority == 'urgent')
                const Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('Urgent'),
                  backgroundColor: Color(0xFFFFE8E8),
                  side: BorderSide.none,
                  labelStyle: TextStyle(color: Color(0xFF9C2525), fontSize: 11),
                ),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(height: 1),
          const SizedBox(height: 12),
          Text('Request details',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: kMaroonDark,
                    fontWeight: FontWeight.w700,
                  )),
          const SizedBox(height: 5),
          Text(job.description,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(height: 1.45)),
          const SizedBox(height: 8),
          Wrap(spacing: 16, runSpacing: 6, children: [
            Text('Location: ${_staffRoomLabel(job.roomNumber)}'),
            if (job.tenantName.isNotEmpty)
              Text('Reported by ${job.tenantName}'),
            Text(
                'Priority: ${job.priority == 'urgent' ? 'Urgent' : 'Routine'}'),
          ]),
          if (job.createdAt != null)
            _TaskDate(label: 'Reported', date: job.createdAt!),
          if (job.assignedAt != null)
            _TaskDate(label: 'Assigned', date: job.assignedAt!),
          if (job.photoUrl != null && job.photoUrl!.isNotEmpty)
            TextButton.icon(
              onPressed: () =>
                  _showPhoto(job.photoUrl!, 'Original report photo'),
              icon: const Icon(Icons.image_outlined),
              label: const Text('View original report photo'),
            ),
          if (job.adminFeedback?.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            _TaskNotePanel(
              title: 'Admin feedback',
              message: job.adminFeedback!,
              icon: Icons.chat_bubble_outline,
              color: const Color(0xFF806027),
            ),
          ],
          if (job.status == 'pending_admin_verification') ...[
            const SizedBox(height: 8),
            Text('Completion notes',
                style: Theme.of(context).textTheme.titleSmall),
            Text(job.completionNotes ?? 'No completion notes were provided.'),
            if (job.completionPhotoUrl?.isNotEmpty == true)
              TextButton.icon(
                onPressed: () =>
                    _showPhoto(job.completionPhotoUrl!, 'Completion proof'),
                icon: const Icon(Icons.verified_outlined),
                label: const Text('View submitted proof'),
              ),
            const Text('Submitted to Admin for verification.'),
          ],
          if (_uploadingEvidence) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
            const SizedBox(height: 4),
            const Text('Uploading evidence and submitting for Admin review…'),
          ],
          if (job.status == 'assigned' || job.status == 'correction_requested')
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : _start,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start Work'),
              ),
            ),
          if (job.status == 'in_progress')
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_outlined),
                label: Text(_busy ? 'Submitting…' : 'Submit Completed Work'),
              ),
            ),
        ],
      ),
    );
  }

  void _showPhoto(String url, String title) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 520),
          child: Image.network(url,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  const Text('Photo could not be loaded.')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'))
        ],
      ),
    );
  }
}

String _staffRoomLabel(String value) {
  final room = value.trim();
  if (room.isEmpty) return 'Location unavailable';
  return room.toLowerCase().startsWith('room') ? room : 'Room $room';
}

class _TaskStatusChip extends StatelessWidget {
  final String status, label;
  const _TaskStatusChip({required this.status, required this.label});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'in_progress' => const Color(0xFF98631D),
      'pending_admin_verification' => const Color(0xFF286B82),
      'resolved' => const Color(0xFF3B7657),
      'correction_requested' => const Color(0xFF9B4962),
      _ => kMaroon,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    );
  }
}

class _TaskNotePanel extends StatelessWidget {
  final String title, message;
  final IconData icon;
  final Color color;
  const _TaskNotePanel({
    required this.title,
    required this.message,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: .18)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 7),
            Text(title,
                style: TextStyle(color: color, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          Text(message, style: const TextStyle(height: 1.4)),
        ]),
      );
}

class _TaskDate extends StatelessWidget {
  final String label;
  final DateTime date;
  const _TaskDate({required this.label, required this.date});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          const Icon(Icons.schedule_outlined, size: 16, color: Colors.black54),
          const SizedBox(width: 6),
          Text('$label ${_dateValue(date)}',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
}

String _dateValue(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

class _CompletionForm {
  final String notes, filename;
  final Uint8List bytes;
  const _CompletionForm(this.notes, this.filename, this.bytes);
}

class _CompletionDialog extends StatefulWidget {
  final _CompletionForm? initialForm;
  const _CompletionDialog({this.initialForm});

  @override
  State<_CompletionDialog> createState() => _CompletionDialogState();
}

class _CompletionDialogState extends State<_CompletionDialog> {
  late final TextEditingController _notes;
  Uint8List? _photo;
  String? _filename;
  bool _busy = false;
  bool _picking = false;
  String? _pickerError;

  @override
  void initState() {
    super.initState();
    _notes = TextEditingController(text: widget.initialForm?.notes ?? '');
    _photo = widget.initialForm?.bytes;
    _filename = widget.initialForm?.filename;
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    if (_picking || _busy) return;
    setState(() {
      _picking = true;
      _pickerError = null;
    });
    try {
      final source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (context) => SafeArea(
          child: Wrap(children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ]),
        ),
      );
      if (source == null) return;
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _photo = bytes;
        _filename = picked.name.isEmpty ? 'maintenance-proof.jpg' : picked.name;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _pickerError =
            'Could not open that photo. Check your gallery permission and try again.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _submit() {
    if (_notes.text.trim().isEmpty || _photo == null) return;
    setState(() => _busy = true);
    Navigator.pop(
        context, _CompletionForm(_notes.text.trim(), _filename!, _photo!));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Submit completed work'),
        scrollable: true,
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _notes,
              onChanged: (_) => setState(() {}),
              minLines: 3,
              maxLines: 5,
              maxLength: 3000,
              decoration: const InputDecoration(
                labelText: 'Completion notes',
                hintText: 'Describe the repair completed',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Use repair photos only. The current image service does not make '
              'evidence links private; avoid faces, IDs, or personal belongings.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _picking || _busy ? null : _pickPhoto,
              icon: _picking
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_a_photo_outlined),
              label: Text(_picking
                  ? 'Opening photos…'
                  : _photo == null
                      ? 'Add required proof photo'
                      : 'Proof photo selected'),
            ),
            if (_photo != null)
              TextButton.icon(
                onPressed: _busy || _picking
                    ? null
                    : () => setState(() {
                          _photo = null;
                          _filename = null;
                        }),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove photo'),
              ),
            if (_pickerError != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _pickerError!,
                  style: TextStyle(color: Colors.red.shade700, fontSize: 12),
                ),
              ),
            ],
            if (_photo != null) ...[
              const SizedBox(height: 8),
              Image.memory(_photo!, height: 120, fit: BoxFit.cover),
            ],
            if (_notes.text.trim().isEmpty || _photo == null)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('Notes and one proof photo are required.',
                    style: TextStyle(fontSize: 12)),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: !_busy &&
                    !_picking &&
                    _notes.text.trim().isNotEmpty &&
                    _photo != null
                ? _submit
                : null,
            child: const Text('Submit to Admin'),
          ),
        ],
      );
}

class _StaffNotificationBell extends StatelessWidget {
  final String uid;
  final Future<List<Maintenance>>? jobsFuture;
  final Stream<List<Announcement>>? announcementsStream;
  final VoidCallback onOpen;

  const _StaffNotificationBell({
    required this.uid,
    required this.jobsFuture,
    this.announcementsStream,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final readStore = StaffNotificationReadStore.forUser(uid);
    return FutureBuilder<List<Maintenance>>(
      future: jobsFuture,
      builder: (context, jSnap) {
        return StreamBuilder<List<Announcement>>(
          stream: announcementsStream ?? Db.publicAnnouncements(),
          builder: (context, aSnap) {
            final notices = buildStaffNotifications(
              jobs: jSnap.data,
              announcements: aSnap.data,
            );
            return AnimatedBuilder(
              animation: readStore,
              builder: (context, _) {
                final unread = readStore.unreadCount(notices);
                return IconButton(
                  tooltip: 'Notifications',
                  onPressed: onOpen,
                  icon: Badge(
                    isLabelVisible: unread > 0,
                    label: Text(unread > 9 ? '9+' : '$unread'),
                    child: const Icon(DormEaseIcons.notifications),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }
}


/// Small "Staff" label badge shown next to the DormEase brand in the AppBar.
class _StaffBadge extends StatelessWidget {
  const _StaffBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFFFCDD2)),
      ),
      child: const Text(
        'Staff',
        style: TextStyle(
          color: kMaroon,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}
