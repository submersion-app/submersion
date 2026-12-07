import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/features/divers/data/repositories/diver_owned_rows.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;

import '../../helpers/test_database.dart';

/// Saved dive plans belong to the diver who saved them (issue #4074).
void main() {
  late DivePlanRepository repository;
  late db.AppDatabase database;

  Future<void> addDiver(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await database
        .into(database.divers)
        .insert(
          db.DiversCompanion.insert(
            id: id,
            name: id,
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  domain.DivePlan plan(String id, {String? diverId}) {
    final now = DateTime(2026, 12, 6, 9);
    return domain.DivePlan(
      id: id,
      name: id,
      diverId: diverId,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<String?> storedOwner(String id) async {
    final row = await (database.select(
      database.divePlans,
    )..where((t) => t.id.equals(id))).getSingle();
    return row.diverId;
  }

  setUp(() async {
    database = await setUpTestDatabase();
    repository = DivePlanRepository();
    await addDiver('diver-a');
    await addDiver('diver-b');
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  group('savePlan owner', () {
    test('a first save writes the plan\'s diver', () async {
      final stored = await repository.savePlan(plan('p1', diverId: 'diver-a'));

      expect(await storedOwner('p1'), 'diver-a');
      expect(stored.diverId, 'diver-a');
    });

    test('a later save keeps the diver who first saved it', () async {
      await repository.savePlan(plan('p1', diverId: 'diver-a'));

      final stored = await repository.savePlan(
        plan('p1', diverId: 'diver-b').copyWith(name: 'renamed'),
      );

      expect(await storedOwner('p1'), 'diver-a');
      expect(stored.diverId, 'diver-a');
    });

    test('a plan saved with no diver stays unowned on later saves', () async {
      await repository.savePlan(plan('p1'));

      final stored = await repository.savePlan(plan('p1', diverId: 'diver-b'));

      expect(await storedOwner('p1'), isNull);
      expect(stored.diverId, isNull);
    });

    test('getPlan reads the owner back, so a re-save after a delete '
        '(Undo) restores it', () async {
      await repository.savePlan(plan('p1', diverId: 'diver-a'));
      final captured = await repository.getPlan('p1');
      expect(captured!.diverId, 'diver-a');

      await repository.deletePlan('p1');
      await repository.savePlan(captured);

      expect(await storedOwner('p1'), 'diver-a');
    });
    test('a first save naming a deleted diver is saved unowned', () async {
      final stored = await repository.savePlan(plan('p1', diverId: 'gone'));

      expect(await storedOwner('p1'), isNull);
      expect(stored.diverId, isNull);
    });
  });

  group('duplicatePlan owner', () {
    test('the copy belongs to the diver named', () async {
      await repository.savePlan(plan('p1'));

      final copy = await repository.duplicatePlan('p1', diverId: 'diver-b');

      expect(await storedOwner(copy!.id), 'diver-b');
    });

    test('with no diver named the copy keeps the source\'s', () async {
      await repository.savePlan(plan('p1', diverId: 'diver-a'));

      final copy = await repository.duplicatePlan('p1');

      expect(await storedOwner(copy!.id), 'diver-a');
    });
  });

  group('duplicateSeries owner', () {
    Future<void> saveSeries({String? diverId}) =>
        DivePlanSeriesRepository(plans: repository).saveSeries(
          StoredSeries(
            id: 'series',
            name: 'Reef day',
            diverId: diverId,
            dives: [StoredSeriesDive(plan: plan('s-1'))],
          ),
        );

    test('the copy belongs to the diver named', () async {
      await saveSeries();

      final copy = await DivePlanSeriesRepository(
        plans: repository,
      ).duplicateSeries('series', diverId: 'diver-b');

      expect(copy!.diverId, 'diver-b');
      expect(await storedOwner(copy.dives.single.plan.id), 'diver-b');
    });

    test('the returned copy\'s plans carry the owner stored', () async {
      await saveSeries();

      final copy = await DivePlanSeriesRepository(
        plans: repository,
      ).duplicateSeries('series', diverId: 'diver-b');

      expect(copy!.dives.single.plan.diverId, 'diver-b');
    });

    test('re-saving an unowned series keeps it unowned', () async {
      await saveSeries();
      final series = DivePlanSeriesRepository(plans: repository);
      final stored = (await series.getSeries('series'))!;

      final resaved = await series.saveSeries(
        stored.copyWith(diverId: 'diver-a'),
      );

      expect(resaved.diverId, isNull);
      expect(await storedOwner('s-1'), isNull);
    });

    test('a plan saved into an unowned series takes its owner, none', () async {
      await repository.savePlan(plan('owned', diverId: 'diver-a'));
      final series = DivePlanSeriesRepository(plans: repository);

      final stored = await series.saveSeries(
        StoredSeries(
          id: 'shared',
          name: 'Shared day',
          dives: [StoredSeriesDive(plan: plan('owned', diverId: 'diver-a'))],
        ),
      );

      expect(stored.diverId, isNull);
      expect(await storedOwner('owned'), isNull);
      expect(stored.dives.single.plan.diverId, isNull);
    });

    test('a series saved before plans were scoped keeps its owner on its '
        'plans, so other profiles do not list it', () async {
      // As #3565 stored a series: its diver on the series and every plan.
      await saveSeries(diverId: 'diver-a');

      final forA = await repository.getAllPlanSummaries(diverId: 'diver-a');
      final forB = await repository.getAllPlanSummaries(diverId: 'diver-b');

      expect(forA.map((s) => s.id), ['s-1']);
      expect(forB, isEmpty);
    });

    test('a first save naming a deleted diver is saved unowned', () async {
      await saveSeries(diverId: 'gone');

      final stored = await DivePlanSeriesRepository(
        plans: repository,
      ).getSeries('series');

      expect(stored!.diverId, isNull);
    });

    test('with no diver named the copy keeps the source\'s', () async {
      await saveSeries(diverId: 'diver-a');

      final copy = await DivePlanSeriesRepository(
        plans: repository,
      ).duplicateSeries('series');

      expect(copy!.diverId, 'diver-a');
    });
  });

  group('getAllPlanSummaries diver scope', () {
    setUp(() async {
      await repository.savePlan(plan('mine', diverId: 'diver-a'));
      await repository.savePlan(plan('theirs', diverId: 'diver-b'));
      await repository.savePlan(plan('unowned'));
    });

    test('lists the diver\'s own plans and the unowned ones', () async {
      final ids = (await repository.getAllPlanSummaries(
        diverId: 'diver-a',
      )).map((s) => s.id).toSet();

      expect(ids, {'mine', 'unowned'});
    });

    test('lists every plan when no diver is named', () async {
      final ids = (await repository.getAllPlanSummaries())
          .map((s) => s.id)
          .toSet();

      expect(ids, {'mine', 'theirs', 'unowned'});
    });

    test('the diver scope also applies to a named id list', () async {
      final ids = (await repository.getAllPlanSummaries(
        ids: ['mine', 'theirs'],
        diverId: 'diver-a',
      )).map((s) => s.id).toSet();

      expect(ids, {'mine'});
    });
  });

  test('deleting a diver removes the plans they saved', () async {
    await repository.savePlan(plan('mine', diverId: 'diver-a'));
    await repository.savePlan(plan('theirs', diverId: 'diver-b'));
    await repository.savePlan(plan('unowned'));

    await deleteDiverOwnedRows(database, SyncRepository(), 'diver-a');

    final left = (await database.select(database.divePlans).get())
        .map((r) => r.id)
        .toSet();
    expect(left, {'theirs', 'unowned'});
  });
}
