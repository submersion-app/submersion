import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiversCompanion;
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/esot_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

import '../../../../helpers/test_database.dart';

/// [esotStatusProvider]: a dive's ESOT read with its diver's history (#5254).
void main() {
  late AppDatabase db;
  late DiveRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    final now = DateTime.utc(2026).millisecondsSinceEpoch;
    for (final diver in ['alice', 'bob']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion(
              id: Value(diver),
              name: Value(diver),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    }
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  ProfileAnalysis ean32(double esot) => ProfileAnalysis.empty().copyWith(
    o2Exposure: O2Exposure(esot: esot),
    esotGas: EsotGas.enriched,
  );

  Future<void> dive(
    String id,
    DateTime start, {
    String diverId = 'alice',
    bool isPlanned = false,
  }) => repository.createDive(
    Dive(
      id: id,
      dateTime: start,
      runtime: const Duration(minutes: 50),
      diverId: diverId,
      isPlanned: isPlanned,
    ),
  );

  ProviderContainer container(Map<String, ProfileAnalysis?> analyses) {
    final container = ProviderContainer(
      overrides: [
        for (final MapEntry(key: id, value: analysis) in analyses.entries)
          profileAnalysisProvider(id).overrideWith((ref) async => analysis),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a dive 3 hours after another starts with a carried dose', () async {
    await dive('first', DateTime.utc(2026, 5, 2, 8));
    await dive('second', DateTime.utc(2026, 5, 2, 11, 50));
    final c = container({'first': ean32(150), 'second': ean32(120)});

    final status = await c.read(esotStatusProvider('second').future);

    expect(status, isNotNull);
    expect(status!.start.dose, greaterThan(0));
    expect(status.start.dose, lessThan(150));
    expect(status.esot, 120);
    expect(status.end.dose, closeTo(status.start.dose + 120, 1e-9));
    expect(status.run.days, 1);
  });

  test('a dive with no profile adds nothing but counts its day', () async {
    await dive('bare', DateTime.utc(2026, 5, 1, 9));
    await dive('logged', DateTime.utc(2026, 5, 2, 9));
    final c = container({'bare': null, 'logged': ean32(100)});

    final status = await c.read(esotStatusProvider('logged').future);

    expect(status!.start.dose, 0);
    expect(status.run.days, 2);
    expect(status.end.isMinimum, isFalse);
  });

  test("another diver's dives are not this diver's dose", () async {
    await dive('bob-dive', DateTime.utc(2026, 5, 2, 8), diverId: 'bob');
    await dive('alice-dive', DateTime.utc(2026, 5, 2, 10));
    final c = container({'bob-dive': ean32(300), 'alice-dive': ean32(100)});

    final status = await c.read(esotStatusProvider('alice-dive').future);

    expect(status!.start.dose, 0);
  });

  test('a plan nobody dived is not history', () async {
    await dive('plan', DateTime.utc(2026, 5, 2, 8), isPlanned: true);
    await dive('real', DateTime.utc(2026, 5, 2, 10));
    final c = container({'plan': ean32(300), 'real': ean32(100)});

    final status = await c.read(esotStatusProvider('real').future);

    expect(status!.start.dose, 0);
    expect(status.end.dose, 100);
  });

  test('a later dive the same day is not read', () async {
    await dive('first', DateTime.utc(2026, 5, 2, 8));
    await dive('second', DateTime.utc(2026, 5, 2, 11));
    final c = container({'first': ean32(100), 'second': ean32(300)});

    final status = await c.read(esotStatusProvider('first').future);

    expect(status!.end.dose, 100);
    expect(status.run.highestDose, 100);
  });

  test('a dive that is not in the log has no status', () async {
    final c = container({});
    expect(await c.read(esotStatusProvider('gone').future), isNull);
  });

  test(
    'a failed lookup fails, rather than reading as nothing carried',
    () async {
      final c = ProviderContainer(
        overrides: [
          diveRepositoryProvider.overrideWithValue(_FailingDiveRepository()),
        ],
      );
      addTearDown(c.dispose);

      await expectLater(
        c.read(esotStatusProvider('dive').future),
        throwsA(isA<StateError>()),
      );
    },
  );
}

class _FailingDiveRepository extends Fake implements DiveRepository {
  @override
  Stream<void> watchDivesChanges() => const Stream.empty();

  @override
  Future<DiveTimes?> getDiveTimes(String id) async =>
      throw StateError('simulated database failure');
}
