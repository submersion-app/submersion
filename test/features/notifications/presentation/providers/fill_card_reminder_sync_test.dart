import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/notification_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/notifications/presentation/providers/fill_card_reminder_providers.dart';
import 'package:submersion/features/notifications/presentation/providers/notification_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';

class _Scheduler implements NotificationScheduler {
  final divers = <String?>[];

  @override
  Future<void> updateFillCardReminders({
    required AppSettings settings,
    String? diverId,
  }) async => divers.add(diverId);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Service implements NotificationService {
  Set<String> pending = {};

  @override
  Future<Set<String>> pendingFillCardReminders() async => pending;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The reminders follow the cards and the dives (issue #6093).
void main() {
  final cards = StateProvider<List<EquipmentItem>>((ref) => const []);
  final used = StateProvider<int>((ref) => 0);
  final othersUsed = StateProvider<int>((ref) => 0);
  late _Scheduler scheduler;
  late _Service service;
  late MockSettingsNotifier settings;
  late ProviderContainer container;

  Future<void> settle() async {
    await pumpEventQueue();
    await container.read(fillCardReminderSyncProvider.future);
  }

  setUp(() {
    scheduler = _Scheduler();
    service = _Service();
    settings = MockSettingsNotifier();
    container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith((ref) => settings),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        notificationSchedulerProvider.overrideWithValue(scheduler),
        notificationServiceProvider.overrideWithValue(service),
        fillCardsProvider.overrideWith((ref) async => ref.watch(cards)),
        fillsUsedByCardProvider.overrideWith(
          (ref) async => {'theirs': ref.watch(othersUsed)},
        ),
        fillCardUsagesProvider.overrideWith(
          (ref) async => {
            for (final card in ref.watch(cards))
              card.id: FillCardUsage.of(card, usedOnDives: ref.watch(used)),
          },
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(fillCardReminderSyncProvider, (_, _) {});
  });

  test('a diver with no card costs no pass', () async {
    await settle();
    expect(scheduler.divers, isEmpty);
  });

  test('the last card deleted still gets its reminder cancelled', () async {
    service.pending = {'c1'};
    await settle();
    expect(scheduler.divers, ['d1']);
  });

  test('with no card of their own, a fill on another profile\'s card with a '
      'reminder set runs a pass', () async {
    service.pending = {'theirs'};
    await settle();
    final before = scheduler.divers.length;

    // A sync brings in the dive that took its last fill.
    container.read(othersUsed.notifier).state = 8;
    await settle();
    expect(scheduler.divers.length, greaterThan(before));
  });

  test('a card added, a fill taken and reminders switched off each run '
      'a pass', () async {
    await settle();
    container.read(cards.notifier).state = [fillCard()];
    await settle();
    final afterCard = scheduler.divers.length;
    expect(afterCard, greaterThan(0));

    container.read(used.notifier).state = 8;
    await settle();
    final afterFill = scheduler.divers.length;
    expect(afterFill, greaterThan(afterCard));

    settings.state = settings.state.copyWith(notificationsEnabled: false);
    await settle();
    expect(scheduler.divers.length, greaterThan(afterFill));
  });
}
