'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  isAssignableMaintenanceStatus,
  shouldClearAdminFeedbackWhenStarting,
  canSubmitMaintenanceCompletion,
  isExactPendingMaintenanceSubmission,
  isExactMaintenanceReviewRetry,
} = require('./maintenance_status');

test('only known active-work statuses can be assigned or reassigned', () => {
  for (const status of ['pending', 'assigned', 'in_progress', 'correction_requested']) {
    assert.equal(isAssignableMaintenanceStatus(status), true, status);
  }
  for (const status of [
    'pending_admin_verification', 'resolved', 'unknown', null, undefined,
  ]) {
    assert.equal(isAssignableMaintenanceStatus(status), false, String(status));
  }
});

test('correction feedback remains available while Staff performs the requested fix', () => {
  assert.equal(shouldClearAdminFeedbackWhenStarting('correction_requested'), false);
  assert.equal(shouldClearAdminFeedbackWhenStarting('assigned'), true);
});

test('new completion submissions require the job to be in progress', () => {
  assert.equal(canSubmitMaintenanceCompletion('in_progress'), true);
  for (const status of [
    'assigned', 'correction_requested', 'pending_admin_verification', 'resolved',
  ]) {
    assert.equal(canSubmitMaintenanceCompletion(status), false, status);
  }
});

test('an exact retry of a committed Staff submission is idempotent', () => {
  const job = {
    status: 'pending_admin_verification',
    completionSubmittedBy: 'staff-auth-1',
    completionNotes: 'Replaced the leaking valve.',
    completionPhotoUrl: 'https://res.cloudinary.com/dormease/image/upload/proof.jpg',
  };

  assert.equal(isExactPendingMaintenanceSubmission(
    job,
    'staff-auth-1',
    'Replaced the leaking valve.',
    job.completionPhotoUrl,
  ), true);
  assert.equal(isExactPendingMaintenanceSubmission(
    job,
    'other-staff-auth',
    job.completionNotes,
    job.completionPhotoUrl,
  ), false);
  assert.equal(isExactPendingMaintenanceSubmission(
    job,
    'staff-auth-1',
    'Different work notes.',
    job.completionPhotoUrl,
  ), false);
  assert.equal(isExactPendingMaintenanceSubmission(
    job,
    'staff-auth-1',
    job.completionNotes,
    'https://res.cloudinary.com/dormease/image/upload/other.jpg',
  ), false);
});

test('only the same Admin review decision is idempotent', () => {
  const corrected = {
    status: 'correction_requested',
    reviewedBy: 'admin-1',
    adminFeedback: 'Please attach a photo of the replaced part.',
  };
  assert.equal(isExactMaintenanceReviewRetry(
    corrected,
    'admin-1',
    'request_correction',
    corrected.adminFeedback,
  ), true);
  assert.equal(isExactMaintenanceReviewRetry(
    corrected,
    'admin-1',
    'request_correction',
    'Different instructions.',
  ), false);
  assert.equal(isExactMaintenanceReviewRetry(
    corrected,
    'other-admin',
    'request_correction',
    corrected.adminFeedback,
  ), false);
  assert.equal(isExactMaintenanceReviewRetry(
    { status: 'resolved', reviewedBy: 'admin-1' },
    'admin-1',
    'approve',
    '',
  ), true);
});
