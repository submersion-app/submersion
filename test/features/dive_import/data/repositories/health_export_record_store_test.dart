import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

HealthExportRecord _record(String diveId, int version) => HealthExportRecord(
  diveId: diveId,
  workoutUuid: 'uuid-$diveId',
  syncVersion: version,
  exportedAt: DateTime.utc(2024, 7, 1),
);

void main() {
  Future<HealthExportRecordStore> store([
    Map<String, Object> initial = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(initial);
    return HealthExportRecordStore(await SharedPreferences.getInstance());
  }

  test('reads back what it saved', () async {
    final records = await store();
    await records.save(_record('a', 1));
    await records.save(_record('b', 2));
    await records.save(_record('a', 3));

    expect(records.recordFor('a'), _record('a', 3));
    expect(records.all().keys, unorderedEquals(['a', 'b']));
  });

  test('removes one record', () async {
    final records = await store();
    await records.save(_record('a', 1));
    await records.save(_record('b', 2));

    await records.remove('a');

    expect(records.all().keys, ['b']);
  });

  test('reads nothing from a corrupt entry', () async {
    final records = await store({SettingsKeys.healthExportRecords: 'not json'});

    expect(records.all(), isEmpty);
  });

  test('skips entries it cannot read', () async {
    final records = await store({
      SettingsKeys.healthExportRecords:
          '{"a":{"workoutUuid":"u","syncVersion":1,"exportedAt":0},"b":7}',
    });

    expect(records.all().keys, ['a']);
  });
}
