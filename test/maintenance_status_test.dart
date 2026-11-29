import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Maintenance maintenanceWithStatus(String status) => Maintenance(
      id: 'job-status',
      tenantId: 'tenant',
      tenantName: 'QA Tenant',
      roomNumber: 'QA-1',
      category: 'Plumbing',
      description: 'QA maintenance request',
      status: status,
    );

void main() {
  test('maintenance labels distinguish each workflow state', () {
    expect(maintenanceWithStatus('pending').statusLabel, 'Pending');
    expect(maintenanceWithStatus('assigned').statusLabel, 'Assigned');
    expect(maintenanceWithStatus('in_progress').statusLabel, 'In Progress');
    expect(maintenanceWithStatus('pending_admin_verification').statusLabel,
        'Awaiting Admin Review');
    expect(maintenanceWithStatus('correction_requested').statusLabel,
        'Correction Requested');
    expect(maintenanceWithStatus('resolved').statusLabel, 'Resolved');
  });

  test('unknown maintenance states fail closed in the display label', () {
    expect(maintenanceWithStatus('unexpected_state').statusLabel,
        'Status Unavailable');
  });
}
