import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../fakes/fake_health_export_service.dart';

void main() {
  late FakeHealthExportService health;
  late HealthExportRecordStore records;
  late Map<String, Dive> dives;
  late Map<String, DiveExportFacts> facts;
  late HealthExportRunner runner;
  late List<String> loads;

  final now = DateTime.utc(2024, 7, 1, 12);

  Dive dive(String id, {bool isPlanned = false}) => Dive(
    id: id,
    dateTime: DateTime.utc(2024, 6, 1, 10),
    runtime: const Duration(minutes: 45),
    isPlanned: isPlanned,
    profile: const [DiveProfilePoint(timestamp: 60, depth: 10)],
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    health = FakeHealthExportService();
    records = HealthExportRecordStore(await SharedPreferences.getInstance());
    loads = [];
    dives = {'d1': dive('d1')};
    facts = {
      'd1': const DiveExportFacts(
        syncVersion: 100,
        recordedByAppleWatch: false,
      ),
    };
    runner = HealthExportRunner(
      service: health,
      records: records,
      loadDive: (id) async {
        loads.add(id);
        return dives[id];
      },
      loadFacts: (id) async => facts[id],
      clock: () => now,
    );
  });

  test('records the diver the dive was saved for', () async {
    facts['d1'] = const DiveExportFacts(
      syncVersion: 100,
      recordedByAppleWatch: false,
      diverId: 'ann',
    );

    await runner.exportDive('d1');

    expect(records.recordFor('d1')!.diverId, 'ann');
  });

  test('saves a dive and records the workout', () async {
    expect(await runner.exportDive('d1'), HealthExportOutcome.saved);

    expect(health.workouts['d1']!.syncVersion, 100);
    expect(health.workouts['d1']!.depth.single.value, 10);
    expect(
      records.recordFor('d1'),
      HealthExportRecord(
        diveId: 'd1',
        workoutUuid: 'workout-d1-100',
        syncVersion: 100,
        exportedAt: now,
      ),
    );
  });

  test('deletes the workout of a saved dive now another diver\'s', () async {
    facts['d1'] = const DiveExportFacts(
      syncVersion: 100,
      recordedByAppleWatch: false,
      diverId: 'ann',
    );
    await runner.exportDive('d1', diverId: 'ann');
    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: false,
      diverId: 'bob',
    );

    expect(
      await runner.exportDive('d1', diverId: 'ann'),
      HealthExportOutcome.removed,
    );
    expect(health.deleteCalls, ['d1']);
    expect(records.recordFor('d1'), isNull);
    expect(records.skippedVersion('d1'), isNull);
    expect(health.saveCalls, ['d1']);
  });

  test('keeps the workout of a dive whose diver profile was merged into '
      'another', () async {
    final merged = HealthExportRunner(
      service: health,
      records: records,
      loadDive: (id) async => dives[id],
      loadFacts: (id) async => facts[id],
      diverExists: (id) async => id != 'ann',
    );
    facts['d1'] = const DiveExportFacts(
      syncVersion: 100,
      recordedByAppleWatch: false,
      diverId: 'ann',
    );
    await merged.exportDive('d1', diverId: 'ann');
    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: false,
      diverId: 'bob',
    );

    expect(
      await merged.exportDive('d1', diverId: 'ann'),
      HealthExportOutcome.upToDate,
    );
    expect(await merged.releaseIfUnheld('d1'), HealthExportOutcome.upToDate);
    expect(health.deleteCalls, isEmpty);
    expect(records.recordFor('d1'), isNotNull);
  });

  test('saves a dive of any diver when no diver is given', () async {
    facts['d1'] = const DiveExportFacts(
      syncVersion: 100,
      recordedByAppleWatch: false,
      diverId: 'bob',
    );

    expect(await runner.exportDive('d1'), HealthExportOutcome.saved);
  });

  test('leaves a dive saved at its current version alone', () async {
    await runner.exportDive('d1');

    expect(await runner.exportDive('d1'), HealthExportOutcome.upToDate);
    expect(health.saveCalls, ['d1']);
  });

  test('saves an edited dive with its new version', () async {
    await runner.exportDive('d1');
    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: false,
    );

    expect(await runner.exportDive('d1'), HealthExportOutcome.saved);
    expect(health.workouts['d1']!.syncVersion, 200);
    expect(records.recordFor('d1')!.syncVersion, 200);
  });

  test('sends nothing for a dive Health must not hold', () async {
    dives['d1'] = dive('d1', isPlanned: true);

    expect(await runner.exportDive('d1'), HealthExportOutcome.notExportable);
    facts['d1'] = const DiveExportFacts(
      syncVersion: 100,
      recordedByAppleWatch: true,
    );
    dives['d1'] = dive('d1');
    expect(await runner.exportDive('d1'), HealthExportOutcome.notExportable);

    expect(health.saveCalls, isEmpty);
    expect(health.authorizationRequests, 0);
    expect(records.all(), isEmpty);
  });

  test('does not reload a dive it skipped until it changes', () async {
    dives['d1'] = dive('d1', isPlanned: true);
    await runner.exportDive('d1');

    expect(await runner.exportDive('d1'), HealthExportOutcome.notExportable);
    expect(loads, ['d1']);

    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: false,
    );
    dives['d1'] = dive('d1');
    expect(await runner.exportDive('d1'), HealthExportOutcome.saved);
    expect(loads, ['d1', 'd1']);
  });

  test('deletes the workout of a saved dive that became planned', () async {
    await runner.exportDive('d1');
    dives['d1'] = dive('d1', isPlanned: true);
    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: false,
    );

    expect(await runner.exportDive('d1'), HealthExportOutcome.removed);
    expect(health.deleteCalls, ['d1']);
    expect(health.workouts, isEmpty);
    expect(records.recordFor('d1'), isNull);
    expect(records.skippedVersion('d1'), 200);
  });

  test('deletes the workout of a saved dive merged with its watch '
      'recording, without loading it', () async {
    await runner.exportDive('d1');
    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: true,
    );

    expect(await runner.exportDive('d1'), HealthExportOutcome.removed);
    expect(health.workouts, isEmpty);
    expect(records.recordFor('d1'), isNull);
    expect(loads, ['d1']);
  });

  test('keeps the record when Health will not delete the workout', () async {
    await runner.exportDive('d1');
    health.deleteFailures.add('d1');
    facts['d1'] = const DiveExportFacts(
      syncVersion: 200,
      recordedByAppleWatch: true,
    );

    expect(await runner.exportDive('d1'), HealthExportOutcome.failed);
    expect(records.recordFor('d1')!.syncVersion, 100);
    expect(records.skippedVersion('d1'), isNull);
  });

  test('reports a device without Apple Health', () async {
    health.available = false;

    expect(await runner.exportDive('d1'), HealthExportOutcome.unavailable);
    expect(health.saveCalls, isEmpty);
  });

  test('reports a refused permission', () async {
    health.authorized = false;

    expect(await runner.exportDive('d1'), HealthExportOutcome.denied);
    expect(health.saveCalls, isEmpty);
  });

  test('only checks the permission when told not to ask', () async {
    health.authorized = false;

    expect(
      await runner.exportDive('d1', prompt: false),
      HealthExportOutcome.denied,
    );
    expect(health.authorizationRequests, 0);
  });

  test('reports a refused save without recording it', () async {
    health.failures['d1'] = 'saveFailed';

    expect(await runner.exportDive('d1'), HealthExportOutcome.failed);
    expect(records.all(), isEmpty);
  });

  test('reports a save refused for permission as denied', () async {
    health.failures['d1'] = 'notAuthorized';

    expect(await runner.exportDive('d1'), HealthExportOutcome.denied);
  });

  test('reports a missing dive', () async {
    expect(await runner.exportDive('gone'), HealthExportOutcome.failed);
  });

  test('never throws', () async {
    final throwing = HealthExportRunner(
      service: health,
      records: records,
      loadDive: (_) async => throw StateError('database closed'),
      loadFacts: (id) async => facts[id],
    );

    expect(await throwing.exportDive('d1'), HealthExportOutcome.failed);
  });
}
