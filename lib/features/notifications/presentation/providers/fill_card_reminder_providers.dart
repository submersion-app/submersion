import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/notifications/presentation/providers/notification_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Keeps the fill cards' expiry reminders (issue #6093) in step with the
/// cards and the dives: a card saved, retired, deleted or used up, by the
/// diver or a sync, and a fill put back on one. Re-runs as any of them
/// change; the app keeps it alive from its root.
final fillCardReminderSyncProvider = FutureProvider<void>((ref) async {
  ref.watch(
    settingsProvider.select(
      (s) => (s.notificationsEnabled, s.reminderTime, s.locale),
    ),
  );
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  final cards = await ref.watch(fillCardsProvider.future);
  await ref.watch(fillCardUsagesProvider.future);
  // Most divers have no card: a gear or dive change then costs them one
  // look at what is pending, never a read of the whole kit.
  final service = ref.read(notificationServiceProvider);
  if (cards.isEmpty) {
    if ((await service.pendingFillCardReminders()).isEmpty) return;
    if (!ref.mounted) return;
    // What is pending is another profile's, and a sync may bring in the dive
    // that uses it up. The usages above watch no dives without a card.
    await ref.watch(fillsUsedByCardProvider.future);
  }
  final settings = ref.read(settingsProvider.notifier);
  try {
    // Until they land the defaults stand in: reminders on, at 09:00.
    await settings.settingsLoaded;
  } catch (_) {
    // A failed load leaves the defaults in place, as every caller does.
  }
  if (!ref.mounted) return;
  try {
    await ref
        .read(notificationSchedulerProvider)
        .updateFillCardReminders(
          settings: ref.read(settingsProvider),
          diverId: diverId,
        );
  } catch (e, stackTrace) {
    // A reminder failure never reaches the page that changed the card; the
    // next full schedule sets it again.
    LoggerService.forClass(NotificationScheduler).warning(
      'Failed to update the fill card reminders',
      error: e,
      stackTrace: stackTrace,
    );
  }
});
