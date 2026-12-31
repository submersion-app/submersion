part of 'reparse_service.dart';

/// The dive values a re-parse fills where the dive holds none, from a
/// source whatever its role, as a download of that source fills them. Kept
/// beside the service so its main file does not grow further.
extension _ReparseDiveFill on ReparseService {
  /// Writes over [diveRow] what a source that is not the dive's primary
  /// fills (a secondary, or a segment of a combined dive with no primary):
  /// [surfacePressure] when given (#4208), and the deco settings [parsed]
  /// reports when the dive has none of them, as a secondary download fills
  /// them. They go as one set, so the dive never holds one computer's
  /// factors beside another's algorithm, and a setting the diver set by hand
  /// stays, as the download keeps it. Returns whether a value changed; one
  /// that changes none writes nothing (issue #5529).
  Future<bool> _fillFromSecondarySource({
    required Dive diveRow,
    required pigeon.ParsedDive parsed,
    required double? surfacePressure,
    required DateTime now,
  }) async {
    final fillsDeco =
        diveRow.gradientFactorLow == null &&
        diveRow.gradientFactorHigh == null &&
        diveRow.decoAlgorithm == null &&
        diveRow.decoConservatism == null;
    Value<T?> deco<T>(T? value) => fillsDeco
        ? ReparseService._decoSetting(parsed, value)
        : const Value.absent();
    final fill = keepHandSetFields(
      DivesCompanion(
        surfacePressure: Value.absentIfNull(surfacePressure),
        gradientFactorLow: deco(parsed.gfLow),
        gradientFactorHigh: deco(parsed.gfHigh),
        decoAlgorithm: deco(parsed.decoAlgorithm),
        decoConservatism: deco(parsed.decoConservatism),
      ),
      diveRow,
    ).companion;
    if (changedColumns(fill, diveRow).isEmpty) return false;
    await (db.update(db.dives)..where((t) => t.id.equals(diveRow.id))).write(
      fill.copyWith(updatedAt: Value(now.millisecondsSinceEpoch)),
    );
    return true;
  }

  /// Fills [diveRow]'s empty water temperature from its source rows, the
  /// fill a download runs after every import and a peer runs on every
  /// inbound source row (issue #4333), so a source this re-parse gave a
  /// temperature fills the dive here too, not only on the peers. A
  /// temperature the diver set by hand, cleared included, is left alone.
  /// Returns whether it filled one.
  Future<bool> _fillWaterTempFromSources(Dive diveRow) async {
    final marked = HandSetMarks.fieldsOf(
      HandSetMarks.decode(diveRow.handSetFields),
    );
    if (marked.contains(HandSetField.waterTemp)) return false;
    return await fillDiveWaterTempsFromSources(db, diveIds: [diveRow.id]) > 0;
  }
}
