import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/notification_service.dart';
import 'package:submersion/core/util/time_zone_database.dart';
import 'package:submersion/features/documents/domain/document_reminder_plan.dart';

/// Which of a document's notifications a cancel reaches on the phone, through
/// the real plugin and a stand-in for its platform side.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  const lead = DocumentReminderStage.lead;
  const expiryDay = DocumentReminderStage.expiryDay;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// The notifications the phone still has to show, and those cancelled.
  final pending = <int>{};
  final cancelled = <int>[];

  setUp(() {
    ensureTimeZoneDatabase();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    pending.clear();
    cancelled.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'zonedSchedule':
          pending.add((call.arguments as Map)['id'] as int);
        case 'cancel':
          final id = (call.arguments as Map)['id'] as int;
          pending.remove(id);
          cancelled.add(id);
        case 'pendingNotificationRequests':
          return [
            for (final id in pending)
              {'id': id, 'title': '', 'body': '', 'payload': ''},
          ];
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  final service = NotificationService.onPhone();

  /// Sets [stage] of [documentId], and returns its notification id.
  Future<int> arm(String documentId, DocumentReminderStage stage) =>
      service.scheduleDocumentReminder(
        documentId: documentId,
        diverId: 'd1',
        title: '',
        body: '',
        stage: stage,
        scheduledDate: DateTime.now().add(const Duration(days: 30)),
      );

  DateTime ago(Duration time) => DateTime.now().subtract(time);

  test('both reminders of the document go, and no other document\'s', () async {
    final ids = [await arm('permit', lead), await arm('permit', expiryDay)];
    final other = await arm('insurance', lead);

    await service.cancelDocumentReminders('permit');

    expect(cancelled, unorderedEquals(ids));
    expect(pending, {other});
  });

  test('a reminder that was shown stays in the tray', () async {
    final shown = await arm('permit', lead);
    final ahead = await arm('permit', expiryDay);
    pending.remove(shown);

    await service.cancelDocumentReminders(
      'permit',
      passed: {lead: ago(const Duration(days: 5))},
    );

    expect(cancelled, [ahead]);
  });

  test('a late reminder stays pending', () async {
    final late = await arm('permit', lead);
    final ahead = await arm('permit', expiryDay);

    await service.cancelDocumentReminders(
      'permit',
      passed: {lead: ago(const Duration(hours: 5))},
    );

    expect(cancelled, [ahead]);
    expect(pending, {late});
  });

  test('one still pending days after its moment goes', () async {
    final stale = await arm('permit', lead);
    final ahead = await arm('permit', expiryDay);

    await service.cancelDocumentReminders(
      'permit',
      passed: {lead: ago(const Duration(days: 5))},
    );

    expect(cancelled, unorderedEquals([stale, ahead]));
  });
}
