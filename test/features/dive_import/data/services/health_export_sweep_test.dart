import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/data/services/health_export_candidates.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/data/services/health_export_sweep.dart';
import 'package:submersion/features/dive_import/domain/entities/health_export_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

import '../../fakes/fake_health_export_service.dart';

/// A log of dives for one diver, with their versions and start dates.
class _Log {
  final dives =
      <
        String,
        ({String diverId, DateTime at, int version, bool planned, bool short})
      >{};
  final watchRecorded = <String>{};
  var divers = {'a', 'b'};
  final factsCalls = <String>[];
  final diveCalls = <String>[];

  void add(
    String id, {
    String diverId = 'a',
    DateTime? at,
    int version = 1,
    bool planned = false,
    bool short = false,
  }) => dives[id] = (
    diverId: diverId,
    at: at ?? DateTime.utc(2024, 6, 2),
    version: version,
    planned: planned,
    short: short,
  );

  /// Like the SQL: no planned dives, none an Apple Watch also recorded.
  Future<List<HealthExportCandidate>> candidates(
    String diverId,
    DateTime since,
  ) async => [
    for (final e in dives.entries)
      if (e.value.diverId == diverId &&
          !e.value.at.isBefore(since) &&
          !e.value.planned &&
          !watchRecorded.contains(e.key))
        (id: e.key, syncVersion: e.value.version),
  ];

  Future<Dive?> dive(String id) async {
    diveCalls.add(id);
    final d = dives[id];
    if (d == null) return null;
    return Dive(
      id: id,
      diverId: d.diverId,
      dateTime: d.at,
      isPlanned: d.planned,
      runtime: d.short ? null : const Duration(minutes: 40),
    );
  }

  Future<DiveExportFacts?> facts(String id) async {
    factsCalls.add(id);
    final d = dives[id];
    if (d == null) return null;
    return DiveExportFacts(
      syncVersion: d.version,
      recordedByAppleWatch: watchRecorded.contains(id),
      diverId: d.diverId,
    );
  }

  /// The batched read of the saved dives' facts, apart from [factsCalls]
  /// (the runner's own reads, dive by dive).
  Future<Map<String, DiveExportFacts>> savedFacts(Iterable<String> ids) async {
    final found = <String, DiveExportFacts>{};
    for (final id in ids) {
      final d = dives[id];
      if (d == null) continue;
      found[id] = DiveExportFacts(
        syncVersion: d.version,
        recordedByAppleWatch: watchRecorded.contains(id),
        diverId: d.diverId,
      );
    }
    return found;
  }
}

void main() {
  late FakeHealthExportService health;
  late HealthExportRecordStore records;
  late _Log log;
  late HealthExportSweep sweep;

  final since = DateTime.utc(2024, 6, 1);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    health = FakeHealthExportService();
    records = HealthExportRecordStore(await SharedPreferences.getInstance());
    log = _Log();
    sweep = HealthExportSweep(
      service: health,
      runner: HealthExportRunner(
        service: health,
        records: records,
        loadDive: log.dive,
        loadFacts: log.facts,
        diverExists: (id) async => log.divers.contains(id),
      ),
      records: records,
      loadCandidates: log.candidates,
      loadSavedFacts: log.savedFacts,
    );
  });

  test('saves new dives from the start date', () async {
    log
      ..add('new')
      ..add('older', at: DateTime.utc(2024, 5, 1))
      ..add('theirs', diverId: 'b');

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.saved, 1);
    expect(health.workouts.keys, ['new']);
  });

  test('saves earlier dives once the start date moves back', () async {
    log.add('older', at: DateTime.utc(2024, 5, 1));

    await sweep.run(diverId: 'a', since: DateTime.utc(2024, 4, 1));

    expect(health.workouts.keys, ['older']);
  });

  test('saves an edited dive again and leaves unchanged ones', () async {
    log
      ..add('edited')
      ..add('same');
    await sweep.run(diverId: 'a', since: since);
    log.add('edited', version: 2);

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.saved, 1);
    expect(health.saveCalls, ['edited', 'same', 'edited']);
    expect(health.workouts['edited']!.syncVersion, 2);
  });

  test(
    'energy denial keeps the dive due and lets later workouts through',
    () async {
      log
        ..add('energy')
        ..add('plain');
      health.failures['energy'] = 'energyNotAuthorized';
      final result = await sweep.run(diverId: 'a', since: since);
      expect(result.failed, 1);
      expect(result.notAllowed, isFalse);
      expect(health.workouts.keys, ['plain']);
      expect(records.recordFor('energy'), isNull);
      health.failures.clear();
      expect((await sweep.run(diverId: 'a', since: since)).saved, 1);
      expect(health.saveCalls, ['energy', 'plain', 'energy']);
    },
  );

  test('keeps going after a dive Health refuses', () async {
    log
      ..add('bad', at: DateTime.utc(2024, 6, 2))
      ..add('good', at: DateTime.utc(2024, 6, 3));
    health.failures['bad'] = 'saveFailed';

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.failed, 1);
    expect(result.saved, 1);
    expect(records.recordFor('bad'), isNull);
  });

  test('skips a dive Health must not hold, once per version', () async {
    log.add('short', short: true);

    final first = await sweep.run(diverId: 'a', since: since);
    final second = await sweep.run(diverId: 'a', since: since);

    expect(first.skipped, 1);
    expect(second.skipped, 0);
    expect(log.factsCalls, ['short']);
    expect(health.saveCalls, isEmpty);

    log.add('short', version: 2);
    final third = await sweep.run(diverId: 'a', since: since);
    expect(third.saved, 1);
  });

  test('deletes the workout of a saved dive that became planned', () async {
    log.add('d1');
    await sweep.run(diverId: 'a', since: since);
    log.add('d1', version: 2, planned: true);

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.removed, 1);
    expect(result.saved, 0);
    expect(health.workouts, isEmpty);
    expect(records.recordFor('d1'), isNull);
  });

  test('deletes the workout of a saved dive merged with its Apple Watch '
      'recording', () async {
    log.add('d1');
    await sweep.run(diverId: 'a', since: since);
    log
      ..add('d1', version: 2)
      ..watchRecorded.add('d1');

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.removed, 1);
    expect(health.deleteCalls, ['d1']);
    expect(records.recordFor('d1'), isNull);
  });

  test('deletes the workout of a saved dive moved to another diver', () async {
    log.add('d1');
    await sweep.run(diverId: 'a', since: since);
    log.add('d1', diverId: 'b', version: 2);

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.removed, 1);
    expect(health.saveCalls, ['d1']);
    expect(health.deleteCalls, ['d1']);
    expect(records.recordFor('d1'), isNull);
  });

  test('saves a dive moved to another diver once the switch is bound to '
      'that diver', () async {
    log.add('d1');
    await sweep.run(diverId: 'a', since: since);
    log.add('d1', diverId: 'b', version: 2);
    await sweep.run(diverId: 'a', since: since);

    final result = await sweep.run(diverId: 'b', since: since);

    expect(result.saved, 1);
    expect(health.workouts['d1']!.syncVersion, 2);
  });

  test('keeps the workouts of a diver profile merged into another, even '
      'before the switch learns of it', () async {
    log.add('d1');
    await sweep.run(diverId: 'a', since: since);
    log
      ..add('d1', diverId: 'b', version: 2)
      ..divers = {'b'};

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.removed, 0);
    expect(health.deleteCalls, isEmpty);
    expect(records.recordFor('d1'), isNotNull);
  });

  test('leaves unchanged saved dives before a later start date to the '
      'batched read', () async {
    log.add('old', at: DateTime.utc(2024, 6, 2));
    await sweep.run(diverId: 'a', since: since);
    log.factsCalls.clear();

    final result = await sweep.run(
      diverId: 'a',
      since: DateTime.utc(2024, 7, 1),
    );

    expect(result.saved + result.removed, 0);
    expect(log.factsCalls, isEmpty);
  });

  test('leaves the workout of an unchanged dive before a later start date, '
      'without counting it saved', () async {
    log.add('old', at: DateTime.utc(2024, 6, 2));
    await sweep.run(diverId: 'a', since: since);

    final result = await sweep.run(diverId: 'a', since: DateTime.utc(2024, 7));

    expect(result.saved, 0);
    expect(result.removed, 0);
    expect(health.workouts.keys, ['old']);
  });

  test('never asks for permission, and stops without it', () async {
    log.add('new');
    health.authorized = false;

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.notAllowed, isTrue);
    expect(health.authorizationRequests, 0);
    expect(health.saveCalls, isEmpty);
  });

  test('deletes the workouts of deleted dives', () async {
    log.add('kept');
    await records.save(
      HealthExportRecord(
        diveId: 'gone',
        workoutUuid: 'w',
        syncVersion: 1,
        exportedAt: DateTime.utc(2024),
      ),
    );

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.removed, 1);
    expect(health.deleteCalls, ['gone']);
    expect(records.recordFor('gone'), isNull);
  });

  test('deletes even with the switch off', () async {
    await records.save(
      HealthExportRecord(
        diveId: 'gone',
        workoutUuid: 'w',
        syncVersion: 1,
        exportedAt: DateTime.utc(2024),
      ),
    );

    final result = await sweep.run();

    expect(result.removed, 1);
    expect(health.saveCalls, isEmpty);
  });

  group('with the switch off', () {
    setUp(() async {
      log.add('d1');
      await sweep.run(diverId: 'a', since: since);
      log.diveCalls.clear();
    });

    test('deletes the workout of a saved dive that became planned', () async {
      log.add('d1', version: 2, planned: true);

      final result = await sweep.run();

      expect(result.removed, 1);
      expect(health.workouts, isEmpty);
      expect(records.recordFor('d1'), isNull);
    });

    test('deletes the workout of a saved dive merged with its Apple Watch '
        'recording', () async {
      log
        ..add('d1', version: 2)
        ..watchRecorded.add('d1');

      final result = await sweep.run();

      expect(result.removed, 1);
      expect(health.workouts, isEmpty);
      expect(log.diveCalls, isEmpty);
    });

    test(
      'deletes the workout of a saved dive moved to another diver',
      () async {
        log.add('d1', diverId: 'b', version: 2);

        final result = await sweep.run();

        expect(result.removed, 1);
        expect(health.workouts, isEmpty);
        expect(records.recordFor('d1'), isNull);
      },
    );

    test(
      'never saves an edited dive, and checks it once per version',
      () async {
        log.add('d1', version: 2);

        final first = await sweep.run();
        final second = await sweep.run();

        expect(first.removed + first.saved, 0);
        expect(second.removed + second.saved, 0);
        expect(health.saveCalls, ['d1']);
        expect(health.workouts['d1']!.syncVersion, 1);
        expect(log.diveCalls, ['d1']);
      },
    );

    test('leaves an unchanged dive to the batched read', () async {
      log.factsCalls.clear();

      final result = await sweep.run();

      expect(result.removed, 0);
      expect(health.workouts.keys, ['d1']);
      expect(log.factsCalls, isEmpty);
      expect(log.diveCalls, isEmpty);
    });

    test('keeps the workouts of a diver profile merged into another', () async {
      log
        ..add('d1', diverId: 'b', version: 2)
        ..divers = {'b'};

      final result = await sweep.run();

      expect(result.removed, 0);
      expect(health.workouts.keys, ['d1']);
    });
  });

  test('reports progress', () async {
    log
      ..add('a1', at: DateTime.utc(2024, 6, 2))
      ..add('a2', at: DateTime.utc(2024, 6, 3));
    final progress = <(int, int)>[];

    await sweep.run(
      diverId: 'a',
      since: since,
      onProgress: (done, total) => progress.add((done, total)),
    );

    expect(progress, [(0, 2), (1, 2), (2, 2)]);
  });

  test('does nothing without Apple Health', () async {
    log.add('new');
    health.available = false;

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.saved, 0);
    expect(health.saveCalls, isEmpty);
  });

  test('keeps the record of a workout Health would not delete', () async {
    health.deleteFailures.add('gone');
    await records.save(
      HealthExportRecord(
        diveId: 'gone',
        workoutUuid: 'w',
        syncVersion: 1,
        exportedAt: DateTime.utc(2024),
      ),
    );

    final result = await sweep.run();

    expect(result.removed, 0);
    expect(health.deleteCalls, ['gone']);
    expect(records.recordFor('gone'), isNotNull);
    health.deleteFailures.clear();
    expect((await sweep.run()).removed, 1);
    expect(records.recordFor('gone'), isNull);
    expect(health.deleteCalls, ['gone', 'gone']);
  });

  test('stops when Health withdraws permission partway', () async {
    log
      ..add('a1', at: DateTime.utc(2024, 6, 2))
      ..add('a2', at: DateTime.utc(2024, 6, 3))
      ..add('a3', at: DateTime.utc(2024, 6, 4));
    health.failures['a2'] = 'notAuthorized';

    final result = await sweep.run(diverId: 'a', since: since);

    expect(result.notAllowed, isTrue);
    expect(result.saved, 1);
    expect(health.saveCalls, ['a1', 'a2']);
    final reread = HealthExportRecordStore(
      await SharedPreferences.getInstance(),
    );
    expect(reread.recordFor('a1'), isNotNull);
  });

  test('reports nothing done when reading the log fails', () async {
    final failing = HealthExportSweep(
      service: health,
      runner: HealthExportRunner(
        service: health,
        records: records,
        loadDive: log.dive,
        loadFacts: log.facts,
        diverExists: (id) async => log.divers.contains(id),
      ),
      records: records,
      loadCandidates: (_, _) async => throw StateError('database closed'),
      loadSavedFacts: log.savedFacts,
    );

    final result = await failing.run(diverId: 'a', since: since);

    expect(result.saved, 0);
    expect(result.notAllowed, isFalse);
    expect(health.saveCalls, isEmpty);
  });
}
