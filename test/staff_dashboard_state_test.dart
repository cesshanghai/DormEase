import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dormease/staff/staff_dashboard_state.dart';

void main() {
  test('permission failures are not described as network failures', () {
    final message = staffAssignmentsErrorMessage(
      FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
    );

    expect(message, contains("don't currently have permission"));
    expect(message, isNot(contains('connection')));
  });

  test('unauthenticated and network failures get distinct guidance', () {
    expect(
      staffAssignmentsErrorMessage(
        FirebaseException(plugin: 'cloud_firestore', code: 'unauthenticated'),
      ),
      contains('sign in again'),
    );
    expect(
      staffAssignmentsErrorMessage(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      ),
      contains('temporarily unavailable'),
    );
  });

  test('callable auth failures are classified without exposing details', () {
    expect(
      staffAssignmentsErrorMessage(
        FirebaseFunctionsException(
          code: 'unauthenticated',
          message: 'Sign in required.',
        ),
      ),
      contains('sign in again'),
    );
    expect(
      staffAssignmentsErrorMessage(
        FirebaseFunctionsException(
          code: 'permission-denied',
          message: 'Access denied.',
        ),
      ),
      contains("don't currently have permission"),
    );
  });

  test('unknown failures use a neutral retry message', () {
    expect(
      staffAssignmentsErrorMessage(StateError('private internal details')),
      contains('Please retry or contact the administrator'),
    );
    expect(
      staffAssignmentsErrorMessage(StateError('private internal details')),
      isNot(contains('private internal details')),
    );
  });

  test('maintenance statuses use only backend-supported task groups', () {
    expect(staffMaintenanceGroup('pending'), 'To start');
    expect(staffMaintenanceGroup('assigned'), 'To start');
    expect(staffMaintenanceGroup('correction_requested'), 'To start');
    expect(staffMaintenanceGroup('in_progress'), 'In progress');
    expect(staffMaintenanceGroup('pending_admin_verification'), 'For review');
    expect(staffMaintenanceGroup('resolved'), 'Completed');
    expect(staffMaintenanceGroup('unknown'), 'Other');
  });

  test('position descriptions do not add position-based security authority', () {
    expect(staffPositionDescription('Maintenance Staff'), contains('Technical repairs'));
    expect(staffPositionDescription('Caretaker'), contains('resident assistance'));
    expect(staffPositionDescription('Caretaker'), isNot(contains('Security')));
  });
}
