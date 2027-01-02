import 'dart:math';

import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_water_temp_fill.dart';
import 'package:submersion/core/utils/time_weighted_mean.dart';
import 'package:submersion/features/dive_log/data/services/data_source_strand.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/profile_series.dart';
import 'package:submersion/features/dive_log/domain/services/bottom_time_calculator.dart';
import 'package:submersion/features/dive_log/domain/services/profile_series_merge.dart';
import 'package:submersion/features/dive_log/domain/services/source_bottom_time.dart';
import 'package:submersion/features/dive_log/domain/services/source_runtime.dart';

/// Two rows that start closer than this are one recording stored twice, not
/// two segments, when neither says where it ends.
const _sameStartMs = 60 * 1000;

/// The rows of [row]'s strand among [rows] (a dive's sources in shown order),
/// [row] first.
List<DiveDataSourcesData> dataSourceStrandOf(
  List<DiveDataSourcesData> rows,
  DiveDataSourcesData row,
) {
  final strandOf = dataSourceStrandKeysById(rows);
  return [
    row,
    for (final r in rows)
      if (r.id != row.id && strandOf[r.id] == strandOf[row.id]) r,
  ];
}

/// The source rows that speak for what a dive shows, of its [rows] in shown
/// order: the primary one and the rest of its strand.
///
/// A Combine leaves no row primary. Its dive shows the live profile, so the
/// rows owning that ([liveSourceIds]) speak for it, with the rest of their
/// strands behind them; with no live profile, the first strand shown does.
List<DiveDataSourcesData> shownDataSourceRows(
  List<DiveDataSourcesData> rows, {
  required Set<String> liveSourceIds,
}) {
  if (rows.isEmpty) return const [];
  if (rows.first.isPrimary) return dataSourceStrandOf(rows, rows.first);
  final live = [
    for (final row in rows)
      if (liveSourceIds.contains(row.id)) row,
  ];
  if (live.isEmpty) return dataSourceStrandOf(rows, rows.first);
  final strandOf = dataSourceStrandKeysById(rows);
  final strands = {for (final row in live) strandOf[row.id]};
  return [
    ...live,
    for (final row in rows)
      if (!liveSourceIds.contains(row.id) && strands.contains(strandOf[row.id]))
        row,
  ];
}

/// What [rows] recorded of a dive, read as one recording.
///
/// A Combine keeps one source row and one profile per segment, so no one row
/// of them reports the whole dive. [source] is the first of [rows] with the
/// figures of all segments, worked out as the Combine worked out the dive's:
/// the deepest depth (off a segment's samples where its row reports none),
/// the coldest temperature, the CNS the last segment ended on, the OTU
/// summed, the average over the time under water, and the deco settings of
/// the first segment that reports any. [bottomTimeSeconds] is the segments'
/// summed.
///
/// A recording of one segment, which includes one stored twice, is its first
/// row as it is, with no bottom time worked out here.
typedef WholeRecording = ({
  DiveDataSourcesData source,
  int segmentCount,
  int? bottomTimeSeconds,
});

/// [rows] read as one [WholeRecording]; the first speaks for it.
///
/// [series] is every profile series of the dive.
WholeRecording wholeRecording(
  List<DiveDataSourcesData> rows, {
  required Iterable<ProfileSeries> series,
}) {
  final segments = _segmentsOf(rows);
  if (segments.length < 2) {
    return (source: rows.first, segmentCount: 1, bottomTimeSeconds: null);
  }

  var area = 0.0;
  var weight = 0;
  var bottom = 0;
  final depths = <double>[];
  for (final (index, segment) in segments.indexed) {
    final startMs = _startMs(segment)!;
    final endMs =
        dataSourceRowEndMs(segment) ??
        (index + 1 < segments.length ? _startMs(segments[index + 1]) : null);
    final seconds = endMs == null ? null : (endMs - startMs) ~/ 1000;
    final samples = _samplesOf(segment, series, seconds: seconds);
    final deepest =
        segment.maxDepth ??
        (samples.isEmpty ? null : samples.map((s) => s.depth).reduce(max));
    if (deepest != null) depths.add(deepest);
    final profile = _meanDepth(samples);
    final span = profile?.span ?? seconds ?? 0;
    final average = profile?.mean ?? segment.avgDepth;
    if (average != null && span > 0) {
      area += average * span;
      weight += span;
    }
    bottom +=
        BottomTimeCalculator.secondsFromSamples([
          for (final s in samples) (timestamp: s.timestamp, depth: s.depth),
        ], totalDurationSeconds: seconds) ??
        0;
  }

  final entryMs = _startMs(segments.first)!;
  final exitMs = [for (final s in segments) ?dataSourceRowEndMs(s)];
  final exit = exitMs.isEmpty ? null : exitMs.reduce(max);
  final temps = [
    for (final s in segments)
      if (s.waterTemp case final temp? when isPlausibleWaterTemp(temp)) temp,
  ];
  final cns = [for (final s in segments) ?s.cns];
  final otu = [for (final s in segments) ?s.otu];
  final deco = segments.firstWhere(
    (s) =>
        s.decoAlgorithm != null ||
        s.gradientFactorLow != null ||
        s.gradientFactorHigh != null,
    orElse: () => segments.first,
  );
  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
  return (
    source: rows.first.copyWith(
      maxDepth: Value(depths.isEmpty ? null : depths.reduce(max)),
      avgDepth: Value(weight > 0 ? area / weight : null),
      duration: Value(
        sourceRuntimeSeconds(
          durationSeconds: null,
          entryTimeMs: entryMs,
          exitTimeMs: exit,
        ),
      ),
      waterTemp: Value(temps.isEmpty ? null : temps.reduce(min)),
      entryTime: Value(at(entryMs)),
      exitTime: Value(exit == null ? null : at(exit)),
      surfaceInterval: Value(segments.first.surfaceInterval),
      cns: Value(cns.isEmpty ? null : cns.last),
      otu: Value(otu.isEmpty ? null : otu.reduce((a, b) => a + b)),
      decoAlgorithm: Value(deco.decoAlgorithm),
      gradientFactorLow: Value(deco.gradientFactorLow),
      gradientFactorHigh: Value(deco.gradientFactorHigh),
    ),
    segmentCount: segments.length,
    bottomTimeSeconds: bottom > 0 ? bottom : null,
  );
}

int? _startMs(DiveDataSourcesData row) => row.entryTime?.millisecondsSinceEpoch;

/// The rows of [rows] that follow one another in time, oldest first. A row
/// covering time another already covers is the same part of the dive
/// recorded again (a file and a download of one computer), so only the
/// earlier of them in [rows] counts. A row with no start cannot be placed.
List<DiveDataSourcesData> _segmentsOf(List<DiveDataSourcesData> rows) {
  bool apart(DiveDataSourcesData a, DiveDataSourcesData b) {
    final (first, second) = _startMs(a)! <= _startMs(b)! ? (a, b) : (b, a);
    final gapMs =
        _startMs(second)! - (dataSourceRowEndMs(first) ?? _startMs(first)!);
    return dataSourceRowEndMs(first) == null
        ? gapMs >= _sameStartMs
        : gapMs >= 0;
  }

  if (rows.isEmpty || _startMs(rows.first) == null) {
    return rows.take(1).toList();
  }
  final segments = <DiveDataSourcesData>[];
  for (final row in rows) {
    if (_startMs(row) == null) continue;
    if (segments.every((s) => apart(s, row))) segments.add(row);
  }
  return segments..sort((a, b) => _startMs(a)!.compareTo(_startMs(b)!));
}

/// The samples [row]'s own profile has of a segment [seconds] long, in time
/// order. A Combine puts the surface time between two segments on the
/// profile of one of them, after its samples or, when the segment before has
/// no profile, ahead of them, and that is no part of the segment. Read off
/// the samples themselves, since a row's clock need not be the dive's.
List<ProfileSample> _samplesOf(
  DiveDataSourcesData row,
  Iterable<ProfileSeries> series, {
  required int? seconds,
}) {
  final owned = [
    for (final s in series)
      if (s.sourceId == row.id) s,
  ];
  final live = [
    for (final s in owned)
      if (s.isPrimary) s,
  ];
  final samples = [
    for (final s in live.isEmpty ? liveSeriesOf(owned) : live) ...s.samples,
  ]..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  if (samples.isEmpty || seconds == null) return samples;
  final lastUnderWater = samples.lastWhere(
    (s) => s.depth > 0,
    orElse: () => samples.first,
  );
  final first = samples.first.timestamp;
  final from = lastUnderWater.timestamp <= first + seconds
      ? first
      : samples.last.timestamp - seconds;
  return [
    for (final sample in samples)
      if (sample.timestamp >= from && sample.timestamp <= from + seconds)
        sample,
  ];
}

({double mean, int span})? _meanDepth(List<ProfileSample> samples) {
  final mean = TimeWeightedMean();
  for (final sample in samples) {
    mean.add(sample.timestamp, sample.depth);
  }
  final value = mean.value;
  return value == null || mean.span <= 0
      ? null
      : (mean: value, span: mean.span.toInt());
}

/// [row] with the figures it does not report worked out from what it
/// recorded: the depths from its own profile, the runtime from its entry and
/// exit. A dive showing one of those shows the source's value, not one the
/// diver entered.
DiveDataSourcesData withDerivedFigures(
  DiveDataSourcesData row,
  Iterable<ProfileSeries> series,
) => row.copyWith(
  maxDepth: Value(
    row.maxDepth ??
        sourceMaxDepth(series, sourceId: row.id, computerId: row.computerId),
  ),
  avgDepth: Value(
    row.avgDepth ??
        sourceAvgDepth(series, sourceId: row.id, computerId: row.computerId),
  ),
  duration: Value(
    sourceRuntimeSeconds(
      durationSeconds: row.duration,
      entryTimeMs: _startMs(row),
      exitTimeMs: dataSourceRowEndMs(row),
    ),
  ),
);
