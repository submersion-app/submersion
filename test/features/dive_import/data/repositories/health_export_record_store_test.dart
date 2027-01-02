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

class _RejectedWrite implements SharedPreferences {
  @override
  Future<bool> setInt(String key, int value) async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<HealthExportRecordStore> store([
    Map<String, Object> initial = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(initial);
    return HealthExportRecordStore(await SharedPreferences.getInstance());
  }

  test(
    'a conflict reservation survives a restart before the batch flushes',
    () async {
      final records = await store();
      await records.deferWrites(() async {
        await records.save(_record('a', 1));
        await records.reserveVersion('a', 3);
        final reopened = HealthExportRecordStore(
          await SharedPreferences.getInstance(),
        );
        expect(reopened.recordFor('a'), isNull);
        expect(reopened.versionFloor('a'), 3);
        expect(reopened.versionFloor('b'), 0);
      });
      await records.remove('a');
      expect(records.versionFloor('a'), 0);
    },
  );

  test(
    'a failed reservation prevents reuse of a conflicting version',
    () async {
      await expectLater(
        HealthExportRecordStore(_RejectedWrite()).reserveVersion('a', 3),
        throwsStateError,
      );
    },
  );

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

  test('remembers a skipped dive with its version', () async {
    final records = await store();
    await records.skip('a', 5);

    expect(records.skippedVersion('a'), 5);
    expect(records.skippedVersion('b'), isNull);
    expect(records.all(), isEmpty);
    final reread = HealthExportRecordStore(
      await SharedPreferences.getInstance(),
    );
    expect(reread.skippedVersion('a'), 5);
    expect(reread.all(), isEmpty);
  });

  test('forgets the skip once the dive is saved or removed', () async {
    final records = await store();
    await records.skip('a', 5);
    await records.skip('b', 5);

    await records.save(_record('a', 6));
    await records.remove('b');

    expect(records.skippedVersion('a'), isNull);
    expect(records.skippedVersion('b'), isNull);
    expect(records.recordFor('a'), _record('a', 6));
  });

  test('writes once when the deferred work ends', () async {
    final records = await store();
    final prefs = await SharedPreferences.getInstance();

    await records.deferWrites(() async {
      await records.save(_record('a', 1));
      await records.skip('b', 2);
      expect(records.recordFor('a'), _record('a', 1));
      expect(prefs.getString(SettingsKeys.healthExportRecords), isNull);
    });

    final reread = HealthExportRecordStore(prefs);
    expect(reread.recordFor('a'), _record('a', 1));
    expect(reread.skippedVersion('b'), 2);
  });

  test('writes what it has when the deferred work throws', () async {
    final records = await store();

    await expectLater(
      records.deferWrites(() async {
        await records.save(_record('a', 1));
        throw StateError('stopped');
      }),
      throwsStateError,
    );

    final reread = HealthExportRecordStore(
      await SharedPreferences.getInstance(),
    );
    expect(reread.recordFor('a'), _record('a', 1));
  });
}
