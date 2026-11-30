/// Admin-facing copy for backend-verified duplicate account conflicts.
///
/// Only the backend's explicit details markers are treated as email conflicts;
/// unrelated `already-exists`, network, and internal errors keep their own
/// messages.
String? adminAccountEmailConflictMessage({
  required String code,
  Object? details,
  bool staffProvisioning = false,
}) {
  if (code != 'already-exists') return null;

  final marker = details is String ? details : null;
  if (marker == 'email-already-registered' && staffProvisioning) {
    return 'Email Already Registered\n\n'
        'This email is already associated with an existing DormEase account. '
        'Tenant and Staff accounts must use separate email addresses.\n\n'
        'If this is the intended existing Staff account, choose “Link compatible '
        'Staff account”. Tenant and Admin accounts cannot be linked.';
  }
  if (marker == 'email-already-registered' || marker == 'email-role-conflict') {
    return 'Email Already Registered\n\n'
        'This email is already associated with an existing DormEase account. '
        'Tenant and Staff accounts must use separate email addresses.\n\n'
        'Please enter a different email address.';
  }
  return null;
}

/// Safe, actionable Admin message for Staff account linking / password-reset
/// callable errors. Never exposes raw `internal` or `internal [0]` strings.
String staffAccountSetupErrorMessage({
  required String code,
  String? message,
  Object? details,
  bool staffProvisioning = false,
}) {
  final conflict = adminAccountEmailConflictMessage(
    code: code,
    details: details,
    staffProvisioning: staffProvisioning,
  );
  if (conflict != null) return conflict;

  final trimmed = message?.trim() ?? '';
  final isOpaqueInternal = trimmed.isEmpty ||
      trimmed.toLowerCase() == 'internal' ||
      trimmed.toLowerCase().startsWith('internal ') ||
      trimmed.contains('[0]');

  return switch (code) {
    'unauthenticated' => 'Please sign in again to continue.',
    'permission-denied' =>
      'Only an active Administrator can link Staff sign-in accounts.',
    'invalid-argument' =>
      !isOpaqueInternal ? trimmed : 'Enter a valid Staff sign-in email.',
    'not-found' => !isOpaqueInternal
        ? trimmed
        : 'No existing Firebase Authentication account was found for that email.',
    'failed-precondition' => !isOpaqueInternal
        ? trimmed
        : 'This Staff profile or Firebase account cannot be linked right now.',
    'already-exists' => !isOpaqueInternal
        ? trimmed
        : 'This email or account is already linked to another DormEase record.',
    'unavailable' => !isOpaqueInternal
        ? trimmed
        : 'Could not reach the authentication service. Check your connection or backend service and try again.',
    'internal' ||
    'unknown' =>
      'Could not verify or link the Staff account right now. Confirm the backend service is running with Firebase Auth access and try again.',
    _ => !isOpaqueInternal
        ? trimmed
        : 'Could not link the Staff account. Please try again.',
  };
}

/// Safe UI copy for Firebase Auth password setup email failures.
String staffPasswordSetupEmailErrorMessage({
  required String code,
  String? message,
}) {
  return switch (code) {
    'network-request-failed' ||
    'unavailable' =>
      'The authentication service could not be reached. Check the connection and retry.',
    'too-many-requests' =>
      'Too many password email requests were made. Wait a moment and retry.',
    'invalid-email' =>
      'The Staff email address is invalid. Update the Staff account email and retry.',
    'user-not-found' =>
      'No Firebase Authentication account was found for this Staff email.',
    _ => 'The password setup email could not be sent. Please retry.',
  };
}
