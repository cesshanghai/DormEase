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
