import 'models.dart';

class DashboardMaintenanceSummary {
  final int awaitingAction;
  final int inProgress;
  final int urgentOpen;

  const DashboardMaintenanceSummary({
    required this.awaitingAction,
    required this.inProgress,
    required this.urgentOpen,
  });

  int get open => awaitingAction + inProgress;

  factory DashboardMaintenanceSummary.fromJobs(Iterable<Maintenance> jobs) {
    final all = jobs.toList();
    final awaitingAction = all
        .where((job) => job.status != 'in_progress' && job.status != 'resolved')
        .length;
    final inProgress = all.where((job) => job.status == 'in_progress').length;
    final urgentOpen = all
        .where((job) => job.priority == 'urgent' && job.status != 'resolved')
        .length;
    return DashboardMaintenanceSummary(
      awaitingAction: awaitingAction,
      inProgress: inProgress,
      urgentOpen: urgentOpen,
    );
  }
}

({String title, String badge}) dashboardMaintenanceActivityLabels(
        String status, String priority) =>
    switch (status) {
      'resolved' => (title: 'Maintenance Resolved', badge: 'Resolved'),
      'in_progress' => (title: 'Maintenance In Progress', badge: 'In Progress'),
      'assigned' => (title: 'Maintenance Assigned', badge: 'Assigned'),
      'pending_admin_verification' => (
          title: 'Completion Awaiting Review',
          badge: 'Needs Review'
        ),
      'correction_requested' => (
          title: 'Correction Requested',
          badge: 'Correction Requested'
        ),
      _ => (
          title: 'New Maintenance Request',
          badge: priority == 'urgent' ? 'Urgent Repair' : 'Pending'
        ),
    };

bool isDashboardCheckIn(Tenant tenant, DateTime now) =>
    tenant.status == 'active' &&
    tenant.moveInDate != null &&
    !tenant.moveInDate!.isAfter(now) &&
    (tenant.roomNumber ?? '').isNotEmpty;

String roomBedOccupancyLabel(int occupiedBeds, int capacity) {
  if (capacity < 1 || occupiedBeds < 0) return 'Needs review';
  if (occupiedBeds == 0) return 'Vacant';
  return occupiedBeds >= capacity ? 'Fully occupied' : 'Partially occupied';
}
