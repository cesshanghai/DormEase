import 'package:firebase_auth/firebase_auth.dart';

import 'db.dart';

/// Coordinates Firebase's built-in email action with server-owned onboarding state.
/// Provisioning and move-in have already committed before this service is called.
class TenantOnboardingService {
  static Future<String> initiateEmail(String tenantId) async {
    final request = await Db.requestTenantOnboardingEmail(tenantId);
    if (request.status == 'complete') return 'complete';
    final requestId = request.requestId;
    if (requestId == null || requestId.isEmpty) {
      throw StateError('Firebase did not create an onboarding email request.');
    }

    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: request.email);
      await Db.recordTenantOnboardingEmail(
        tenantId: tenantId,
        requestId: requestId,
        sent: true,
      );
      return 'email_sent';
    } catch (_) {
      await Db.recordTenantOnboardingEmail(
        tenantId: tenantId,
        requestId: requestId,
        sent: false,
      ).catchError((_) {});
      rethrow;
    }
  }
}
