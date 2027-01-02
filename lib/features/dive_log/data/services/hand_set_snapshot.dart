import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';

/// How far a depth may sit off the snapshot and still be the snapshot's:
/// half a foot, what a depth read in feet and written back to the nearest
/// foot can move.
const _depthSlackMeters = 0.16;

/// Half a Fahrenheit degree, for the same round trip of a temperature.
const _temperatureSlackCelsius = 0.3;

/// A minute, for a time read and written back to the minute.
const _timeSlackSeconds = 60;

/// The fields of [stored] the diver most likely corrected before hand-set
/// marks existed (issue #5528): each one the [source] snapshot records,
/// with a value on both sides further apart than a unit round trip moves
/// it. [source] is the dive's primary source as read before a re-parse or
/// resync writes it, the source the dive's values were written from.
///
/// Marks exist only for edits made since #4909, so a value corrected
/// earlier carries none, and a re-parse or resync would replace it without
/// asking. The snapshot records what the source itself reported, and a
/// value that has moved off it was moved by hand. The snapshot records no
/// bottom time, dive mode, conservatism or diluent, so a correction to one
/// of those is out of reach. A value only one side has says nothing: a
/// source may not report it, and a download's snapshot fills an average
/// depth the dive itself leaves empty.
///
/// [depthsFromEdit] says the dive's depths are those of a live profile
/// edit, which a re-parse or resync writes on purpose: they sit off the
/// snapshot because the profile was edited, not because a depth was typed.
///
/// An exit at the dive's start plus its runtime only followed them, so it
/// is no correction of its own: left unnamed, the write puts it at the
/// kept start plus the runtime it writes. A source re-based onto the
/// dive's timeline (a nonzero `time_offset_seconds`) records its own
/// clock's entry and exit, which the dive's need not match, so neither is
/// read.
Set<HandSetField> correctedBeforeMarks(
  Dive stored,
  DiveDataSourcesData? source, {
  bool depthsFromEdit = false,
}) {
  if (source == null) return const {};
  bool apart(num? a, num? b, num slack) =>
      a != null && b != null && (a - b).abs() > slack;
  bool differs(Object? a, Object? b) => a != null && b != null && a != b;
  final start = stored.entryTime ?? stored.diveDateTime;
  final ownClock = (source.timeOffsetSeconds ?? 0) == 0;
  final runtime = stored.runtime;
  final exitFollows =
      runtime != null &&
      !apart(stored.exitTime, start + runtime * 1000, _timeSlackSeconds * 1000);
  return {
    if (!depthsFromEdit &&
        apart(stored.maxDepth, source.maxDepth, _depthSlackMeters))
      HandSetField.maxDepth,
    if (!depthsFromEdit &&
        apart(stored.avgDepth, source.avgDepth, _depthSlackMeters))
      HandSetField.avgDepth,
    if (apart(stored.runtime, source.duration, _timeSlackSeconds))
      HandSetField.runtime,
    if (ownClock &&
        apart(
          start,
          source.entryTime?.millisecondsSinceEpoch,
          _timeSlackSeconds * 1000,
        ))
      HandSetField.entryTime,
    if (ownClock &&
        !exitFollows &&
        apart(
          stored.exitTime,
          source.exitTime?.millisecondsSinceEpoch,
          _timeSlackSeconds * 1000,
        ))
      HandSetField.exitTime,
    if (apart(stored.waterTemp, source.waterTemp, _temperatureSlackCelsius))
      HandSetField.waterTemp,
    if (differs(stored.gradientFactorLow, source.gradientFactorLow))
      HandSetField.gradientFactorLow,
    if (differs(stored.gradientFactorHigh, source.gradientFactorHigh))
      HandSetField.gradientFactorHigh,
    if (differs(stored.decoAlgorithm, source.decoAlgorithm))
      HandSetField.decoAlgorithm,
  };
}

/// The fields of [stored] the diver most likely set themselves, for a switch
/// to another source of the dive (issue #6318).
///
/// [correctedBeforeMarks] compares with one source because a re-parse writes
/// that same source again: a value the source never reported says nothing
/// there. A switch brings in another source, which often fills that gap, so
/// here such a value counts as the diver's when none of [recorded], the
/// dive's source rows, reports it. An entry or exit does not: a source with
/// no times leaves them to the dive.
///
/// [shown] is what the dive shows, as one source. When that is several
/// segments of a combined dive, [segments] are their rows: a value one of
/// them reports is that segment's, not the diver's. [averages] are then the
/// average depths of the dive's computers, each over its whole recording: a
/// Combine averages the samples of all of them together, so an average
/// between theirs is its own.
Set<HandSetField> correctedBeforeSwitch(
  Dive stored, {
  required DiveDataSourcesData shown,
  required Iterable<DiveDataSourcesData> recorded,
  Iterable<DiveDataSourcesData> segments = const [],
  Iterable<double> averages = const [],
  bool depthsFromEdit = false,
}) {
  final average = stored.avgDepth;
  final averageOfCombine =
      average != null &&
      averages.any((a) => average >= a - _depthSlackMeters) &&
      averages.any((a) => average <= a + _depthSlackMeters);
  bool near(num? a, num? b, num slack) =>
      a != null && b != null && (a - b).abs() <= slack;
  Map<HandSetField, bool> agreeing(DiveDataSourcesData row) => {
    if (!depthsFromEdit && stored.maxDepth != null)
      HandSetField.maxDepth: near(
        stored.maxDepth,
        row.maxDepth,
        _depthSlackMeters,
      ),
    if (!depthsFromEdit && stored.avgDepth != null)
      HandSetField.avgDepth: near(
        stored.avgDepth,
        row.avgDepth,
        _depthSlackMeters,
      ),
    if (stored.runtime != null)
      HandSetField.runtime: near(
        stored.runtime,
        row.duration,
        _timeSlackSeconds,
      ),
    if (stored.waterTemp != null)
      HandSetField.waterTemp: near(
        stored.waterTemp,
        row.waterTemp,
        _temperatureSlackCelsius,
      ),
    if (stored.gradientFactorLow != null)
      HandSetField.gradientFactorLow:
          stored.gradientFactorLow == row.gradientFactorLow,
    if (stored.gradientFactorHigh != null)
      HandSetField.gradientFactorHigh:
          stored.gradientFactorHigh == row.gradientFactorHigh,
    if (stored.decoAlgorithm != null)
      HandSetField.decoAlgorithm: stored.decoAlgorithm == row.decoAlgorithm,
  };
  final missing = {
    if (shown.maxDepth == null) HandSetField.maxDepth,
    if (shown.avgDepth == null) HandSetField.avgDepth,
    if (shown.duration == null) HandSetField.runtime,
    if (shown.waterTemp == null) HandSetField.waterTemp,
    if (shown.gradientFactorLow == null) HandSetField.gradientFactorLow,
    if (shown.gradientFactorHigh == null) HandSetField.gradientFactorHigh,
    if (shown.decoAlgorithm == null) HandSetField.decoAlgorithm,
  };
  final ofSegments = [for (final row in segments) agreeing(row)];
  final ofRecorded = [for (final row in recorded) agreeing(row)];
  final corrected = {
    for (final field in correctedBeforeMarks(
      stored,
      shown,
      depthsFromEdit: depthsFromEdit,
    ))
      if (!ofSegments.any((row) => row[field] ?? false)) field,
    // The keys are the fields the dive has a value for.
    for (final field in agreeing(shown).keys)
      if (missing.contains(field) &&
          !ofRecorded.any((row) => row[field] ?? false))
        field,
  };
  return averageOfCombine
      ? corrected.difference({HandSetField.avgDepth})
      : corrected;
}

/// Whether the surface interval of [stored] is the diver's, read as
/// [correctedBeforeSwitch] reads the fields that carry a mark: it has none,
/// though the table editor and a rule can write it.
bool surfaceIntervalSetByHand(
  Dive stored, {
  required DiveDataSourcesData shown,
  required Iterable<DiveDataSourcesData> recorded,
}) {
  final interval = stored.surfaceIntervalSeconds;
  if (interval == null) return false;
  bool near(int? other) =>
      other != null && (interval - other).abs() <= _timeSlackSeconds;
  return shown.surfaceInterval != null
      ? !near(shown.surfaceInterval)
      : !recorded.any((row) => near(row.surfaceInterval));
}

/// Whether [diveId] holds a value the diver corrected before hand-set marks
/// existed, read against its primary source (see [correctedBeforeMarks]). A
/// preview asks this beside [hasHandSetMarks], so a dive with neither is
/// never parsed twice. It does not look for a profile edit, so a dive whose
/// only difference is an edit's depths is parsed once for a preview that
/// then lists nothing.
Future<bool> hasUnmarkedCorrections(AppDatabase db, String diveId) async {
  final dive = await (db.select(
    db.dives,
  )..where((t) => t.id.equals(diveId))).getSingleOrNull();
  if (dive == null) return false;
  final source =
      await (db.select(db.diveDataSources)
            ..where((t) => t.diveId.equals(diveId) & t.isPrimary.equals(true))
            ..limit(1))
          .getSingleOrNull();
  return correctedBeforeMarks(dive, source).isNotEmpty;
}
