import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_source_removal_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_split_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/domain/services/safety_review_service.dart';

import '../../../../helpers/test_database.dart';

/// A source leaving a dive (Split, Remove source): the dive it lands on, and
/// the dive it leaves when the next source is promoted, take that source's
/// OTU as they take its CNS; a hand-set mark stays only on a value the
/// promotion kept; and the stored safety review goes whenever the samples it
/// graded leave.
void main() {
  late AppDatabase db;
  late SafetyFindingsRepository findings;
  final baseTime = DateTime.utc(2026, 5, 7, 14, 6).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    findings = SafetyFindingsRepository(
      db: db,
      syncRepository: SyncRepository(),
    );
    for (final id in ['dc-a', 'dc-b']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: Value(baseTime),
              updatedAt: Value(baseTime),
            ),
          );
    }
    // The dive shows dc-a's recording.
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(baseTime),
            computerId: const Value('dc-a'),
            entryTime: Value(baseTime),
            exitTime: Value(baseTime + 56 * 60 * 1000),
            maxDepth: const Value(21.7),
            avgDepth: const Value(15.0),
            waterTemp: const Value(24.0),
            cnsEnd: const Value(30.0),
            otu: const Value(40.0),
            createdAt: Value(baseTime),
            updatedAt: Value(baseTime),
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-a'),
            diveId: const Value('dive-1'),
            computerId: const Value('dc-a'),
            isPrimary: const Value(true),
            maxDepth: const Value(21.7),
            avgDepth: const Value(15.0),
            waterTemp: const Value(24.0),
            cns: const Value(30.0),
            otu: const Value(40.0),
            importedAt: Value(DateTime.utc(2026, 1, 1)),
            createdAt: Value(DateTime.utc(2026, 1, 1)),
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-b'),
            diveId: const Value('dive-1'),
            computerId: const Value('dc-b'),
            isPrimary: const Value(false),
            maxDepth: const Value(20.0),
            avgDepth: const Value(14.0),
            waterTemp: const Value(23.0),
            cns: const Value(25.0),
            otu: const Value(33.0),
            importedAt: Value(DateTime.utc(2026, 1, 2)),
            createdAt: Value(DateTime.utc(2026, 1, 2)),
          ),
        );
    final profileSeries = ProfileSeriesRepository();
    for (final (computer, primary) in [('dc-a', true), ('dc-b', false)]) {
      await profileSeries.insertSeries(
        diveId: 'dive-1',
        computerId: computer,
        sourceId: computer == 'dc-a' ? 'src-a' : 'src-b',
        isPrimary: primary,
        samples: const [
          ProfileSample(timestamp: 0, depth: 0.0),
          ProfileSample(timestamp: 60, depth: 20.0),
          ProfileSample(timestamp: 120, depth: 0.0),
        ],
        now: 1000,
      );
    }
    await findings.saveReview(
      SafetyReview(
        diveId: 'dive-1',
        engineVersion: SafetyReviewService.engineVersion,
        reviewedAt: DateTime(2026, 9, 14),
        inputsHash: 'settings',
        findings: const [],
      ),
    );
  });

  tearDown(tearDownTestDatabase);

  Future<Dive> dive(String id) =>
      (db.select(db.dives)..where((t) => t.id.equals(id))).getSingle();

  DiveSplitService split() => DiveSplitService(DiveRepository());

  /// dc-b's samples are live too: two segments of a combined dive, both
  /// drawn, neither source primary.
  Future<void> makeBothLive() async {
    await (db.update(
      db.diveDataSources,
    )).write(const DiveDataSourcesCompanion(isPrimary: Value(false)));
    await (db.update(
      db.diveProfileSeries,
    )).write(const DiveProfileSeriesCompanion(isPrimary: Value(true)));
  }

  group('OTU', () {
    test('the dive a split makes takes its source\'s dose', () async {
      final newDiveId = await split().split(
        diveId: 'dive-1',
        sourceId: 'src-b',
      );

      final row = await dive(newDiveId);
      expect(row.cnsEnd, 25.0);
      expect(row.otu, 33.0);
    });

    test('the dive a split leaves takes the promoted source\'s dose', () async {
      await split().split(diveId: 'dive-1', sourceId: 'src-a');

      final row = await dive('dive-1');
      expect(row.cnsEnd, 25.0);
      expect(row.otu, 33.0);
    });

    test('removing the primary gives the dive the promoted source\'s '
        'dose', () async {
      await DiveSourceRemovalService().remove(
        diveId: 'dive-1',
        sourceId: 'src-a',
      );

      final row = await dive('dive-1');
      expect(row.cnsEnd, 25.0);
      expect(row.otu, 33.0);
    });

    // The CNS and the dose go as one computer's pair (#1798).
    test('a promoted source with a CNS but no dose leaves no dose of the '
        'departed computer beside its CNS', () async {
      await (db.update(db.diveDataSources)..where((t) => t.id.equals('src-b')))
          .write(const DiveDataSourcesCompanion(otu: Value(null)));

      await DiveSourceRemovalService().remove(
        diveId: 'dive-1',
        sourceId: 'src-a',
      );

      final row = await dive('dive-1');
      expect(row.cnsEnd, 25.0);
      expect(row.otu, isNull);
    });

    test('a promoted source that reports no exposure leaves the dive\'s '
        'pair', () async {
      await (db.update(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-b'))).write(
        const DiveDataSourcesCompanion(cns: Value(null), otu: Value(null)),
      );

      await DiveSourceRemovalService().remove(
        diveId: 'dive-1',
        sourceId: 'src-a',
      );

      final row = await dive('dive-1');
      expect(row.cnsEnd, 30.0);
      expect(row.otu, 40.0);
    });
  });

  test('removing the primary drops the mark of a value the promotion '
      'replaced and keeps the one it left', () async {
    await db.customStatement(
      "UPDATE dives SET hand_set_fields = '[\"diveMode\",\"waterTemp\"]' "
      "WHERE id = 'dive-1'",
    );

    await DiveSourceRemovalService().remove(
      diveId: 'dive-1',
      sourceId: 'src-a',
    );

    final row = await dive('dive-1');
    expect(row.waterTemp, 23.0);
    expect(row.handSetFields, '["diveMode"]');
  });

  group('safety review', () {
    test('removing a source whose samples are live clears it', () async {
      await makeBothLive();

      await DiveSourceRemovalService().remove(
        diveId: 'dive-1',
        sourceId: 'src-b',
      );

      expect(await findings.getReview('dive-1'), isNull);
    });

    test('splitting out a source whose samples are live clears it', () async {
      await makeBothLive();

      await split().split(diveId: 'dive-1', sourceId: 'src-b');

      expect(await findings.getReview('dive-1'), isNull);
    });

    test(
      'removing a secondary whose samples were not graded keeps it',
      () async {
        await DiveSourceRemovalService().remove(
          diveId: 'dive-1',
          sourceId: 'src-b',
        );

        expect(await findings.getReview('dive-1'), isNotNull);
      },
    );

    test('splitting out a secondary whose samples were not graded keeps '
        'it', () async {
      await split().split(diveId: 'dive-1', sourceId: 'src-b');

      expect(await findings.getReview('dive-1'), isNotNull);
    });
  });
}
