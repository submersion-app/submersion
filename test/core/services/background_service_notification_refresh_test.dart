import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/background_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/notifications/data/services/notification_scheduler.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_database.dart';

/// Records what each full schedule was asked for, and arms nothing.
class _RecordingScheduler extends NotificationScheduler {
  final calls = <({AppSettings settings, String? diverId})>[];

  @override
  Future<void> scheduleAll({
    required AppSettings settings,
    String? diverId,
  }) async => calls.add((settings: settings, diverId: diverId));
}

/// The background notification refresh acts for the active diver, the one
/// the open app schedules for.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late _RecordingScheduler scheduler;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await setUpTestDatabase();
    scheduler = _RecordingScheduler();
  });
  tearDown(tearDownTestDatabase);

  /// A diver whose settings are told apart by [leadDays].
  Future<void> addDiver(
    String id, {
    required int leadDays,
    bool isDefault = false,
    bool notificationsEnabled = true,
  }) async {
    await DiverRepository().createDiver(
      Diver(
        id: id,
        name: id,
        isDefault: isDefault,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    await DiverSettingsRepository().createSettingsForDiver(
      id,
      settings: AppSettings(
        notificationsEnabled: notificationsEnabled,
        tripServiceLeadDays: leadDays,
      ),
    );
  }

  Future<void> refresh({
    String? storedDiverId,
    NotificationScheduler? using,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (storedDiverId != null) {
      await prefs.setString(currentDiverIdKey, storedDiverId);
    }
    await refreshNotifications(
      prefs: prefs,
      log: const LoggerService('BackgroundService'),
      scheduler: using ?? scheduler,
    );
  }

  test("schedules the active diver's reminders with their settings", () async {
    await addDiver('ann', leadDays: 3, isDefault: true);
    await addDiver('ben', leadDays: 9);

    await refresh(storedDiverId: 'ben');

    expect(scheduler.calls, hasLength(1));
    expect(scheduler.calls.single.diverId, 'ben');
    expect(scheduler.calls.single.settings.tripServiceLeadDays, 9);
  });

  test('a stored diver who is gone falls back to the database pointer, then '
      'to the default diver', () async {
    await addDiver('ann', leadDays: 3, isDefault: true);
    await addDiver('ben', leadDays: 9);
    await DiverRepository().setActiveDiverIdInSettings('ben');

    await refresh(storedDiverId: 'gone');
    expect(scheduler.calls.single.diverId, 'ben');

    await DiverRepository().setActiveDiverIdInSettings('also-gone');
    await refresh(storedDiverId: 'gone');
    expect(scheduler.calls.last.diverId, 'ann');
  });

  test('reads the active diver without repairing the stored id, which is the '
      "open app's to do", () async {
    await addDiver('ann', leadDays: 3, isDefault: true);

    await refresh(storedDiverId: 'gone');

    expect(scheduler.calls.single.diverId, 'ann');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(currentDiverIdKey), 'gone');
  });

  test('schedules nothing when the active diver has notifications off, '
      'whatever another diver chose', () async {
    await addDiver('ann', leadDays: 3, isDefault: true);
    await addDiver('ben', leadDays: 9, notificationsEnabled: false);

    await refresh(storedDiverId: 'ben');

    expect(scheduler.calls, isEmpty);
  });

  test('schedules nothing without a diver', () async {
    await refresh();

    expect(scheduler.calls, isEmpty);
  });

  test('schedules nothing for a diver with no settings yet', () async {
    await addDiver('ann', leadDays: 3, isDefault: true);
    await DiverSettingsRepository().deleteSettingsForDiver('ann');

    await refresh();

    expect(scheduler.calls, isEmpty);
  });

  test("arms the active diver's gear and leaves another diver's alone, "
      'through the real scheduler', () async {
    await addDiver('ann', leadDays: 3, isDefault: true);
    await addDiver('ben', leadDays: 9);
    // Bought ten months ago, so a yearly service is still ahead.
    final bought = DateTime.now().subtract(const Duration(days: 300));
    final gear = <String, String>{};
    for (final owner in ['ann', 'ben']) {
      final item = await EquipmentRepository().createEquipment(
        EquipmentItem(
          id: '',
          diverId: owner,
          name: "$owner's regulator",
          type: EquipmentType.regulator,
          purchaseDate: bought,
        ),
      );
      gear[owner] = item.id;
    }

    await refresh(storedDiverId: 'ben', using: NotificationScheduler());

    final armed = await db.select(db.scheduledNotifications).get();
    expect(armed.map((r) => r.equipmentId).toSet(), {gear['ben']});
  });
}
