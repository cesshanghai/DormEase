import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_functions/cloud_functions.dart';

/// Gives the Staff screen a safe, actionable message without calling every
/// Firestore failure a connection problem or exposing backend internals.
String staffAssignmentsErrorMessage(Object error) {
  final String? code;
  if (error is FirebaseException) {
    code = error.code;
  } else if (error is FirebaseFunctionsException) {
    code = error.code;
  } else {
    code = null;
  }
  if (code != null) {
    return switch (code) {
      'permission-denied' =>
        "You don't currently have permission to view these assignments. Contact the dorm administrator.",
      'unauthenticated' =>
        'Your sign-in session is no longer valid. Sign out and sign in again.',
      'unavailable' ||
      'deadline-exceeded' ||
      'network-request-failed' =>
        'The assignments service is temporarily unavailable. Check your connection and try again.',
      _ =>
        'We could not retrieve your assigned maintenance work. Please retry or contact the administrator.',
    };
  }
  return 'We could not retrieve your assigned maintenance work. Please retry or contact the administrator.';
}

String staffMaintenanceGroup(String status) => switch (status) {
      'pending' || 'assigned' || 'correction_requested' => 'To start',
      'in_progress' => 'In progress',
      'pending_admin_verification' => 'For review',
      'resolved' => 'Completed',
      _ => 'Other',
    };

String staffPositionDescription(String position) => switch (position) {
      'Maintenance Staff' =>
        'Technical repairs, inspections, and maintenance requests.',
      'Caretaker' =>
        'General upkeep, facility monitoring, and resident assistance.',
      _ => 'Your Staff employment designation.',
    };
