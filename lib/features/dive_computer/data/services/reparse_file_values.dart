import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';

/// Whether decoding [source]'s stored log is the first decoding of a log kept
/// from a MacDive logbook (issue #4165).
///
/// The diver can correct a dive in MacDive, so what MacDive recorded wins
/// over the log, as in an import that decodes the log at once. Nothing in the
/// dive tells a corrected value apart: the source row was filled from the
/// same file. A Shearwater export is not one of these, since its import takes
/// the log's own values.
bool macDiveValuesWin(DiveDataSourcesData source) =>
    source.rawData != null &&
    source.sourceFileFormat == ImportFormat.macdiveSqlite.name &&
    source.lastParsedAt == null;

/// [parse], the dive row a first decoding would write over [stored], with
/// every value MacDive recorded left as stored.
///
/// The exit and the bottom time follow the runtime that stays. No mark is
/// needed for later re-parses: the source row holds the computer's values
/// from now on, which is how they tell a corrected one.
DivesCompanion withMacDiveValues(DivesCompanion parse, Dive stored) {
  const recorded = [
    HandSetField.maxDepth,
    HandSetField.avgDepth,
    HandSetField.runtime,
    HandSetField.waterTemp,
    HandSetField.gradientFactorLow,
    HandSetField.gradientFactorHigh,
    HandSetField.decoAlgorithm,
  ];
  final left = recorded
      .where((field) => field.valueIn(stored) != null)
      .fold(parse, (c, field) => field.leaveOut(c));
  final runtime = stored.runtime;
  if (runtime == null) return left;
  final written = stored.copyWithCompanion(left);
  final bottomTime = written.bottomTime;
  return left.copyWith(
    exitTime: Value(
      (written.entryTime ?? written.diveDateTime) + runtime * 1000,
    ),
    bottomTime: bottomTime != null && bottomTime > runtime
        ? Value(runtime)
        : null,
  );
}

/// [parse], the cylinder row a first decoding would write over [stored], with
/// every value MacDive recorded left as stored.
///
/// One the computer reads differently, [readings] being the pressures only
/// the samples carry, is marked as the diver's: a cylinder has no source row
/// to compare with, so a later re-parse would replace it.
DiveTanksCompanion withMacDiveCylinder(
  DiveTanksCompanion parse,
  DiveTank stored, {
  ({double? start, double? end})? readings,
}) {
  final read = stored.copyWithCompanion(
    parse.copyWith(
      startPressure: parse.startPressure.present
          ? null
          : Value.absentIfNull(readings?.start),
      endPressure: parse.endPressure.present
          ? null
          : Value.absentIfNull(readings?.end),
    ),
  );
  final recorded = [
    CylinderHandSetField.gasMix,
    if (stored.startPressure != null) CylinderHandSetField.startPressure,
    if (stored.endPressure != null) CylinderHandSetField.endPressure,
    if ((stored.volume ?? 0) > 0) CylinderHandSetField.volume,
  ];
  final left = recorded.fold(parse, (c, field) => field.leaveOut(c));
  final corrected = {
    for (final field in recorded)
      if (_apart(field, stored, read)) field.name,
  };
  if (corrected.isEmpty) return left;
  return left.copyWith(
    handSetFields: Value(
      HandSetMarks.encode({
        ...HandSetMarks.decode(stored.handSetFields),
        ...corrected,
      }),
    ),
  );
}

/// Whether [a] and [b] hold values of [field] further apart than reading one
/// value through two files moves it.
bool _apart(CylinderHandSetField field, DiveTank a, DiveTank b) =>
    switch (field) {
      CylinderHandSetField.gasMix =>
        (a.o2Percent - b.o2Percent).abs() > 0.5 ||
            (a.hePercent - b.hePercent).abs() > 0.5,
      CylinderHandSetField.startPressure => !sameCylinderStartPressure(
        a.startPressure!,
        b.startPressure!,
      ),
      CylinderHandSetField.endPressure => !sameCylinderStartPressure(
        a.endPressure!,
        b.endPressure!,
      ),
      CylinderHandSetField.volume => (a.volume! - b.volume!).abs() > 0.2,
      CylinderHandSetField.role => a.tankRole != b.tankRole,
    };
