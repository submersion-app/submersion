/// How late the system may deliver a reminder. Reminders are inexact alarms,
/// which Android can hold for up to an hour.
const Duration kReminderDeliveryWindow = Duration(hours: 1);

/// Whether a reminder set for [moment], still pending at [now], may yet be
/// delivered. Cancelling it then would lose it unseen.
bool reminderMayStillArrive(DateTime moment, DateTime now) =>
    now.difference(moment) < kReminderDeliveryWindow;
