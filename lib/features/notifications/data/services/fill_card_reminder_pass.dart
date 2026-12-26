import 'package:submersion/core/services/notification_service.dart';
import 'package:submersion/features/documents/domain/document_reminder_plan.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_reminder_plan.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/utils/fill_card_text.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Sets the expiry reminders of a diver's fill cards (issue #6093) to what
/// each card calls for now.
class FillCardReminderPass {
  FillCardReminderPass({
    required NotificationService notifications,
    required EquipmentRepository equipment,
    required FillCardRepository fillCards,
  }) : _notifications = notifications,
       _equipment = equipment,
       _fillCards = fillCards;

  final NotificationService _notifications;
  final EquipmentRepository _equipment;
  final FillCardRepository _fillCards;

  /// The pass under way, if any. One for the whole app, since the launch
  /// schedule has a scheduler of its own: a pass that read a card before its
  /// last fill was taken must not arm it after a newer pass has cancelled
  /// it, so each waits for the one before.
  static Future<void>? _underWay;

  /// Arms the reminders of the cards [diverId] owns, and cancels those of
  /// cards gone, retired or used up since, here or on another device,
  /// whoever owns them: a diver can take the last fill of a card shared with
  /// them. While it has fills left, such a card reminds its owner, by the
  /// owner's settings.
  Future<void> run({
    required AppSettings settings,
    required String? diverId,
  }) async {
    final pass = _after(
      _underWay,
      () => _set(settings: settings, diverId: diverId),
    );
    _underWay = pass;
    try {
      await pass;
    } finally {
      // Nothing is kept once the last pass is through.
      if (identical(_underWay, pass)) _underWay = null;
    }
  }

  static Future<void> _after(
    Future<void>? previous,
    Future<void> Function() pass,
  ) async {
    try {
      await previous;
    } catch (_) {
      // Reported to whoever asked for that pass.
    }
    await pass();
  }

  Future<void> _set({
    required AppSettings settings,
    required String? diverId,
  }) async {
    final pending = await _notifications.pendingFillCardReminders();
    final cards = <String, EquipmentItem>{
      for (final item in await _equipment.getAllEquipment(diverId: diverId))
        if (item.isFillCard) item.id: item,
      // Another profile's, or gone: read by id, since the list has neither.
      for (final id in pending) id: ?await _equipment.getEquipmentById(id),
    };
    for (final id in pending) {
      if (!cards.containsKey(id)) {
        await _notifications.cancelFillCardReminders(id);
      }
    }
    if (cards.isEmpty) return;
    final used = await _fillCards.fillsUsedByCard();
    final now = DateTime.now();
    final l10n = l10nForLocaleTag(settings.locale);
    for (final card in cards.values) {
      final usage = FillCardUsage.of(card, usedOnDives: used[card.id] ?? 0);
      final calledFor = card.isFillCard
          ? fillCardReminders(card, usage, settings.reminderTime)
          : const <DocumentReminder>[];
      final owner = card.diverId;
      if (owner != null && diverId != null && owner != diverId) {
        if (calledFor.isEmpty) {
          await _notifications.cancelFillCardReminders(card.id);
        }
        continue;
      }
      final reminders = settings.notificationsEnabled
          ? calledFor
          : const <DocumentReminder>[];
      await _notifications.cancelFillCardReminders(
        card.id,
        passed: {
          for (final r in reminders)
            if (!r.fireAt.isAfter(now)) r.stage: r.fireAt,
        },
      );
      final left = fillCardLeftText(l10n, usage);
      for (final r in reminders) {
        if (!r.fireAt.isAfter(now)) continue;
        final today = r.stage == DocumentReminderStage.expiryDay;
        await _notifications.scheduleFillCardReminder(
          cardId: card.id,
          title: today
              ? l10n.notifications_document_expiresToday_title(card.name)
              : l10n.notifications_document_expiresSoon_title(card.name),
          body: today
              ? left
              : '$left\n'
                    '${l10n.notifications_document_expiresSoon_body(r.daysLeft)}',
          stage: r.stage,
          scheduledDate: r.fireAt,
        );
      }
    }
  }
}
