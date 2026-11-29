'use strict';

const ASSIGNABLE_MAINTENANCE_STATUSES = new Set([
  'pending',
  'assigned',
  'in_progress',
  'correction_requested',
]);

function isAssignableMaintenanceStatus(status) {
  return ASSIGNABLE_MAINTENANCE_STATUSES.has(status);
}

function shouldClearAdminFeedbackWhenStarting(status) {
  // Correction instructions must stay visible while Staff performs the fix.
  return status !== 'correction_requested';
}

function canSubmitMaintenanceCompletion(status) {
  return status === 'in_progress';
}

function isExactPendingMaintenanceSubmission(job, authUid, notes, photoUrl) {
  return job.status === 'pending_admin_verification' &&
    job.completionSubmittedBy === authUid &&
    job.completionNotes === notes &&
    job.completionPhotoUrl === photoUrl;
}

function isExactMaintenanceReviewRetry(job, adminUid, decision, feedback) {
  if (job.reviewedBy !== adminUid) return false;
  if (decision === 'approve') return job.status === 'resolved';
  return decision === 'request_correction' &&
    job.status === 'correction_requested' &&
    job.adminFeedback === feedback;
}

module.exports = {
  isAssignableMaintenanceStatus,
  shouldClearAdminFeedbackWhenStarting,
  canSubmitMaintenanceCompletion,
  isExactPendingMaintenanceSubmission,
  isExactMaintenanceReviewRetry,
};
