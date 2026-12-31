/// Canonical form of an air-integration transmitter serial.
///
/// The serial identifies a physical cylinder across dive computers, so
/// anything that is not a real serial must read as "no transmitter" rather
/// than as an identity two unrelated tanks could share. libdivecomputer
/// reports zero for "none"; a file or peer that stringifies that, or pads it,
/// must not smuggle it back in as `"0"`.
///
/// A computer reports the serial as a number, while the label on the
/// transmitter and the computer's own setup screen print it with leading
/// zeros: 076287 is 76287 (issue #3367). So a serial of digits only drops
/// them. One with any other character keeps its zeros, which may be part of
/// what identifies it.
///
/// Returns the canonical serial, or null for null, blank, whitespace, or a
/// value that is only zeros.
String? normalizeTransmitterSerial(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  final serial = _digits.hasMatch(trimmed)
      ? trimmed.replaceFirst(_leadingZeros, '')
      : trimmed;
  return serial.isEmpty ? null : serial;
}

final RegExp _digits = RegExp(r'^[0-9]+$');
final RegExp _leadingZeros = RegExp('^0+');

/// [normalizeTransmitterSerial] as a SQL expression over [column], for a
/// query that compares stored serials: a row can hold one as it was typed,
/// from an older app version or a peer. "No serial" is an empty string where
/// the column is set, and NULL where it is not.
String canonicalTransmitterSerialSql(String column) {
  final trimmed = 'TRIM($column, $_whitespaceSql)';
  return "CASE WHEN $trimmed GLOB '*[^0-9]*' THEN $trimmed "
      "ELSE LTRIM($trimmed, '0') END";
}

/// Every character `String.trim` strips. SQL's own TRIM takes only spaces,
/// so a serial stored with a tab would read as one here and not in Dart.
const String _whitespaceSql =
    'char(9, 10, 11, 12, 13, 32, 133, 160, 5760, 8192, 8193, 8194, 8195, '
    '8196, 8197, 8198, 8199, 8200, 8201, 8202, 8232, 8233, 8239, 8287, '
    '12288, 65279)';

/// Whether two start pressures, in bar, can be one cylinder's: the same log
/// read through two paths (an export's whole psi, a raw log's 2 psi steps, a
/// file's pascals) differs only by unit rounding, a fraction of a bar. Used
/// to confirm a pairing before a cylinder takes a transmitter serial, since
/// a wrong serial would carry another cylinder's role and size (#4388).
bool sameCylinderStartPressure(double a, double b) => (a - b).abs() <= 1.0;
