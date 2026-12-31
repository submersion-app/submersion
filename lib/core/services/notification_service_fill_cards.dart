part of 'notification_service.dart';

/// Reminders before a prepaid fill card expires (issue #6093), on the same
/// two stages as a document's.
mixin _FillCardReminders {
  FlutterLocalNotificationsPlugin get _plugin;
  bool get _isMobilePlatform;
  Future<void> cancelNotification(int notificationId);

  int _fillCardReminderId(String cardId, DocumentReminderStage stage) =>
      _stableNotificationId('fillCard#$cardId#${stage.name}');

  /// The id is stable per card and stage, so rescheduling replaces rather
  /// than duplicates. [title] and [body] arrive localized.
  Future<int> scheduleFillCardReminder({
    required String cardId,
    required String title,
    required String body,
    required DocumentReminderStage stage,
    required DateTime scheduledDate,
  }) async {
    if (!_isMobilePlatform) return 0;
    final notificationId = _fillCardReminderId(cardId, stage);
    await _plugin.zonedSchedule(
      id: notificationId,
      title: title,
      body: body,
      scheduledDate: tz.TZDateTime.from(scheduledDate, tz.local),
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'fill_card_expiry_reminders',
          'Fill Card Expiry Reminders',
          channelDescription:
              'Reminders before a prepaid fill card with fills left expires',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          category: AndroidNotificationCategory.reminder,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: fillCardReminderPayload(cardId),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
    return notificationId;
  }

  /// Cancels both of [cardId]'s reminders, scheduled or not. Those in
  /// [passed] may be waiting in the tray unread and are left there: see
  /// [documentStagesToCancel].
  Future<void> cancelFillCardReminders(
    String cardId, {
    Map<DocumentReminderStage, DateTime> passed = const {},
  }) async {
    if (!_isMobilePlatform) return;
    final pendingIds = passed.isEmpty
        ? const <int>{}
        : {for (final p in await _plugin.pendingNotificationRequests()) p.id};
    int idOf(DocumentReminderStage stage) => _fillCardReminderId(cardId, stage);
    for (final stage in documentStagesToCancel(
      passed: passed,
      pending: {...passed.keys.where((s) => pendingIds.contains(idOf(s)))},
      now: DateTime.now(),
    )) {
      await cancelNotification(idOf(stage));
    }
  }

  /// The cards with a reminder pending in the OS, so a pass can cancel those
  /// deleted or used up since, here or on another device.
  Future<Set<String>> pendingFillCardReminders() async {
    if (!_isMobilePlatform) return const {};
    final pending = await _plugin.pendingNotificationRequests();
    return fillCardRemindersFromPayloads(pending.map((p) => p.payload));
  }
}
