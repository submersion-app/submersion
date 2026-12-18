/// The Explore derived metrics (issue #2195, phase 2).
library;

// Table classes are pure drift DSL: the generated code is what runs.
// coverage:ignore-file

import 'package:drift/drift.dart';
import 'package:submersion/core/database/tables/dive_tables.dart';

/// What only a profile decode can answer about a dive, computed once per
/// dive version by `DerivedMetricsService` and read by the dive query
/// fields (`sacTrend`, `sacChange`, `finalStop`, `finalStopExcursion`,
/// `finalStopDuration`). Device-local: no hlc column, so sync never reads or
/// writes it; a restore or a synced pull rebuilds it by sweep.
///
/// Named `...Rows` because `DiveDerivedMetrics` is the domain value type.
@DataClassName('DiveDerivedMetricsRow')
class DiveDerivedMetricsRows extends Table {
  @override
  String get tableName => 'dive_derived_metrics';

  TextColumn get diveId =>
      text().references(Dives, #id, onDelete: KeyAction.cascade)();
  IntColumn get engineVersion => integer()();

  /// The dive's `updated_at` this row was built from; a mismatch is stale.
  IntColumn get sourceUpdatedAt => integer()();
  IntColumn get computedAt => integer()();

  /// `FinalStopKind.name`, defaulting to none so a row always classifies.
  TextColumn get finalStopKind => text().withDefault(const Constant('none'))();

  /// `FinalStopState.name`; null when the profile could not be judged.
  TextColumn get finalStopState => text().nullable()();
  IntColumn get finalStopStartS => integer().nullable()();
  IntColumn get finalStopDurationS => integer().nullable()();
  RealColumn get finalStopDepthStddevM => real().nullable()();

  /// How far the diver strayed from the stop's mean depth, in metres: the
  /// 90th percentile of the samples, not the single worst one, so a sample
  /// passing through is not counted as straying.
  RealColumn get finalStopMaxExcursionM => real().nullable()();

  /// Bar per minute at surface pressure.
  RealColumn get sacMeanBarMin => real().nullable()();
  RealColumn get sacSlopeBarMinPerMin => real().nullable()();

  /// `SacTrend.name`; null when no slope could be computed.
  TextColumn get sacTrend => text().nullable()();

  /// Percent change of mean SAC from the dive's first half to its second.
  RealColumn get sacChangePct => real().nullable()();
  IntColumn get runtimeS => integer().nullable()();

  /// Seconds underwater, surface runs at the ends of the recording and in the
  /// middle of the dive left out, that whole-dive SAC and RMV divide by. Null
  /// when the profile has no sample underwater (issues #2930, #5308).
  IntColumn get gasUseS => integer().nullable()();

  /// Mean depth in metres over `gas_use_s`, where whole-dive SAC and RMV take
  /// their ambient pressure. Null with `gas_use_s` (issue #2930).
  RealColumn get gasUseAvgDepthM => real().nullable()();

  /// Where, in the recording's seconds, the gas-use window was stretched back
  /// to over surface time a cylinder's pressure says was breathed before the
  /// descent. Null when nothing stretched it (issue #2930).
  IntColumn get surfaceBreathedFromS => integer().nullable()();

  /// Where the gas-use window was stretched on to over surface time after the
  /// ascent: a switch logged on the surface, or a pressure still falling
  /// there. Null when nothing stretched it (issue #2930).
  IntColumn get surfaceBreathedUntilS => integer().nullable()();

  /// Celsius: the water the dive was spent in, the time-weighted median of
  /// the readings underwater once the sensor settled. The Warmest dive record
  /// ranks by it. Null when the profile has no reading underwater (issue
  /// #5579).
  RealColumn get inWaterTempC => real().nullable()();

  /// Celsius: the coldest plausible reading in the profile, the Min Temp a
  /// dive page shows when the dive stores no water temperature. The Coldest
  /// dive record falls back to it (issue #5663).
  RealColumn get profileMinTempC => real().nullable()();

  /// `UnsupportedReason.name` when a metric could not be derived.
  TextColumn get unsupportedReason => text().nullable()();

  @override
  Set<Column> get primaryKey => {diveId};
}
