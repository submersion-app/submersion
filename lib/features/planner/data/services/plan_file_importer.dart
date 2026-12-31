import 'dart:convert';
import 'dart:typed_data';

import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';

import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart'
    show planForStorage;
import 'package:submersion/features/planner/domain/services/plan_engine.dart'
    show PlanEngineConfig;

/// Saves one native planner document and returns the first plan to open.
///
/// The codec deliberately parses the complete document before either
/// repository is written. This keeps malformed or unsupported files from
/// leaving a partially imported series behind.
Future<String> importSubplanBytes({
  required Uint8List bytes,
  required String? diverId,
  required PlanEngineConfig config,
  required DivePlanRepository plans,
  required DivePlanSeriesRepository series,
}) async {
  final source = utf8.decode(bytes);
  final storedSeries = seriesFromSubplanJson(source);
  if (storedSeries != null) {
    final stored = await series.saveSeries(
      storedSeries.copyWith(
        diverId: diverId,
        dives: [
          for (final dive in storedSeries.dives)
            dive.copyWith(plan: planForStorage(dive.plan, config)),
        ],
      ),
    );
    return stored.dives.first.plan.id;
  }

  final plan = planForStorage(
    subplanFromJson(source).copyWith(diverId: diverId),
    config,
  );
  await plans.savePlan(plan);
  return plan.id;
}
