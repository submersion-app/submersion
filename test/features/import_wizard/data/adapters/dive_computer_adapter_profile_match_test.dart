import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide DiveComputer;
import 'package:submersion/features/dive_computer/data/services/dive_import_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_import/domain/services/dive_matcher.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart'
    hide DiveMatchResult;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_profile_match_finder.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/services/dive_profile_matcher.dart';
import 'package:submersion/features/import_wizard/data/adapters/dive_computer_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';

import '../../../../helpers/profile_match_fixtures.dart';
import '../../../../helpers/test_database.dart';

/// A download from a second computer whose clock is wrong (issue #6392),
/// against a real database.
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late DiveComputerRepository computers;
  late DiveComputer nerd;

  const diverId = 'diver-1';
  final start = DateTime.utc(2026, 7, 1, 9);

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    computers = DiveComputerRepository();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: diverId,
            name: 'Test Diver',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    nerd = await computers.createComputer(
      DiveComputer.create(
        id: 'nerd',
        name: 'Nerd 2',
        diverId: diverId,
      ).copyWith(model: 'Nerd 2'),
    );
    await dives.createDive(
      recordedDive(
        'logged',
        start,
        recordDive(reefDive),
        model: 'Petrel 3',
        diverId: diverId,
      ),
    );
  });
  tearDown(tearDownTestDatabase);

  DownloadedDive downloaded(DateTime at, List<DepthReading> readings) =>
      DownloadedDive(
        startTime: at,
        durationSeconds: readings.last.seconds,
        maxDepth: 22,
        profile: [
          for (final r in readings)
            ProfileSample(timeSeconds: r.seconds, depth: r.depth),
        ],
      );

  DiveComputerAdapter adapterFor(
    List<DownloadedDive> downloads, {
    DiveProfileMatchFinder Function()? finder = DiveProfileMatchFinder.new,
  }) => DiveComputerAdapter(
    importService: DiveImportService(
      repository: computers,
      diveRepository: dives,
    ),
    computerRepository: computers,
    diveRepository: dives,
    consolidationService: DiveConsolidationService(dives),
    diverId: diverId,
    knownComputer: nerd,
    profileMatchFinder: finder,
  )..setDownloadedDives(downloads);

  Future<Map<int, DiveMatchResult>> check(DiveComputerAdapter adapter) async {
    final bundle = await adapter.checkDuplicates(await adapter.buildBundle());
    return bundle.groups[ImportEntityType.dives]!.matchResults!;
  }

  final late68 = start.add(const Duration(minutes: 68));

  test('the dive is suggested with the clock difference, and merging puts '
      'the recording on the logged dive\'s timeline', () async {
    final adapter = adapterFor([
      downloaded(late68, recordDive(reefDive, ripple: 0.2, lead: 120)),
    ]);
    final bundle = await adapter.checkDuplicates(await adapter.buildBundle());
    final match = bundle.groups[ImportEntityType.dives]!.matchResults![0]!;
    expect(match.diveId, 'logged');
    expect(match.isProfileMatch, isTrue);
    // The two minutes at the surface are no clock error.
    expect(match.profileClockOffset!.inSeconds, closeTo(70 * 60, 15));

    final result = await adapter.performImport(
      bundle,
      {
        ImportEntityType.dives: {0},
      },
      {
        ImportEntityType.dives: {0: DuplicateAction.consolidate},
      },
    );
    expect(result.consolidatedCount, 1);
    final kept = (await db.select(db.dives).get()).single;
    expect(kept.id, 'logged');
    expect(kept.entryTime, start.millisecondsSinceEpoch);
    final second = (await ProfileSeriesRepository().getSeriesForDive(
      'logged',
    )).singleWhere((s) => !s.isPrimary);
    expect(second.samples.first.timestamp, closeTo(-120, 15));
  });

  test('without a finder only the time based checks run', () async {
    final adapter = adapterFor([
      downloaded(late68, recordDive(reefDive, ripple: 0.2)),
    ], finder: null);
    expect(await check(adapter), isEmpty);
  });

  test('a download minutes apart keeps its time based match', () async {
    final matches = await check(
      adapterFor([
        downloaded(
          start.add(const Duration(minutes: 2)),
          recordDive(reefDive, ripple: 0.2),
        ),
      ]),
    );
    expect(matches[0]!.diveId, 'logged');
    expect(matches[0]!.isProfileMatch, isFalse);
  });

  test('a dive another download stands for is not suggested again', () async {
    final matches = await check(
      adapterFor([
        downloaded(start, recordDive(reefDive, ripple: 0.2)),
        downloaded(late68, recordDive(reefDive, ripple: 0.25)),
      ]),
    );
    expect(matches.keys, [0]);
  });

  group('a clock one dive ahead', () {
    final later = start.add(const Duration(hours: 1));

    setUp(
      () => dives.createDive(
        recordedDive(
          'later',
          later,
          recordDive(wallDive),
          model: 'Petrel 3',
          diverId: diverId,
        ),
      ),
    );

    test('each download gets the dive its profile fits', () async {
      final matches = await check(
        adapterFor([
          downloaded(later, recordDive(reefDive, ripple: 0.2)),
          downloaded(
            later.add(const Duration(hours: 1)),
            recordDive(wallDive, ripple: 0.2),
          ),
        ]),
      );
      expect(matches.map((i, m) => MapEntry(i, m.diveId)), {
        0: 'logged',
        1: 'later',
      });
      for (final match in matches.values) {
        expect(match.isProfileMatch, isTrue);
        expect(match.profileClockOffset!.inSeconds, closeTo(3600, 15));
      }
    });

    test('a dive the log lacks gives up the one it only matched by '
        'time', () async {
      await dives.bulkDeleteDives(['logged']);
      final adapter = adapterFor([
        downloaded(later, recordDive(reefDive, ripple: 0.2)),
        downloaded(
          later.add(const Duration(hours: 1)),
          recordDive(wallDive, ripple: 0.2),
        ),
      ]);
      final bundle = await adapter.checkDuplicates(await adapter.buildBundle());
      final group = bundle.groups[ImportEntityType.dives]!;
      expect(group.matchResults!.map((i, m) => MapEntry(i, m.diveId)), {
        1: 'later',
      });
      expect(group.duplicateIndices, {1});
    });

    test('a match by time stays when no profile fits better', () async {
      await dives.bulkDeleteDives(['logged']);
      final matches = await check(
        adapterFor([downloaded(later, recordDive(reefDive, ripple: 0.2))]),
      );
      expect(matches[0]!.diveId, 'later');
      expect(matches[0]!.isProfileMatch, isFalse);
    });
  });

  test('two downloads that fit one dive equally well get none', () async {
    final matches = await check(
      adapterFor([
        downloaded(late68, recordDive(reefDive, ripple: 0.2)),
        downloaded(
          start.subtract(const Duration(minutes: 70)),
          recordDive(reefDive, ripple: 0.25),
        ),
      ]),
    );
    expect(matches, isEmpty);
  });

  test('a search that fails leaves the dive a new one', () async {
    final matches = await check(
      adapterFor([
        downloaded(late68, recordDive(reefDive)),
      ], finder: _BrokenFinder.new),
    );
    expect(matches, isEmpty);
  });
}

class _BrokenFinder extends DiveProfileMatchFinder {
  @override
  Future<DiveProfileMatch?> findForDownload({
    required DateTime start,
    required Iterable<DepthReading> readings,
    required Object recorder,
    String? diverId,
  }) => throw StateError('broken');
}
