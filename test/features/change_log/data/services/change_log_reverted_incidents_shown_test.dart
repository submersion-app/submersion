import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/settings/data/repositories/dive_incidents_shown_store.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../core/database/change_log/change_log_support.dart';
import '../../../../helpers/test_database.dart';

/// A section list saved by a build from before Near-misses: no entry for it.
final _preFeatureList = jsonEncode([
  for (final id in DiveDetailSectionId.values)
    if (id != DiveDetailSectionId.incidents) {'id': id.name, 'visible': true},
]);

void main() {
  late AppDatabase db;
  late ChangeLogRevertService service;
  late DiverSettingsRepository settings;
  late String rowId;

  setUp(() async {
    db = await setUpTestDatabase();
    SyncClock.instance.configure(nodeId: 'node-test', now: () => 5000);
    service = ChangeLogRevertService();
    settings = DiverSettingsRepository();
    await insertDiver(db, 'me');
    final previous = await settings.createSettingsForDiver('me');
    // Near-misses switched on, which writes the whole list with its entry.
    await settings.updateSettingsForDiver(
      'me',
      previous.copyWith(
        diveDetailSections: [
          for (final s in DiveDetailSectionConfig.defaultSections)
            s.id == DiveDetailSectionId.incidents
                ? s.copyWith(visible: true)
                : s,
        ],
      ),
      previous: previous,
    );
    rowId = (await db.select(db.diverSettings).getSingle()).id;
    await ChangeLogRepository().settleAll();
    await clearLog(db);
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  /// Logs an edit of [column] on the diver's settings row from [oldValue],
  /// and returns its event id.
  Future<int> logEdit(String column, String oldValue) async {
    await db.customStatement(
      'INSERT INTO change_log_events (operation_id, table_name, record_id, '
      'action, changed_at, schema_version, settled) VALUES '
      "('op', 'diver_settings', ?, 'U', 1, "
      '${AppDatabase.currentSchemaVersion}, 1)',
      [rowId],
    );
    final event = (await logEvents(db)).last['id']! as int;
    await db.customStatement(
      'INSERT INTO change_log_fields (event_id, column_name, old_value, '
      'new_value) VALUES (?, ?, ?, NULL)',
      [event, column, oldValue],
    );
    return event;
  }

  bool shown(AppSettings s) =>
      s.diveDetailSections.shows(DiveDetailSectionId.incidents, gauge: false);

  test('reverting to a list from before Near-misses takes it off', () async {
    expect(await DiveIncidentsShownStore().read(), {'me'});

    final event = await logEdit('dive_detail_sections', _preFeatureList);
    await service.execute(
      await service.planField(event, 'dive_detail_sections'),
    );

    expect(await DiveIncidentsShownStore().read(), isEmpty);
    expect(shown((await settings.getSettingsForDiver('me'))!), isFalse);
  });

  // Two devices that each made the diver a row leave both after a sync, and
  // the settings are read from the newer one (issue #3343). A revert stamps
  // the row it writes, so a duplicate put back becomes the row read, and the
  // key follows its list.
  test('reverting a duplicate row makes it the one read, and the key '
      'follows it', () async {
    await db.customStatement(
      'INSERT INTO diver_settings (id, diver_id, created_at, updated_at) '
      "VALUES ('duplicate', 'me', 1, 1)",
    );
    await clearLog(db);
    rowId = 'duplicate';

    final event = await logEdit('dive_detail_sections', _preFeatureList);
    await service.execute(
      await service.planField(event, 'dive_detail_sections'),
    );

    expect(await DiveIncidentsShownStore().read(), isEmpty);
    expect(shown((await settings.getSettingsForDiver('me'))!), isFalse);
  });

  test('reverting another column leaves the key alone', () async {
    final event = await logEdit('dive_list_sort', 'old');
    await service.execute(await service.planField(event, 'dive_list_sort'));

    expect(await DiveIncidentsShownStore().read(), {'me'});
  });
}
