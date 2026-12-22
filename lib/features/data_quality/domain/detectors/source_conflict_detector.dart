import 'dart:math' as math;

import 'package:collection/collection.dart';

import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/domain/quality_thresholds.dart';
import 'package:submersion/features/data_quality/domain/detectors/quality_detector.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';

class SourceConflictDetector extends QualityDetector {
  const SourceConflictDetector();

  @override
  String get id => 'source_conflict';

  /// v3: a recording that covers only part of the primary's window is
  /// judged within that window, a fragment is known by its times as well,
  /// and identical copies raise one finding (issue #5610).
  /// v4: a logbook that spans the primary is not judged on its length when
  /// other sources of the dive account for the extra time (issue #5925).
  @override
  int get version => 4;
  @override
  QualityCategory get category => QualityCategory.source;

  @override
  List<QualityFinding> detect(DiveQualityContext ctx) {
    // A source's own trace tells its length when its record does not.
    final traces = ctx.sourceSamples;
    final sources = _withoutCopies(
      ctx.sources.where((s) => !_isFragment(s, traces)).toList(),
      traces,
    );
    if (sources.length < 2) return const [];
    final primary =
        sources.firstWhereOrNull((s) => s.isPrimary) ??
        _longest(sources, traces);
    final out = <QualityFinding>[];

    for (final s in sources) {
      if (s.id == primary.id) continue;

      // A recording inside a longer one's window (a logbook runtime that
      // counts a pre-dip and the pause, a second computer worn for one dip
      // of a long session) is part of it: its length says nothing, and its
      // depth is compared with the primary's within its own window. Only a
      // recording (a download, or a source with samples of its own) shows
      // it was partial; a file source without either (an old UDDF export's
      // bottom time as its dive time, #4574) is still judged on its length.
      final recorded =
          s.sourceFormat == 'dive_computer' ||
          (ctx.sourceSamples[s.id]?.isNotEmpty ?? false);
      final window = recorded
          ? _windowWithin(primary, s, placed: ctx.sourceSamples[s.id])
          : null;
      // The samples are the primary series'. A reference that is only the
      // longest source may run on another clock, so its depth within the
      // window is unknown and the depth goes unjudged; its maximum would
      // report every shallow part of a long session. So does a window the
      // primary's trace holds no sample of (a logbook primary without a
      // profile): its whole-dive maximum says nothing about that stretch.
      final double? pd;
      if (window == null) {
        pd = primary.maxDepth;
      } else if (!primary.isPrimary) {
        pd = null;
      } else {
        pd = _maxDepthBetween(ctx.primarySamples, window.from, window.to);
      }
      final sd = s.maxDepth;
      if (pd != null && sd != null && pd > 0) {
        final diff = (pd - sd).abs();
        final tol = math.max(
          QualityThresholds.sourceDepthDiffMinMeters,
          pd * QualityThresholds.sourceDepthDiffFraction,
        );
        if (diff > tol) {
          final ratio = sd / pd;
          out.add(
            make(
              ctx,
              discriminator: 'depth:${s.id}',
              computerId: s.computerId,
              severity: QualitySeverity.warning,
              params: {
                'sourceId': s.id,
                if (!primary.isPrimary) 'referenceIsPrimary': false,
                // Within the source's window, the primary's depth is its
                // deepest over that stretch, not the dive's maximum.
                if (window != null) 'primaryWindowed': true,
                'primaryMaxDepth': pd,
                'sourceMaxDepth': sd,
                'depthRatio': ratio,
                'salinitySettingSuspected':
                    ratio >= QualityThresholds.salinityRatioLow &&
                    ratio <= QualityThresholds.salinityRatioHigh,
              },
            ),
          );
        }
      }

      final pdur = primary.duration;
      final sdur = s.duration;
      if (window == null &&
          !_extraLengthAccountedFor(primary, s, ctx.sources) &&
          pdur != null &&
          sdur != null &&
          pdur > 0 &&
          (pdur - sdur).abs() >
              pdur * QualityThresholds.sourceDurationDiffFraction) {
        out.add(
          make(
            ctx,
            discriminator: 'duration:${s.id}',
            computerId: s.computerId,
            severity: QualitySeverity.info,
            params: {
              'sourceId': s.id,
              if (!primary.isPrimary) 'referenceIsPrimary': false,
              'primarySeconds': pdur,
              'sourceSeconds': sdur,
            },
          ),
        );
      }

      final pt = primary.waterTemp;
      final st = s.waterTemp;
      if (pt != null &&
          st != null &&
          (pt - st).abs() > QualityThresholds.sourceTempDiffC) {
        out.add(
          make(
            ctx,
            discriminator: 'temp:${s.id}',
            computerId: s.computerId,
            severity: QualitySeverity.info,
            params: {
              'sourceId': s.id,
              if (!primary.isPrimary) 'referenceIsPrimary': false,
              'primaryTempC': pt,
              'sourceTempC': st,
            },
          ),
        );
      }
    }
    return out;
  }

  /// A recording of known length shorter than a minute, such as a computer
  /// logging a surface dip before the real descent. Its length is its
  /// duration, else the span from entry to exit, else the span of its own
  /// trace in [traces] (#5610). A recording of unknown length is still
  /// compared.
  static bool _isFragment(
    DiveDataSource s,
    Map<String, List<QualitySample>> traces,
  ) {
    final d = _lengthOf(s, traces);
    return d != null && d < QualityThresholds.sourceFragmentMaxSeconds;
  }

  /// [s]'s length in seconds: its duration, else entry to exit, else the
  /// span of its own trace in [traces] (a recording whose record keeps no
  /// times still has the samples it logged).
  static int? _lengthOf(
    DiveDataSource s, [
    Map<String, List<QualitySample>> traces = const {},
  ]) {
    final d = s.duration;
    if (d != null) return d;
    final entry = s.entryTime;
    final exit = s.exitTime;
    if (entry != null && exit != null) {
      final span = exit.difference(entry).inSeconds;
      // An exit before the entry is a clock or time zone mix-up, not a
      // length.
      if (span >= 0) return span;
    }
    final trace = traces[s.id];
    if (trace == null || trace.length < 2) return null;
    return trace.last.t - trace.first.t;
  }

  /// [s]'s window as seconds from [primary]'s entry, when it lies inside
  /// [primary]'s own (with [QualityThresholds.sourceWindowSlackSeconds] of
  /// slack either side) and is shorter by more than the duration tolerance;
  /// null when either has no known times or [s] is not partial.
  ///
  /// [placed] is [s]'s own trace where the dive places it on the primary's
  /// timeline. A consolidation corrects a computer's wrong clock there, so a
  /// trace that spans time is the window; the entry times, which keep the
  /// clock's error, are read only without one.
  static ({int from, int to})? _windowWithin(
    DiveDataSource primary,
    DiveDataSource s, {
    List<QualitySample>? placed,
  }) {
    final pLength = _lengthOf(primary);
    if (pLength == null || pLength <= 0) return null;
    final int from;
    final int sLength;
    if (placed != null &&
        placed.length >= 2 &&
        placed.last.t > placed.first.t) {
      from = placed.first.t;
      sLength = placed.last.t - placed.first.t;
    } else {
      final pEntry = primary.entryTime;
      final sEntry = s.entryTime;
      final length = _lengthOf(s);
      if (pEntry == null || sEntry == null || length == null) return null;
      from = sEntry.difference(pEntry).inSeconds;
      sLength = length;
    }
    if (pLength - sLength <=
        pLength * QualityThresholds.sourceDurationDiffFraction) {
      return null;
    }
    final to = from + sLength;
    const slack = QualityThresholds.sourceWindowSlackSeconds;
    if (from < -slack || to > pLength + slack) return null;
    return (from: from, to: to);
  }

  /// Whether [s] spans [primary] and other sources of the dive account for
  /// the time it runs past it (issue #5925): a logbook runtime that counts a
  /// pre-dip, the pause and the main dive, next to the pre-dip as a source of
  /// its own and the download as primary.
  ///
  /// [s] spans [primary] when it starts no later and ends no earlier, each
  /// within [QualityThresholds.sourceWindowSlackSeconds]. Each part where it
  /// runs past by more than that is accounted for by the other sources lying
  /// in that part: one starts (before) or ends (after) with [s], and no pause
  /// between them and the primary is longer than
  /// [QualityThresholds.sourceSegmentMaxPauseSeconds], which would make it a
  /// surface interval before a second dive. Read from entry times and the
  /// lengths compared below, so a logbook without a trace of its own is
  /// covered; a source without known times takes no part.
  static bool _extraLengthAccountedFor(
    DiveDataSource primary,
    DiveDataSource s,
    List<DiveDataSource> all,
  ) {
    final p = _span(primary);
    final sp = _span(s);
    if (p == null || sp == null) return false;
    const slack = QualityThresholds.sourceWindowSlackSeconds;
    if (sp.from > p.from + slack || sp.to < p.to - slack) return false;
    final before = p.from - sp.from > slack;
    final after = sp.to - p.to > slack;
    // A source that does not run past the primary is not longer than it.
    if (!before && !after) return false;
    // A segment beside the primary may reach into it by the slack, but by
    // no more than half of it: a source over most of a primary shorter than
    // the slack records the dive, not a part outside it. A copy of [s] (one
    // left out of the comparison is still among the dive's sources) is no
    // segment either, however it lies.
    final overlap = math.min(slack, (p.to - p.from) ~/ 2);
    final others = all
        .where((o) => o.id != s.id && o.id != primary.id)
        .map(_span)
        .nonNulls
        .where((o) => o != sp)
        .toList();
    if (before &&
        !_partAccountedFor(
          from: sp.from,
          to: p.from,
          parts: others
              .where(
                (o) => o.from >= sp.from - slack && o.to <= p.from + overlap,
              )
              .toList(),
          anchoredAtStart: true,
        )) {
      return false;
    }
    if (after &&
        !_partAccountedFor(
          from: p.to,
          to: sp.to,
          parts: others
              .where((o) => o.from >= p.to - overlap && o.to <= sp.to + slack)
              .toList(),
          anchoredAtStart: false,
        )) {
      return false;
    }
    return true;
  }

  /// Whether [parts] account for the stretch from [from] to [to]: the one at
  /// the far end ([from] when [anchoredAtStart], else [to]) meets it within
  /// [QualityThresholds.sourceWindowSlackSeconds], and no stretch between
  /// them, or between them and the primary at the other end, is longer than
  /// [QualityThresholds.sourceSegmentMaxPauseSeconds].
  static bool _partAccountedFor({
    required int from,
    required int to,
    required List<({int from, int to})> parts,
    required bool anchoredAtStart,
  }) {
    if (parts.isEmpty) return false;
    const slack = QualityThresholds.sourceWindowSlackSeconds;
    const maxPause = QualityThresholds.sourceSegmentMaxPauseSeconds;
    final sorted = parts.sortedBy<num>((o) => o.from);
    final firstFrom = sorted.first.from;
    final lastTo = sorted.map((o) => o.to).max;
    if (anchoredAtStart ? firstFrom - from > slack : to - lastTo > slack) {
      return false;
    }
    var reach = from;
    for (final o in sorted) {
      if (o.from - reach > maxPause) return false;
      reach = math.max(reach, o.to);
    }
    return to - reach <= maxPause;
  }

  /// [s]'s span in seconds since the epoch: from its entry over its length
  /// as the comparison reads it (the duration, else entry to exit), so a
  /// mistyped duration is not excused by a right exit time; null without an
  /// entry or a positive length (a zero length is an unusable record, not a
  /// segment that lasted no time, as in `sourceRuntimeSeconds`).
  static ({int from, int to})? _span(DiveDataSource s) {
    final entry = s.entryTime;
    if (entry == null) return null;
    final length = _lengthOf(s);
    if (length == null || length <= 0) return null;
    final from = entry.millisecondsSinceEpoch ~/ 1000;
    return (from: from, to: from + length);
  }

  /// The deepest of [samples] from [from] to [to], or null when none lies
  /// in that window.
  static double? _maxDepthBetween(
    List<QualitySample> samples,
    int from,
    int to,
  ) {
    double? deepest;
    for (final p in samples) {
      if (p.t < from || p.t > to) continue;
      if (deepest == null || p.depth > deepest) deepest = p.depth;
    }
    return deepest;
  }

  /// [sources] with every copy of one recording but the first left out: the
  /// same entry, length and depth imported more than once (a logbook and two
  /// downloads under different model names) is one recording (#5610). The
  /// primary, when it is among a group, is the one kept.
  static List<DiveDataSource> _withoutCopies(
    List<DiveDataSource> sources,
    Map<String, List<QualitySample>> traces,
  ) {
    final keptByKey = <(int, int, int), List<DiveDataSource>>{};
    final ordered = [
      ...sources.where((s) => s.isPrimary),
      ...sources.where((s) => !s.isPrimary),
    ];
    final kept = <DiveDataSource>[];
    for (final s in ordered) {
      final entry = s.entryTime;
      final length = _lengthOf(s, traces);
      final depth = s.maxDepth;
      // Only a recording known by entry, length and depth can be told to
      // be a copy.
      if (entry != null && length != null && depth != null) {
        final key = (
          entry.millisecondsSinceEpoch ~/ 1000,
          length,
          (depth * 10).round(),
        );
        final alike = keptByKey.putIfAbsent(key, () => []);
        // A copy reads the same water too: two sources that disagree on it
        // are two recordings, and their temperatures are compared below.
        if (alike.any((k) => !_tempsDisagree(k, s))) continue;
        alike.add(s);
      }
      kept.add(s);
    }
    return kept;
  }

  static bool _tempsDisagree(DiveDataSource a, DiveDataSource b) {
    final ta = a.waterTemp;
    final tb = b.waterTemp;
    return ta != null &&
        tb != null &&
        (ta - tb).abs() > QualityThresholds.sourceTempDiffC;
  }

  /// With no source marked primary, the longest recording is the reference,
  /// and the deeper one when two are equally long.
  static DiveDataSource _longest(
    List<DiveDataSource> sources,
    Map<String, List<QualitySample>> traces,
  ) {
    return sources.reduce((best, s) {
      final byLength = (_lengthOf(s, traces) ?? 0).compareTo(
        _lengthOf(best, traces) ?? 0,
      );
      if (byLength != 0) return byLength > 0 ? s : best;
      return (s.maxDepth ?? 0) > (best.maxDepth ?? 0) ? s : best;
    });
  }
}
