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
