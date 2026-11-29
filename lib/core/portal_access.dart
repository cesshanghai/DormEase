/// Checks the trusted profile role against the selected mobile portal.
/// A null selection is only used when restoring an existing authenticated session.
enum Portal { admin, tenant, staff }

bool mobilePortalMatchesRole(String? selectedPortal, String role) {
  if (selectedPortal == null) return role == 'tenant' || role == 'staff';
  return switch (selectedPortal) {
    'tenant' => role == 'tenant',
    'staff' => role == 'staff',
    _ => false,
  };
}
