import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiveTanksCompanion, DivesCompanion;
import 'package:submersion/core/services/notification_service.dart';
import 'package:submersion/features/documents/domain/document_reminder_plan.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/fill_cards.dart';
import '../../helpers/test_database.dart';

/// Records fill card reminder calls; every other member no-ops.
class _FakeNotificationService implements NotificationService {
  final scheduled =
      <
        ({
          String cardId,
          String title,
          String body,
          DocumentReminderStage stage,
        })
      >[];
  final cancelled = <String>[];
  final passedStages = <String, Set<DocumentReminderStage>>{};
  Set<String> pending = {};

  /// Schedules and cancels, in order.
  final log = <String>[];

  /// Holds the first cancel, after its pass has read the card.
  Completer<void>? hold;

  @override
  Future<int> scheduleFillCardReminder({
    required String cardId,
    required String title,
    required String body,
    required DocumentReminderStage stage,
    required DateTime scheduledDate,
  }) async {
    log.add('schedule');
    scheduled.add((cardId: cardId, title: title, body: body, stage: stage));
    return 1;
  }

  @override
  Future<void> cancelFillCardReminders(
    String cardId, {
    Map<DocumentReminderStage, DateTime> passed = const {},
  }) async {
    final held = hold;
    hold = null;
    await held?.future;
    log.add('cancel');
    cancelled.add(cardId);
    passedStages[cardId] = passed.keys.toSet();
  }

  @override
  Future<Set<String>> pendingFillCardReminders() async => pending;

  @override
  Future<Map<String, String?>> pendingDocumentReminders() async => const {};

  @override
  Future<Set<String>> pendingDraftReminderIds() async => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName.toString().contains('schedule')
      ? Future.value(0)
      : Future.value();
}

/// Reminders before a fill card expires (issue #6093).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late _FakeNotificationService service;
  late NotificationScheduler scheduler;
  late EquipmentRepository gear;
  final now = DateTime.now();
  DateTime inDays(int days) => DateTime(now.year, now.month, now.day + days);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await setUpTestDatabase();
    await db.customStatement(
      'INSERT INTO divers (id, name, is_default, created_at, updated_at) '
      "VALUES ('d1', 'Ana', 1, 0, 0), ('d2', 'Bo', 0, 0, 0)",
    );
    service = _FakeNotificationService();
    scheduler = NotificationScheduler(notificationService: service);
    gear = EquipmentRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<void> useFills(int fills) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive',
            diverId: const Value('d1'),
            diveDateTime: 0,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(id: 'tank', diveId: 'dive').copyWith(
            fillCardId: const Value('c1'),
            fillCardFills: Value(fills),
          ),
        );
  }

  test('a full schedule arms both reminders, with what is left', () async {
    await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(60)));
    await useFills(3);

    await scheduler.scheduleAll(settings: const AppSettings(), diverId: 'd1');

    expect(service.scheduled, [
      (
        cardId: 'c1',
        title: 'Nitrox card expires soon',
        body: '5 of 8 left\nExpires in 30 days.',
        stage: DocumentReminderStage.lead,
      ),
      (
        cardId: 'c1',
        title: 'Nitrox card expires today',
        body: '5 of 8 left',
        stage: DocumentReminderStage.expiryDay,
      ),
    ]);
  });

  test('they are in the diver\'s language', () async {
    await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(60)));
    await scheduler.updateFillCardReminders(
      settings: const AppSettings(locale: 'de'),
      diverId: 'd1',
    );
    expect(service.scheduled.first.body, startsWith('Noch 8 von 8'));
  });

  test('inside the last month only the last day is left to arm', () async {
    await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(10)));
    await scheduler.updateFillCardReminders(
      settings: const AppSettings(),
      diverId: 'd1',
    );
    expect(service.scheduled.map((s) => s.stage), [
      DocumentReminderStage.expiryDay,
    ]);
    // One already shown is not taken from the tray unread.
    expect(service.passedStages['c1'], {DocumentReminderStage.lead});
  });

  test(
    'a card used up is cancelled, and one that came back is armed',
    () async {
      await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(60)));
      await useFills(8);
      await scheduler.updateFillCardReminders(
        settings: const AppSettings(),
        diverId: 'd1',
      );
      expect(service.scheduled, isEmpty);
      expect(service.cancelled, contains('c1'));
      expect(service.passedStages['c1'], isEmpty);

      await db.customStatement('DELETE FROM dive_tanks');
      await scheduler.updateFillCardReminders(
        settings: const AppSettings(),
        diverId: 'd1',
      );
      expect(service.scheduled, hasLength(2));
    },
  );

  test('a pass overtaken by the last fill does not arm the card', () async {
    await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(60)));
    Future<void> pass(NotificationScheduler by) => by.updateFillCardReminders(
      settings: const AppSettings(),
      diverId: 'd1',
    );
    final hold = service.hold = Completer<void>();
    final first = pass(scheduler);
    await pumpEventQueue();
    await useFills(8);
    // The launch schedule and the listener hold schedulers of their own.
    final second = pass(NotificationScheduler(notificationService: service));
    await pumpEventQueue();
    hold.complete();
    await Future.wait([first, second]);

    expect(service.log.last, 'cancel');
  });

  test('a pass that fails does not stop the next', () async {
    await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(60)));
    final hold = service.hold = Completer<void>();
    final first = scheduler.updateFillCardReminders(
      settings: const AppSettings(),
      diverId: 'd1',
    );
    final failed = expectLater(first, throwsStateError);
    await pumpEventQueue();
    hold.completeError(StateError('no plugin'));
    await failed;
    await scheduler.updateFillCardReminders(
      settings: const AppSettings(),
      diverId: 'd1',
    );
    expect(service.scheduled, hasLength(2));
  });

  test('a card deleted or retired elsewhere stops reminding', () async {
    await gear.createEquipment(
      fillCard(
        diverId: 'd1',
        expires: inDays(60),
        status: EquipmentStatus.retired,
      ),
    );
    service.pending = {'c1', 'gone'};
    await scheduler.updateFillCardReminders(
      settings: const AppSettings(),
      diverId: 'd1',
    );
    expect(service.cancelled, containsAll(['c1', 'gone']));
    expect(service.scheduled, isEmpty);
  });

  test('another profile\'s card is neither armed nor cancelled', () async {
    await gear.createEquipment(fillCard(diverId: 'd2', expires: inDays(60)));
    await db.customStatement(
      'INSERT INTO equipment_shares (id, equipment_id, diver_id, created_at) '
      "VALUES ('s', 'c1', 'd1', 0)",
    );
    service.pending = {'c1'};
    await scheduler.updateFillCardReminders(
      settings: const AppSettings(),
      diverId: 'd1',
    );
    expect(service.scheduled, isEmpty);
    expect(service.cancelled, isEmpty);
  });

  group('another profile\'s card with nothing left to remind of', () {
    /// A pass for d1 over d2's [card], shared with d1 and armed on this
    /// device, after d1 took [fills] from it.
    Future<void> passOver(
      EquipmentItem card, {
      int fills = 0,
      AppSettings settings = const AppSettings(),
    }) async {
      await gear.createEquipment(card);
      await db.customStatement(
        'INSERT INTO equipment_shares (id, equipment_id, diver_id, '
        "created_at) VALUES ('s', 'c1', 'd1', 0)",
      );
      if (fills > 0) await useFills(fills);
      service.pending = {'c1'};
      await scheduler.updateFillCardReminders(
        settings: settings,
        diverId: 'd1',
      );
      expect(service.scheduled, isEmpty);
    }

    for (final (what, card, fills) in [
      ('used up', fillCard(diverId: 'd2', expires: inDays(60)), 8),
      (
        'retired',
        fillCard(
          diverId: 'd2',
          expires: inDays(60),
          status: EquipmentStatus.retired,
        ),
        0,
      ),
      ('without an expiry', fillCard(diverId: 'd2'), 0),
      (
        'no longer a fill card',
        fillCard(
          diverId: 'd2',
          expires: inDays(60),
        ).copyWith(type: EquipmentType.other),
        0,
      ),
    ]) {
      test('$what is cancelled', () async {
        await passOver(card, fills: fills);
        expect(service.cancelled, ['c1']);
      });
    }

    test('one still in use is left to its owner\'s settings', () async {
      await passOver(
        fillCard(diverId: 'd2', expires: inDays(60)),
        fills: 3,
        settings: const AppSettings(notificationsEnabled: false),
      );
      expect(service.cancelled, isEmpty);
    });
  });

  test('with reminders off, what was armed is cancelled', () async {
    await gear.createEquipment(fillCard(diverId: 'd1', expires: inDays(60)));
    service.pending = {'c1'};
    await scheduler.updateFillCardReminders(
      settings: const AppSettings(notificationsEnabled: false),
      diverId: 'd1',
    );
    expect(service.scheduled, isEmpty);
    expect(service.cancelled, contains('c1'));
  });
}
