import 'package:flutter/material.dart' show TimeOfDay;

import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/notifications/domain/reminder_delivery.dart';

enum DocumentReminderStage { lead, expiryDay }

typedef DocumentReminder = ({
  DocumentReminderStage stage,
  DateTime fireAt,
  int daysLeft,
});

/// When to remind about [document] (issue #2613): on the lead day and on
/// the expiry day, at the diver's reminder time, skipping any moment
/// already past.
List<DocumentReminder> documentReminderPlan(
  Document document,
  DateTime now,
  TimeOfDay at,
) => [
  for (final r in _documentReminders(document, at))
    if (r.fireAt.isAfter(now)) r,
];

/// The reminders of [document] whose moment is past, with when that was.
/// Each may be waiting in the notification tray, not yet read.
Map<DocumentReminderStage, DateTime> passedDocumentReminders(
  Document document,
  DateTime now,
  TimeOfDay at,
) => {
  for (final r in _documentReminders(document, at))
    if (!r.fireAt.isAfter(now)) r.stage: r.fireAt,
};

/// Which of a document's stages to cancel before its reminders are set again.
///
/// Cancelling also takes a shown notification from the tray, and the
/// background refresh runs when nobody is there to have read it (issue
/// #6114). So a stage in [passed] stays, unless it is in [pending] long after
/// its moment: that one was set for an expiry the document no longer has.
Set<DocumentReminderStage> documentStagesToCancel({
  required Map<DocumentReminderStage, DateTime> passed,
  required Set<DocumentReminderStage> pending,
  required DateTime now,
}) {
  bool stays(DocumentReminderStage stage) {
    final moment = passed[stage];
    if (moment == null) return false;
    return !pending.contains(stage) || reminderMayStillArrive(moment, now);
  }

  return {
    for (final stage in DocumentReminderStage.values)
      if (!stays(stage)) stage,
  };
}

/// Both reminders of [document], past or not.
List<DocumentReminder> _documentReminders(Document document, TimeOfDay at) {
  final expiry = document.expiryDate;
  if (!document.remindsOnExpiry || expiry == null) return const [];
  return expiryReminders(
    expiry,
    leadDays: document.effectiveReminderLeadDays,
    at: at,
  );
}

/// The reminders of something that expires on [expiry], past or not: one
/// [leadDays] before, unless that is none, and one on the day. Built from
/// calendar dates (`DateTime(y, m, d - n)`), so a DST change never moves a
/// reminder to another day.
List<DocumentReminder> expiryReminders(
  DateTime expiry, {
  required int leadDays,
  required TimeOfDay at,
}) {
  DocumentReminder reminder(DocumentReminderStage stage, int daysLeft) => (
    stage: stage,
    fireAt: DateTime(
      expiry.year,
      expiry.month,
      expiry.day - daysLeft,
      at.hour,
      at.minute,
    ),
    daysLeft: daysLeft,
  );
  return [
    if (leadDays > 0) reminder(DocumentReminderStage.lead, leadDays),
    reminder(DocumentReminderStage.expiryDay, 0),
  ];
}
