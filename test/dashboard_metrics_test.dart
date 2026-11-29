import 'package:dormease/core/dashboard_metrics.dart';
import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Maintenance job(String status, {String priority = 'routine'}) => Maintenance(
      id: 'job-$status-$priority',
      tenantId: 'tenant',
      tenantName: 'Tenant',
      roomNumber: 'QA-1',
      category: 'Plumbing',
      description: 'Synthetic maintenance task',
      status: status,
      priority: priority,
    );

Tenant tenant(String status,
        {DateTime? moveInDate, String? roomNumber = 'QA-1'}) =>
    Tenant(
      id: 'tenant-$status',
      fullName: 'Synthetic Tenant',
      username: 'tenant@example.test',
      status: status,
      moveInDate: moveInDate,
      roomNumber: roomNumber,
    );

void main() {
  test('maintenance summary distinguishes urgency from open status', () {
    final summary = DashboardMaintenanceSummary.fromJobs([
      job('pending'),
      job('assigned'),
      job('pending_admin_verification'),
      job('correction_requested'),
      job('in_progress', priority: 'urgent'),
      job('resolved', priority: 'urgent'),
    ]);

    expect(summary.awaitingAction, 4);
    expect(summary.inProgress, 1);
    expect(summary.open, 5);
    expect(summary.urgentOpen, 1);
  });

  test('maintenance activity labels reflect assignment and review states', () {
    expect(dashboardMaintenanceActivityLabels('assigned', 'routine').badge,
        'Assigned');
    expect(
        dashboardMaintenanceActivityLabels(
                'pending_admin_verification', 'routine')
            .title,
        'Completion Awaiting Review');
    expect(
        dashboardMaintenanceActivityLabels('correction_requested', 'routine')
            .badge,
        'Correction Requested');
  });

  test('room status distinguishes partial and full bed occupancy', () {
    expect(roomBedOccupancyLabel(1, 6), 'Partially occupied');
    expect(roomBedOccupancyLabel(6, 6), 'Fully occupied');
    expect(roomBedOccupancyLabel(0, 6), 'Vacant');
    expect(roomBedOccupancyLabel(1, 0), 'Needs review');
  });

  test('only active tenants with a completed room move-in appear as check-ins',
      () {
    final now = DateTime(2026, 11, 23);
    expect(isDashboardCheckIn(tenant('active', moveInDate: now), now), isTrue);
    expect(
        isDashboardCheckIn(
            tenant('moved_out',
                moveInDate: now.subtract(const Duration(days: 2))),
            now),
        isFalse);
    expect(
        isDashboardCheckIn(
            tenant('temporary_away',
                moveInDate: now.subtract(const Duration(days: 2))),
            now),
        isFalse);
    expect(
        isDashboardCheckIn(
            tenant('active', moveInDate: now, roomNumber: null), now),
        isFalse);
    expect(
        isDashboardCheckIn(
            tenant('active', moveInDate: now.add(const Duration(days: 1))),
            now),
        isFalse);
  });
}
