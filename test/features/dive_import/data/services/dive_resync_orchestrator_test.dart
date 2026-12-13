import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_resync_orchestrator.dart';
import 'package:submersion/features/dive_import/domain/dive_resync_failure.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_import/data/repositories/imported_file_repository.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/models/import_payload.dart';
import 'package:submersion/features/universal_import/data/models/import_options.dart';
import 'package:submersion/features/universal_import/data/models/source_diver.dart';
import 'package:submersion/features/universal_import/data/parsers/import_parser.dart';

class _FakeImportedFiles extends ImportedFileRepository {
  final Map<String, Uint8List> files;
  _FakeImportedFiles(this.files);

  @override
  Future<StoredImportedFile?> readFile(String id) async {
    final bytes = files[id];
    return bytes == null ? null : StoredImportedFile(bytes: bytes);
  }
}

class _FakeParser implements ImportParser {
  final ImportPayload payload;
  _FakeParser(this.payload);

  @override
  List<ImportFormat> get supportedFormats => [ImportFormat.uddf];

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async => payload;
}

/// A parser that runs [duringParse] before it answers, standing in for a
/// write that lands while the file is parsed.
class _RacingParser extends _FakeParser {
  final Future<void> Function() duringParse;
  _RacingParser(super.payload, {required this.duringParse});

  @override
  Future<ImportPayload> parse(
    Uint8List fileBytes, {
    ImportOptions? options,
  }) async {
    await duringParse();
    return payload;
  }
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
  });

  tearDown(() async => db.close());

  Future<String> seedDiveWithSource({
    required DateTime dateTime,
    required double maxDepth,
    required int bottomTimeSeconds,
    required String importedFileId,
    String sourceFileFormat = 'uddf',
    int? runtimeSeconds,
    String? sourceDiverKey,
    DateTime? sourceEntryTime,
    DateTime? entryTime,
  }) async {
    const diveId = 'dive-1';
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: dateTime.millisecondsSinceEpoch,
            maxDepth: Value(maxDepth),
            bottomTime: Value(bottomTimeSeconds),
            runtime: Value(runtimeSeconds),
            entryTime: Value(entryTime?.millisecondsSinceEpoch),
            createdAt: dateTime.millisecondsSinceEpoch,
            updatedAt: dateTime.millisecondsSinceEpoch,
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-1',
            diveId: diveId,
            isPrimary: const Value(true),
            importedAt: dateTime,
            createdAt: dateTime,
            sourceFileFormat: Value(sourceFileFormat),
            importedFileId: Value(importedFileId),
            sourceDiverKey: Value(sourceDiverKey),
            entryTime: Value(sourceEntryTime),
          ),
        );
    return diveId;
  }

  test('fails cleanly when the dive has no stored file', () async {
    const diveId = 'dive-none';
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 0,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles(const {}),
      parserFor: (_) => throw StateError('must not be called'),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isFalse);
    expect(outcome.failureReason, DiveResyncFailure.noStoredFile);
  });

  test('fails cleanly for a dive that no longer exists', () async {
    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles(const {}),
      parserFor: (_) => throw StateError('must not be called'),
    );

    final outcome = await orchestrator.resync('does-not-exist');

    expect(outcome.succeeded, isFalse);
    expect(outcome.failureReason, DiveResyncFailure.diveMissing);
  });

  test(
    'fails cleanly when this device does not hold the stored file',
    () async {
      final dateTime = DateTime(2026, 9, 1, 9);
      final diveId = await seedDiveWithSource(
        dateTime: dateTime,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
      );

      final orchestrator = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles(const {}),
        parserFor: (_) => throw StateError('must not be called'),
      );

      final outcome = await orchestrator.resync(diveId);

      expect(outcome.succeeded, isFalse);
      expect(outcome.failureReason, DiveResyncFailure.storedFileMissing);
    },
  );

  test('fails cleanly for a format resync does not support', () async {
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 40 * 60,
      importedFileId: 'file-csv',
      sourceFileFormat: 'csv',
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-csv': Uint8List(0)}),
      parserFor: (_) => throw StateError('must not be called'),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isFalse);
    expect(outcome.failureReason, DiveResyncFailure.unsupportedFormat);
  });

  test('fails cleanly when the stored format string is unrecognized', () async {
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 40 * 60,
      importedFileId: 'file-bin',
      sourceFileFormat: 'someFutureFormatThatDoesNotExistYet',
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-bin': Uint8List(0)}),
      parserFor: (_) => throw StateError('must not be called'),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isFalse);
    expect(outcome.failureReason, DiveResyncFailure.unsupportedFormat);
  });

  test('picks the matching dive out of a multi-dive stored file', () async {
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 40 * 60,
      importedFileId: 'file-uddf',
    );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime.add(const Duration(days: 3)),
            'maxDepth': 30.0,
            'duration': const Duration(minutes: 35),
          },
          {
            'dateTime': dateTime,
            'maxDepth': 18.2,
            'duration': const Duration(minutes: 41),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isTrue);
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(dive.maxDepth, 18.2); // matched index 1, not index 0
  });

  group('after a resync', () {
    test('the data computed from the dive is queued for the dive it '
        'rewrote', () async {
      final dateTime = DateTime(2026, 9, 1, 9);
      final diveId = await seedDiveWithSource(
        dateTime: dateTime,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
      );
      final refreshed = <String>[];
      final orchestrator = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
        parserFor: (_) => _FakeParser(
          ImportPayload(
            entities: {
              ImportEntityType.dives: [
                {
                  'dateTime': dateTime,
                  'maxDepth': 18.2,
                  'duration': const Duration(minutes: 41),
                },
              ],
            },
          ),
        ),
        scheduleRefresh: refreshed.addAll,
      );

      expect((await orchestrator.resync(diveId)).succeeded, isTrue);
      expect(refreshed, [diveId]);
    });

    test('nothing is queued when the resync wrote nothing', () async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: 'dive-none',
              diveDateTime: 0,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      final refreshed = <String>[];
      final orchestrator = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles(const {}),
        parserFor: (_) => throw StateError('must not be called'),
        scheduleRefresh: refreshed.addAll,
      );

      expect((await orchestrator.resync('dive-none')).succeeded, isFalse);
      expect(refreshed, isEmpty);
    });
  });

  // Values the diver set by hand (issue #4909): the diver corrected the
  // file's 18.2 m to 19 m.
  group('values set by hand', () {
    final dateTime = DateTime(2026, 9, 1, 9);

    Future<DiveResyncOrchestrator> markedDive() async {
      final diveId = await seedDiveWithSource(
        dateTime: dateTime,
        maxDepth: 19.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
      );
      await db.customStatement(
        "UPDATE dives SET hand_set_fields = '[\"maxDepth\"]' WHERE id = ?",
        [diveId],
      );
      return DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
        parserFor: (_) => _FakeParser(
          ImportPayload(
            entities: {
              ImportEntityType.dives: [
                {
                  'dateTime': dateTime,
                  'maxDepth': 18.2,
                  'duration': const Duration(minutes: 41),
                },
              ],
            },
          ),
        ),
      );
    }

    Future<Dive> stored() =>
        (db.select(db.dives)..where((t) => t.id.equals('dive-1'))).getSingle();

    test('a resync keeps them', () async {
      final orchestrator = await markedDive();

      expect((await orchestrator.resync('dive-1')).succeeded, isTrue);

      final dive = await stored();
      expect(dive.maxDepth, 19.0);
      expect(dive.runtime, 41 * 60);
    });

    test('the preview of a dive with nothing marked reads no file', () async {
      await seedDiveWithSource(
        dateTime: dateTime,
        maxDepth: 19.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
      );
      final orchestrator = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
        parserFor: (_) => throw StateError('must not parse'),
      );

      expect(await orchestrator.previewHandSetChanges('dive-1'), isEmpty);
    });

    test(
      'the preview of a dive no source claims as primary is empty',
      () async {
        final orchestrator = await markedDive();
        await db.customStatement('UPDATE dive_data_sources SET is_primary = 0');

        expect(await orchestrator.previewHandSetChanges('dive-1'), isEmpty);
      },
    );

    test('the preview lists them and writes nothing', () async {
      final orchestrator = await markedDive();

      final changes = await orchestrator.previewHandSetChanges('dive-1');

      expect(
        [
          for (final c in changes.cast<HandSetChange>())
            (c.field, c.storedValue, c.parsedValue),
        ],
        [(HandSetField.maxDepth, 19.0, 18.2)],
      );
      expect((await stored()).runtime, isNull);
    });

    test(
      'the preview reads the file for a dive with only a cylinder marked',
      () async {
        await seedDiveWithSource(
          dateTime: dateTime,
          maxDepth: 19.0,
          bottomTimeSeconds: 40 * 60,
          importedFileId: 'file-uddf',
        );
        await db
            .into(db.diveTanks)
            .insert(
              DiveTanksCompanion.insert(
                id: 'tank-0',
                diveId: 'dive-1',
                tankOrder: const Value(0),
                startPressure: const Value(200),
                endPressure: const Value(60),
                handSetFields: const Value('["endPressure"]'),
              ),
            );
        final orchestrator = DiveResyncOrchestrator(
          db: db,
          importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
          parserFor: (_) => _FakeParser(
            ImportPayload(
              entities: {
                ImportEntityType.dives: [
                  {
                    'dateTime': dateTime,
                    'maxDepth': 19.0,
                    'duration': const Duration(minutes: 41),
                    'tanks': [
                      {'order': 0, 'startPressure': 200.0, 'endPressure': 50.0},
                    ],
                  },
                ],
              },
            ),
          ),
        );

        final changes = await orchestrator.previewHandSetChanges('dive-1');

        expect(
          [
            for (final c in changes.cast<CylinderHandSetChange>())
              (c.field, c.storedValue, c.parsedValue),
          ],
          [(CylinderHandSetField.endPressure, 60.0, 50.0)],
        );
      },
    );

    // Corrected before marks existed: no mark, but the source snapshot
    // still holds the file's 18.6 m (#5528).
    Future<DiveResyncOrchestrator> correctedUnmarked() async {
      final orchestrator = await markedDive();
      await db.customStatement(
        'UPDATE dives SET hand_set_fields = NULL, cns_start = 12',
      );
      await db.customStatement('UPDATE dive_data_sources SET max_depth = 18.6');
      return orchestrator;
    }

    test('a resync keeps a value corrected before marks existed', () async {
      final orchestrator = await correctedUnmarked();

      expect((await orchestrator.resync('dive-1')).succeeded, isTrue);

      expect((await stored()).maxDepth, 19.0);
    });

    test('the preview lists a value corrected before marks existed', () async {
      final orchestrator = await correctedUnmarked();

      final changes = await orchestrator.previewHandSetChanges('dive-1');

      expect(
        [
          for (final c in changes.cast<HandSetChange>())
            (c.field, c.storedValue, c.parsedValue),
        ],
        [(HandSetField.maxDepth, 19.0, 18.2)],
      );
    });

    test('a resync keeps the starting CNS when the file has none', () async {
      final orchestrator = await correctedUnmarked();

      await orchestrator.resync('dive-1');

      expect((await stored()).cnsStart, 12);
    });

    test('a resync takes the file\'s value where the diver chose it', () async {
      final orchestrator = await markedDive();

      await orchestrator.resync(
        'dive-1',
        replaceHandSet: const [
          HandSetChange(
            field: HandSetField.maxDepth,
            storedValue: 19.0,
            parsedValue: 18.2,
          ),
        ],
      );

      final dive = await stored();
      expect(dive.maxDepth, 18.2);
      expect(dive.handSetFields, isNull);
    });
  });

  test('carries the preserved-profile signal out of the writer', () async {
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 40 * 60,
      importedFileId: 'file-uddf',
    );
    // A second source makes the dive multi-source, so the writer refuses to
    // touch the profile strand and the caller has to be able to say so.
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-2',
            diveId: diveId,
            isPrimary: const Value(false),
            importedAt: dateTime,
            createdAt: dateTime,
          ),
        );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime,
            'maxDepth': 18.2,
            'duration': const Duration(minutes: 41),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isTrue);
    expect(outcome.profilePreserved, isTrue);
  });

  test('fails when no parsed dive scores as a probable match', () async {
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 40 * 60,
      importedFileId: 'file-uddf',
    );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime.add(const Duration(days: 30)),
            'maxDepth': 5.0,
            'duration': const Duration(minutes: 10),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isFalse);
    expect(outcome.failureReason, DiveResyncFailure.noMatchingDive);
  });

  test('scores a candidate that carries runtime rather than duration', () async {
    // UDDF emits `runtime` and never `duration`, so reading only `duration`
    // drops the 20% duration weight entirely. With a depth the parser fix just
    // moved, time 0.50 + depth 0.10 is 0.60 -- under the 0.70 threshold -- so
    // the resync refuses the very match it exists to deliver.
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 41 * 60,
      importedFileId: 'file-uddf',
    );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime,
            'maxDepth': 21.0,
            'runtime': const Duration(minutes: 41),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isTrue);
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(dive.maxDepth, 21.0);
  });

  test('matches the very parser fix it exists to deliver', () async {
    // The reviewer's worked example. The stored dive was imported with an
    // ft/m depth bug, so the fixed parse reports a depth that scores 0; the
    // whole remaining margin is the duration weight, and it is only there if
    // like is compared with like. The stored bottom time excludes the ascent
    // and its shallow stops, so scoring the candidate's total time against it
    // spends the margin on a difference that is not a disagreement at all.
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 42 * 60,
      runtimeSeconds: 50 * 60,
      importedFileId: 'file-uddf',
    );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime,
            'maxDepth': 60.0,
            'runtime': const Duration(minutes: 50),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    final outcome = await orchestrator.resync(diveId);

    expect(outcome.succeeded, isTrue, reason: outcome.failureReason?.name);
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(dive.maxDepth, 60.0);
  });

  test('falls back to the stored bottom time when the dive has no '
      'runtime', () async {
    // Dives imported before `runtime` was filled have only a bottom time, so
    // the comparison has to degrade to it rather than to zero.
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 42 * 60,
      importedFileId: 'file-uddf',
    );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime,
            'maxDepth': 60.0,
            'runtime': const Duration(minutes: 42),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    expect((await orchestrator.resync(diveId)).succeeded, isTrue);
  });

  test('reads runtime first when a parser fills both', () async {
    // macdiveXml fills both, and they mean different things: `duration` is the
    // bottom time, `runtime` the whole dive. The dive's own total time is what
    // the candidate is scored against, so `runtime` is the half of the pair
    // that belongs in the comparison -- pairing `duration` with the stored
    // bottom time is what this dive's numbers would defeat.
    final dateTime = DateTime(2026, 9, 1, 9);
    final diveId = await seedDiveWithSource(
      dateTime: dateTime,
      maxDepth: 18.0,
      bottomTimeSeconds: 30 * 60,
      runtimeSeconds: 95 * 60,
      importedFileId: 'file-uddf',
    );

    final payload = ImportPayload(
      entities: {
        ImportEntityType.dives: [
          {
            'dateTime': dateTime,
            'maxDepth': 60.0,
            'duration': const Duration(minutes: 41),
            'runtime': const Duration(minutes: 95),
          },
        ],
      },
    );

    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(payload),
    );

    expect((await orchestrator.resync(diveId)).succeeded, isTrue);
  });

  group('a logbook shared by several divers (#1921)', () {
    // Two divers logging the same buddy dive: same start, near-identical
    // depth and time, so both score as a probable match for either diver's
    // copy. The depths differ just enough to tell which one was replayed.
    final dateTime = DateTime(2026, 9, 1, 9);
    Map<String, dynamic> diveBy(
      String diverKey, {
      double maxDepth = 18.0,
      Duration offset = Duration.zero,
    }) => {
      'dateTime': dateTime.add(offset),
      'maxDepth': maxDepth,
      'duration': const Duration(minutes: 40),
      SourceDiver.mapKey: diverKey,
    };

    Future<Dive> resyncAgainst(
      List<Map<String, dynamic>> candidates, {
      String? storedKey,
      void Function(DiveResyncOutcome)? expectOutcome,
    }) async {
      final diveId = await seedDiveWithSource(
        dateTime: dateTime,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-macdive',
        sourceFileFormat: 'macdiveXml',
        sourceDiverKey: storedKey,
      );
      final orchestrator = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles({'file-macdive': Uint8List(0)}),
        parserFor: (_) => _FakeParser(
          ImportPayload(entities: {ImportEntityType.dives: candidates}),
        ),
      );

      expectOutcome?.call(await orchestrator.resync(diveId));
      return (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
    }

    test('replays the stored diver\'s dive even when the buddy\'s copy '
        'scores higher', () async {
      final dive = await resyncAgainst(
        [
          // The buddy's copy matches this dive exactly, so an unfiltered
          // scorer picks it.
          diveBy('name:Bo Ray', maxDepth: 18.0),
          diveBy('name:Ann Lee', maxDepth: 18.4),
        ],
        storedKey: 'name:Ann Lee',
        expectOutcome: (o) => expect(o.succeeded, isTrue),
      );

      expect(dive.maxDepth, 18.4);
    });

    test('fails rather than fall back to the buddy when the stored diver '
        'has no matching dive left', () async {
      final dive = await resyncAgainst(
        [diveBy('name:Bo Ray', maxDepth: 18.2)],
        storedKey: 'name:Ann Lee',
        expectOutcome: (o) {
          expect(o.succeeded, isFalse);
          expect(o.failureReason, DiveResyncFailure.noMatchingDive);
        },
      );

      expect(dive.maxDepth, 18.0);
    });

    test('treats dives the file attributes to no one as a diver of their '
        'own', () async {
      final dive = await resyncAgainst(
        [
          diveBy('name:Bo Ray', maxDepth: 18.0),
          diveBy(SourceDiver.unownedKey, maxDepth: 18.4),
        ],
        storedKey: SourceDiver.unownedKey,
        expectOutcome: (o) => expect(o.succeeded, isTrue),
      );

      expect(dive.maxDepth, 18.4);
    });

    group('with no stored key (imported before it was recorded)', () {
      test('refuses when two divers each have a matching dive', () async {
        final dive = await resyncAgainst(
          [
            diveBy('name:Bo Ray', maxDepth: 18.2),
            diveBy('name:Ann Lee', maxDepth: 18.4),
          ],
          expectOutcome: (o) {
            expect(o.succeeded, isFalse);
            expect(o.failureReason, DiveResyncFailure.ambiguousDiver);
          },
        );

        expect(dive.maxDepth, 18.0);
      });

      test('resyncs when only one diver has a matching dive', () async {
        final dive = await resyncAgainst([
          diveBy(
            'name:Bo Ray',
            maxDepth: 30.0,
            offset: const Duration(days: 2),
          ),
          diveBy('name:Ann Lee', maxDepth: 18.4),
        ], expectOutcome: (o) => expect(o.succeeded, isTrue));

        expect(dive.maxDepth, 18.4);
      });

      test('resyncs when every matching dive is the same diver\'s', () async {
        final dive = await resyncAgainst([
          diveBy('name:Ann Lee', maxDepth: 18.4),
          // Still a probable match, but ranked below the first: within 5
          // minutes the two would tie, and a tie is ambiguousCopy (#5517).
          diveBy(
            'name:Ann Lee',
            maxDepth: 18.2,
            offset: const Duration(minutes: 8),
          ),
        ], expectOutcome: (o) => expect(o.succeeded, isTrue));

        expect(dive.maxDepth, 18.4);
      });
    });
  });

  // A dive whose start was corrected after import (issue #5523).
  test('a resync that moves the dive to the next day stretches its trip, as '
      'the editor\'s Save does', () async {
    // The file reads 00:01 on the 11th; the dive was logged at 23:58 on the
    // 10th, the last day of its trip. Wall-clock times are stored as UTC.
    final logged = DateTime.utc(2026, 3, 10, 23, 58);
    final fileStart = DateTime.utc(2026, 3, 11, 0, 1);
    await seedDiveWithSource(
      dateTime: logged,
      maxDepth: 18.0,
      bottomTimeSeconds: 40 * 60,
      importedFileId: 'file-uddf',
    );
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip-1',
            name: 'Roatan',
            startDate: Value(DateTime(2026, 3, 5).millisecondsSinceEpoch),
            endDate: Value(DateTime(2026, 3, 10).millisecondsSinceEpoch),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
      const DivesCompanion(tripId: Value('trip-1')),
    );
    final orchestrator = DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(
        ImportPayload(
          entities: {
            ImportEntityType.dives: [
              {
                'dateTime': fileStart,
                'maxDepth': 18.2,
                'duration': const Duration(minutes: 41),
              },
            ],
          },
        ),
      ),
      scheduleRefresh: (_) {},
    );

    final outcome = await orchestrator.resync('dive-1');

    expect(outcome.succeeded, isTrue);
    final trip = await (db.select(
      db.trips,
    )..where((t) => t.id.equals('trip-1'))).getSingle();
    expect(trip.endDate, DateTime(2026, 3, 11).millisecondsSinceEpoch);
  });

  group('a corrected start', () {
    final fileStart = DateTime(2026, 9, 1, 9);

    DiveResyncOrchestrator orchestrator() => DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => _FakeParser(
        ImportPayload(
          entities: {
            ImportEntityType.dives: [
              {
                'dateTime': fileStart,
                'maxDepth': 18.2,
                'duration': const Duration(minutes: 41),
              },
            ],
          },
        ),
      ),
    );

    Future<Dive> stored() =>
        (db.select(db.dives)..where((t) => t.id.equals('dive-1'))).getSingle();

    Future<DiveDataSourcesData> source() => (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('src-1'))).getSingle();

    test('a whole-hour clock repair resyncs and keeps the corrected clock, '
        'on the dive and its source', () async {
      final corrected = fileStart.add(const Duration(hours: 2));
      await seedDiveWithSource(
        dateTime: corrected,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
        sourceEntryTime: corrected,
      );

      final outcome = await orchestrator().resync('dive-1');

      expect(outcome.succeeded, isTrue);
      final dive = await stored();
      expect(dive.maxDepth, 18.2);
      expect(dive.diveDateTime, corrected.millisecondsSinceEpoch);
      expect(
        dive.exitTime,
        corrected.add(const Duration(minutes: 41)).millisecondsSinceEpoch,
      );
      expect((await source()).entryTime, corrected);
      expect(dive.handSetFields, isNull);
    });

    test('a clock repair a sync lands while the file is parsed is kept, '
        'not undone by a lookup made before it', () async {
      await seedDiveWithSource(
        dateTime: fileStart,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
        sourceEntryTime: fileStart,
      );
      final corrected = fileStart.add(const Duration(hours: 2));
      var parses = 0;
      final racing = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
        parserFor: (_) => _RacingParser(
          ImportPayload(
            entities: {
              ImportEntityType.dives: [
                {
                  'dateTime': fileStart,
                  'maxDepth': 18.2,
                  'duration': const Duration(minutes: 41),
                },
              ],
            },
          ),
          duringParse: () async {
            // Another device's "Fix dive times" arrives by sync during the
            // first parse: the dive and its source move together.
            if (parses++ > 0) return;
            await (db.update(
              db.dives,
            )..where((t) => t.id.equals('dive-1'))).write(
              DivesCompanion(
                diveDateTime: Value(corrected.millisecondsSinceEpoch),
              ),
            );
            await (db.update(db.diveDataSources)
                  ..where((t) => t.id.equals('src-1')))
                .write(DiveDataSourcesCompanion(entryTime: Value(corrected)));
          },
        ),
      );

      final outcome = await racing.resync('dive-1');

      expect(outcome.succeeded, isTrue);
      final dive = await stored();
      expect(dive.diveDateTime, corrected.millisecondsSinceEpoch);
      expect(dive.maxDepth, 18.2);
      expect((await source()).entryTime, corrected);
    });

    test('a dive that changes under every parse is left unwritten', () async {
      await seedDiveWithSource(
        dateTime: fileStart,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
      );
      var hours = 0;
      final racing = DiveResyncOrchestrator(
        db: db,
        importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
        parserFor: (_) => _RacingParser(
          ImportPayload(
            entities: {
              ImportEntityType.dives: [
                {
                  'dateTime': fileStart,
                  'maxDepth': 18.2,
                  'duration': const Duration(minutes: 41),
                },
              ],
            },
          ),
          duringParse: () =>
              (db.update(db.dives)..where((t) => t.id.equals('dive-1'))).write(
                DivesCompanion(
                  diveDateTime: Value(
                    fileStart
                        .add(Duration(hours: ++hours))
                        .millisecondsSinceEpoch,
                  ),
                ),
              ),
        ),
      );

      final outcome = await racing.resync('dive-1');

      expect(outcome.succeeded, isFalse);
      expect(outcome.failureReason, DiveResyncFailure.diveChanged);
      expect(hours, 2, reason: 'looked up again once');
      expect((await stored()).maxDepth, 18.0, reason: 'nothing written');
    });

    DiveResyncOrchestrator neverParses() => DiveResyncOrchestrator(
      db: db,
      importedFiles: _FakeImportedFiles({'file-uddf': Uint8List(0)}),
      parserFor: (_) => throw StateError('must not parse'),
    );

    test('the preview of an unmoved dive with nothing marked reads no '
        'file', () async {
      await seedDiveWithSource(
        dateTime: fileStart,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
        sourceEntryTime: fileStart,
      );

      expect(await neverParses().previewHandSetChanges('dive-1'), isEmpty);
    });

    test('nor does one whose recorded start is its entry time', () async {
      // The app's UDDF records an entry time ahead of the start.
      final entry = fileStart.subtract(const Duration(minutes: 1));
      await seedDiveWithSource(
        dateTime: fileStart,
        entryTime: entry,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
        sourceEntryTime: entry,
      );

      expect(await neverParses().previewHandSetChanges('dive-1'), isEmpty);
    });

    group('a start moved by hand with no mark', () {
      final moved = fileStart.add(const Duration(hours: 3, minutes: 20));

      Future<void> seed() => seedDiveWithSource(
        dateTime: moved,
        maxDepth: 18.0,
        bottomTimeSeconds: 40 * 60,
        importedFileId: 'file-uddf',
        sourceEntryTime: fileStart,
      );

      test('a resync keeps it, and marks it set by hand', () async {
        await seed();

        final outcome = await orchestrator().resync('dive-1');

        expect(outcome.succeeded, isTrue);
        final dive = await stored();
        expect(dive.maxDepth, 18.2);
        expect(dive.diveDateTime, moved.millisecondsSinceEpoch);
        expect(
          dive.exitTime,
          moved.add(const Duration(minutes: 41)).millisecondsSinceEpoch,
        );
        expect(
          HandSetMarks.decode(dive.handSetFields),
          contains(HandSetField.entryTime.name),
        );
        // The source still records the file's clock.
        expect((await source()).entryTime, fileStart);
      });

      test('the preview lists it with the file\'s start', () async {
        await seed();

        final changes = await orchestrator().previewHandSetChanges('dive-1');

        final start = changes.whereType<HandSetChange>().single;
        expect(start.field, HandSetField.entryTime);
        expect(start.parsedValue, (
          fileStart.millisecondsSinceEpoch,
          fileStart.millisecondsSinceEpoch,
        ));
        expect((await stored()).handSetFields, isNull);
      });

      test(
        'a resync takes the file\'s start where the diver chose it',
        () async {
          await seed();
          final changes = await orchestrator().previewHandSetChanges('dive-1');

          final outcome = await orchestrator().resync(
            'dive-1',
            replaceHandSet: changes,
          );

          expect(outcome.succeeded, isTrue);
          final dive = await stored();
          expect(dive.diveDateTime, fileStart.millisecondsSinceEpoch);
          expect(HandSetMarks.decode(dive.handSetFields), isEmpty);
        },
      );
    });
  });
}
