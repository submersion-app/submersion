import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_profile_match_finder.dart';
import 'package:submersion/features/dive_log/domain/services/dive_profile_matcher.dart';
import 'package:submersion/features/dive_log/domain/services/recorder_identity.dart';

import '../../../../helpers/profile_match_fixtures.dart';
import '../../../../helpers/test_database.dart';

/// The search of issue #6392 over stored dives.
void main() {
  late AppDatabase db;
  late DiveRepository dives;

  final start = DateTime.utc(2026, 5, 3, 10);
  const nerd = RecorderIdentity(model: 'Nerd 2', serial: '77');

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
  });
  tearDown(tearDownTestDatabase);

  Future<void> log(
    String id,
    DateTime at,
    List<DepthReading> readings, {
    String? model = 'Petrel 3',
    String? serial,
  }) => dives.createDive(
    recordedDive(id, at, readings, model: model, serial: serial),
  );

  Future<DiveProfileMatch?> download(
    DateTime at, {
    List<DepthReading>? readings,
    RecorderIdentity recorder = nerd,
  }) => DiveProfileMatchFinder().findForDownload(
    start: at,
    readings: readings ?? recordDive(reefDive, ripple: 0.2),
    recorder: recorder,
  );

  test('a clock more than an hour behind still finds the dive', () async {
    await log('logged', start, recordDive(reefDive));
    final match = await download(
      start.subtract(const Duration(hours: 1, minutes: 8)),
    );
    expect(match?.diveId, 'logged');
    expect(match!.clockOffsetSeconds, closeTo(-4080, 15));
  });

  test('a later recording start is not taken for a clock error', () async {
    await log('logged', start, recordDive(reefDive, lead: 600));
    final match = await download(start.add(const Duration(minutes: 10)));
    expect(match!.clockOffsetSeconds, closeTo(0, 15));
  });

  test('outside two hours nothing is searched', () async {
    await log('logged', start, recordDive(reefDive));
    expect(
      await download(start.add(const Duration(hours: 2, minutes: 1))),
      isNull,
    );
  });

  test('a similar dive of the same day is not suggested', () async {
    await log('logged', start, recordDive(wallDive));
    expect(await download(start.add(const Duration(hours: 1))), isNull);
  });

  test('of two equally good fits none is chosen', () async {
    await log('a', start, recordDive(reefDive));
    await log(
      'b',
      start.add(const Duration(minutes: 90)),
      recordDive(reefDive, ripple: 0.1),
    );
    expect(await download(start.add(const Duration(minutes: 45))), isNull);
  });

  test('dives without a profile and short downloads match nothing', () async {
    await log('logged', start, recordDive(reefDive));
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'bare',
            diveDateTime: start.millisecondsSinceEpoch,
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    expect(await DiveProfileMatchFinder().findForDive('bare'), isNull);
    expect(await download(start, readings: const []), isNull);
    expect(
      await download(
        start,
        readings: recordDive(const [(0, 0), (1, 5), (4, 5), (5, 0)]),
      ),
      isNull,
    );
  });

  test('a dive of the same computer is never suggested', () async {
    await log('logged', start, recordDive(reefDive), model: 'Nerd 2');
    final at = start.add(const Duration(hours: 1));
    expect(await download(at), isNull);
    await (db.update(db.dives)..where((d) => d.id.equals('logged'))).write(
      const DivesCompanion(
        diveComputerModel: Value('Nerd 2'),
        diveComputerSerial: Value('78'),
      ),
    );
    expect((await download(at))?.diveId, 'logged');
  });

  test('a dive already holding the computer as a source is left out', () async {
    await log('logged', start, recordDive(reefDive));
    final at = start.add(const Duration(hours: 1));
    expect((await download(at))?.diveId, 'logged');
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'second',
            diveId: 'logged',
            computerModel: const Value('Nerd 2'),
            computerSerial: const Value('77'),
            importedAt: start,
            createdAt: start,
          ),
        );
    expect(await download(at), isNull);
  });

  test('one recording stored twice is no pair, whatever its model', () async {
    await log('a', start, recordDive(reefDive), model: null);
    final later = start.add(const Duration(hours: 1));
    await log('b', later, recordDive(reefDive), model: null);
    expect(await DiveProfileMatchFinder().findForDive('a'), isNull);
    await dives.bulkDeleteDives(['b']);
    await log('c', later, recordDive(reefDive), model: 'Nerd 2');
    expect(await DiveProfileMatchFinder().findForDive('a'), isNull);
  });

  test('sensors that differ by a constant ratio are no copy', () async {
    // Fresh against salt water: nothing is left once the ratio is out.
    final other = recordDive(reefDive, scale: 1.03);
    final later = start.add(const Duration(hours: 1));
    await log('a', start, recordDive(reefDive));
    expect((await download(later, readings: other))?.diveId, 'a');

    await log('b', later, other, model: 'Nerd 2');
    expect((await DiveProfileMatchFinder().findForDive('a'))?.diveId, 'b');
    expect((await DiveProfileMatchFinder().findForDive('b'))?.diveId, 'a');
  });

  test('a logged pair needs both computers named', () async {
    // Coarser depths, as a second app may store them: not sample for sample
    // the same, and nothing says another computer recorded it.
    await log('a', start, recordDive(reefDive), model: null);
    final later = start.add(const Duration(hours: 1));
    final copy = recordDive(reefDive, ripple: 0.2);
    await log('b', later, copy, model: null);
    expect(await DiveProfileMatchFinder().findForDive('a'), isNull);
    expect(await DiveProfileMatchFinder().findForDive('b'), isNull);

    await dives.bulkDeleteDives(['b']);
    await log('c', later, copy, model: 'Nerd 2');
    expect(await DiveProfileMatchFinder().findForDive('a'), isNull);
    expect(await DiveProfileMatchFinder().findForDive('c'), isNull);
  });

  test('a download still finds a logged dive that names no computer', () async {
    await log('logged', start, recordDive(reefDive), model: null);
    final match = await download(start.add(const Duration(hours: 1)));
    expect(match?.diveId, 'logged');
  });

  test('logged pairs find each other, with opposite clock offsets', () async {
    await log('a', start, recordDive(reefDive));
    await log(
      'b',
      start.add(const Duration(minutes: 62)),
      recordDive(reefDive, ripple: 0.2),
      model: 'Nerd 2',
    );
    await log(
      'c',
      start.add(const Duration(minutes: 110)),
      recordDive(wallDive),
      model: 'Nerd 2',
    );
    final finder = DiveProfileMatchFinder();
    final fromA = await finder.findForDive('a');
    final fromB = await finder.findForDive('b');
    expect(fromA?.diveId, 'b');
    expect(fromB?.diveId, 'a');
    expect(fromB!.clockOffsetSeconds, closeTo(3720, 15));
    expect(fromA!.clockOffsetSeconds, closeTo(-3720, 15));
    expect(await finder.findForDive('c'), isNull);
  });

  test('a dive two others fit equally well is left to the diver', () async {
    await log('a', start, recordDive(reefDive));
    for (final (id, minutes) in [('b', 50), ('c', 100)]) {
      await log(
        id,
        start.add(Duration(minutes: minutes)),
        recordDive(reefDive, ripple: 0.2),
        model: 'Nerd 2',
      );
    }
    final finder = DiveProfileMatchFinder();
    for (final id in ['a', 'b', 'c']) {
      expect(await finder.findForDive(id), isNull, reason: id);
    }
  });
}
