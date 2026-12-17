import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/domain/entities/imported_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/import_wizard/data/adapters/healthkit_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/pre_dive/data/services/checklist_dive_linker.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../../../../helpers/test_database.dart';
import 'healthkit_adapter_test.mocks.dart';

/// Links nothing: the relink is covered in the time repair test.
class _NoLinker implements ChecklistDiveLinker {
  @override
  Future<bool> autoLinkForDive({
    required String diveId,
    required String? diverId,
    required DateTime diveStart,
  }) async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Apple Watch time repair (#2812) moves a saved dive's primary source
/// with it, as Settings > Fix dive times does (#3655): left behind, a later
/// Set primary would copy the old window back over the fix.
void main() {
  // The workout started at 09:30 on the diver's watch at UTC-5, 14:30Z.
  final instant = DateTime.utc(2026, 3, 15, 14, 30);
  final wallClock = DateTime.utc(2026, 3, 15, 9, 30);
  const workoutId = 'healthkit-workout-1';
  const duration = Duration(minutes: 42);
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver-1',
            name: 'Diver',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    final ms = instant.millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-1',
            diverId: const Value('diver-1'),
            diveDateTime: ms,
            entryTime: Value(ms),
            exitTime: Value(ms + duration.inMilliseconds),
            runtime: Value(duration.inSeconds),
            maxDepth: const Value(18.5),
            importSource: const Value('appleWatch'),
            importId: const Value(workoutId),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('watch'),
            diveId: const Value('dive-1'),
            isPrimary: const Value(true),
            entryTime: Value(instant),
            exitTime: Value(instant.add(duration)),
            importedAt: Value(instant),
            createdAt: Value(instant),
          ),
        );
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  test('moves the primary source to the wall clock with the dive', () async {
    final matcher = MockDiveMatcher();
    when(
      matcher.calculateMatchScore(
        wearableStartTime: anyNamed('wearableStartTime'),
        wearableMaxDepth: anyNamed('wearableMaxDepth'),
        wearableDurationSeconds: anyNamed('wearableDurationSeconds'),
        existingStartTime: anyNamed('existingStartTime'),
        existingMaxDepth: anyNamed('existingMaxDepth'),
        existingDurationSeconds: anyNamed('existingDurationSeconds'),
      ),
    ).thenReturn(0.0);
    final adapter = HealthKitAdapter(
      healthService: MockHealthImportService(),
      diveMatcher: matcher,
      converter: MockImportedDiveConverter(),
      diveRepository: DiveRepository(),
      diverId: 'diver-1',
      checklistLinker: _NoLinker(),
    );
    adapter.setParsedDives([
      ImportedDive(
        sourceId: workoutId,
        source: ImportSource.appleWatch,
        startTime: wallClock,
        startInstant: instant,
        endTime: wallClock.add(duration),
        maxDepth: 18.5,
        profile: const [],
      ),
    ]);
    final bundle = await adapter.checkDuplicates(await adapter.buildBundle());

    final result = await adapter.performImport(bundle, {
      ImportEntityType.dives: {},
    }, {});

    expect(result.timesCorrectedCount, 1);
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('dive-1'))).getSingle();
    expect(dive.entryTime, wallClock.millisecondsSinceEpoch);
    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('watch'))).getSingle();
    expect(source.entryTime!.isAtSameMomentAs(wallClock), isTrue);
    expect(source.exitTime!.isAtSameMomentAs(wallClock.add(duration)), isTrue);
  });
}
