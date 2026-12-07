import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/domain/ranges/metre_range.dart';
import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/features/insights/domain/conditions/conditions_row.dart';
import 'package:submersion/features/insights/domain/conditions/conditions_stats.dart';

/// The bars of the Insights swell chart (issue #5197): the four swell bands,
/// so each bar is a chip of the editor, plus one for an imported range that
/// crosses a band edge.
enum SwellInsightBand { none, small, medium, high, spansBands }

SwellInsightBand _of(SwellBand band) => switch (band) {
  SwellBand.none => SwellInsightBand.none,
  SwellBand.small => SwellInsightBand.small,
  SwellBand.medium => SwellInsightBand.medium,
  SwellBand.high => SwellInsightBand.high,
};

/// The bar [row] counts in, or null when it records no swell. A height is
/// banded as the diver sees it in [unit]; a range by the band holding it.
SwellInsightBand? swellInsightBandOf(ConditionsRow row, DepthUnit unit) {
  if (row.swellHeight case final meters?) {
    return _of(swellBandForShown(meters, unit));
  }
  final range = MetreRange.fromColumns(row.swellMinMeters, row.swellMaxMeters);
  if (range == null) return null;
  final band = swellBandForRange(range);
  return band == null ? SwellInsightBand.spansBands : _of(band);
}

/// Dives per swell bar. The four bands always show, empty ones at zero, as
/// the chart showed its bands before; Spans bands only when a dive is in it.
CategoryStat<SwellInsightBand> swellInsightStat(
  List<ConditionsRow> rows,
  DepthUnit unit,
) {
  final diveIds = <SwellInsightBand, List<String>>{};
  final unrecorded = <String>[];
  for (final r in rows) {
    final bar = swellInsightBandOf(r, unit);
    if (bar == null) {
      unrecorded.add(r.diveId);
    } else {
      (diveIds[bar] ??= []).add(r.diveId);
    }
  }
  return CategoryStat<SwellInsightBand>(
    counts: [
      for (final bar in SwellInsightBand.values)
        if (bar != SwellInsightBand.spansBands || diveIds.containsKey(bar))
          (value: bar, count: diveIds[bar]?.length ?? 0),
    ],
    recorded: rows.length - unrecorded.length,
    diveIdsByValue: diveIds,
    unrecordedDiveIds: unrecorded,
  );
}
