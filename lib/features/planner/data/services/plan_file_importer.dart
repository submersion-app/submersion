import 'dart:convert';
import 'dart:typed_data';

import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/data/services/plan_file_codec.dart';

/// Saves one native planner document and returns the first plan to open.
///
/// The codec deliberately parses the complete document before either
/// repository is written. This keeps malformed or unsupported files from
/// leaving a partially imported series behind.
Future<String> importSubplanBytes({
  required Uint8List bytes,
  required String? diverId,
  required DivePlanRepository plans,
  required DivePlanSeriesRepository series,
}) async {
  final source = utf8.decode(bytes);
  return importSubplanSource(
    source: source,
    diverId: diverId,
    plans: plans,
    series: series,
  );
}

/// Saves a native planner document that has already been decoded as text.
Future<String> importSubplanSource({
  required String source,
  required String? diverId,
  required DivePlanRepository plans,
  required DivePlanSeriesRepository series,
}) async {
  final storedSeries = seriesFromSubplanJson(source);
  if (storedSeries != null) {
    final stored = await series.saveSeries(
      storedSeries.copyWith(diverId: diverId),
    );
    return stored.dives.first.plan.id;
  }

  final plan = subplanFromJson(source);
  await plans.savePlan(plan);
  return plan.id;
}
