'use strict';

/** Best-effort operational history; activity failure must not undo a committed action. */
async function recordAdminActivity(db, activity) {
  const required = ['type', 'title', 'description', 'actorUid', 'subjectType', 'subjectId'];
  if (!db || !activity || required.some((key) => typeof activity[key] !== 'string' || !activity[key].trim())) {
    return false;
  }
  try {
    await db.collection('adminActivity').add({
      type: activity.type,
      title: activity.title,
      description: activity.description,
      actorUid: activity.actorUid,
      actorRole: activity.actorRole || 'admin',
      subjectType: activity.subjectType,
      subjectId: activity.subjectId,
      occurredAt: activity.occurredAt,
    });
    return true;
  } catch (error) {
    // Do not turn a successful primary transaction into a misleading failure.
    console.error('Could not record Admin activity.', {
      type: activity.type,
      subjectType: activity.subjectType,
      subjectId: activity.subjectId,
      code: error && error.code,
    });
    return false;
  }
}

module.exports = { recordAdminActivity };
