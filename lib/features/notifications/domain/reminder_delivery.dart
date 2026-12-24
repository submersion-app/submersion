/// How long after its moment a pending reminder may still be on its way.
///
/// Usually minutes, but it can be most of a day. Reminders are inexact
/// alarms, which Doze, battery saver and Android before 12 hold for longer
/// than an hour, and a phone that was off sets a missed one again only once
/// it has started. A reminder also keeps the instant it was set for: after a
/// flight east, its hour on the new local clock is past long before that.
const Duration kReminderDeliveryWindow = Duration(days: 1);

/// Whether a reminder set for [moment], still pending at [now], may yet be
/// delivered. Cancelling it then would lose it unseen.
bool reminderMayStillArrive(DateTime moment, DateTime now) =>
    now.difference(moment) < kReminderDeliveryWindow;
