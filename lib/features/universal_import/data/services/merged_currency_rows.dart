/// Points the currency [rows] of a merged batch at the certifications that
/// survived folding (issue #6150).
///
/// [resolve] maps a folded certification's id to its survivor's. Two backups
/// of one logbook then hold the same row for one certification, so a repeat
/// of [identityField] on one certification is dropped: the first file wins,
/// as it does for the certification itself.
List<Map<String, dynamic>> currencyRowsOfSurvivors(
  List<Map<String, dynamic>> rows, {
  required String identityField,
  required String Function(String ref) resolve,
}) {
  final seen = <(Object?, Object?)>{};
  return [
    for (final row in rows)
      if (_resolved(row, resolve) case final resolved
          when seen.add((
            resolved['certificationRef'],
            resolved[identityField],
          )))
        resolved,
  ];
}

Map<String, dynamic> _resolved(
  Map<String, dynamic> row,
  String Function(String ref) resolve,
) => switch (row['certificationRef']) {
  final String ref => {...row, 'certificationRef': resolve(ref)},
  _ => row,
};
