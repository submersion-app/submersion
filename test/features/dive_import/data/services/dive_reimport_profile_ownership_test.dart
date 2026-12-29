import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';

import '../../../../helpers/test_database.dart';

/// A resync replaces the series its file source owns, as a re-parse does:
/// every series naming that source, whatever computer it carries. A file
/// source's series gains a computer when a consolidation copies it as a
/// secondary, and keeps it when a split or Remove source makes that source
/// the dive's only one.
void main() {
  late AppDatabase db;
  late ProfileSeriesRepository series;
  const diveId = 'dive-1';
  const sourceId = 'src-file';
  final now = DateTime(2026, 12, 12);

  Future<void> addComputer(String id) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: id,
          name: id,
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  List<ProfileSample> samples(double depth) => [
    const ProfileSample(timestamp: 0, depth: 0),
    ProfileSample(timestamp: 60, depth: depth),
    const ProfileSample(timestamp: 120, depth: 0),
  ];

  setUp(() async {
    db = await setUpTestDatabase();
    series = ProfileSeriesRepository(
      database: db,
      syncRepository: SyncRepository(database: db),
    );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    await addComputer('comp-b');
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: sourceId,
            diveId: diveId,
            computerId: const Value('comp-b'),
            isPrimary: const Value(true),
            importedAt: DateTime.utc(2024),
            createdAt: DateTime.utc(2024),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<void> resync() => DiveReimportService(db: db).applyReimport(
    diveId: diveId,
    diveData: {
      'dateTime': DateTime(2026, 9, 1, 9),
      'profile': [
        {'timestamp': 0, 'depth': 0.0},
        {'timestamp': 60, 'depth': 18.0},
        {'timestamp': 120, 'depth': 0.0},
      ],
    },
    now: now,
  );

  test('replaces its own series that carries a computer, leaving one live '
      'profile', () async {
    await series.insertSeries(
      diveId: diveId,
      computerId: 'comp-b',
      sourceId: sourceId,
      samples: samples(17),
    );

    await resync();

    final rows = await series.getSeriesForDive(diveId);
    expect(rows, hasLength(1));
    expect(rows.single.isPrimary, isTrue);
    expect(rows.single.samples[1].depth, 18.0);
  });

  test('keeps a sourceless series of another computer, and lands beneath it '
      'when the diver made it live', () async {
    await addComputer('comp-y');
    final other = await series.insertSeries(
      diveId: diveId,
      computerId: 'comp-y',
      samples: samples(19),
    );
    await series.insertSeries(
      diveId: diveId,
      computerId: 'comp-b',
      sourceId: sourceId,
      isPrimary: false,
      samples: samples(17),
    );

    await resync();

    final rows = await series.getSeriesForDive(diveId);
    expect(rows, hasLength(2));
    expect(rows.where((s) => s.isPrimary).map((s) => s.id), [other]);
  });
}
