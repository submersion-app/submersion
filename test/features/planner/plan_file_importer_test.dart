import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';
import 'package:submersion/features/planner/data/services/plan_file_importer.dart';
import 'package:submersion/features/planner/domain/entities/stored_series.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';

import '../../helpers/test_database.dart';
import 'series/series_fixtures.dart';

void main() {
  late DivePlanRepository plans;
  late DivePlanSeriesRepository series;
  setUp(() async {
    final database = await setUpTestDatabase();
    await database
        .into(database.divers)
        .insert(
          db.DiversCompanion.insert(
            id: 'recipient',
            name: 'Recipient',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    plans = DivePlanRepository();
    series = DivePlanSeriesRepository(plans: plans);
  });
  tearDown(() => DatabaseService.instance.resetForTesting());

  Future<String> receive(String source) => importSubplanBytes(
    bytes: utf8.encode(source),
    diverId: 'recipient',
    config: const PlanEngineConfig(),
    plans: plans,
    series: series,
  );

  test('incoming plan is a new save for the receiving diver', () async {
    final original = divePlanFromState(seriesDiveState(id: 'a'));
    final id = await receive(planToSubplanJson(original));
    expect(id, isNot(original.id));
    expect((await plans.getPlan(id))!.diverId, 'recipient');
  });

  test(
    'incoming series opens its first dive and keeps both with the recipient',
    () async {
      final original = StoredSeries(
        id: 'sender',
        name: 'Reef day',
        dives: [
          for (final id in ['a', 'b'])
            StoredSeriesDive(plan: divePlanFromState(seriesDiveState(id: id))),
        ],
      );
      final first = await receive(seriesToSubplanJson(original));
      final rows = await plans.getAllPlanSummaries(diverId: 'recipient');
      expect(rows, hasLength(2));
      final saved = (await series.getSeries(rows.first.seriesId!))!;
      expect(saved.id, isNot(original.id));
      expect(saved.diverId, 'recipient');
      expect(saved.dives.first.plan.id, first);
      expect(saved.dives.map((d) => d.plan.diverId), [
        'recipient',
        'recipient',
      ]);
    },
  );

  test('invalid document leaves the receiving logbook empty', () async {
    await expectLater(receive('{"series":['), throwsFormatException);
    expect(await plans.getAllPlanSummaries(), isEmpty);
  });
}
