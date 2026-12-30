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
String canonicalTransmitterSerialSql(String column) =>
    "CASE WHEN TRIM($column) GLOB '*[^0-9]*' THEN TRIM($column) "
    "ELSE LTRIM(TRIM($column), '0') END";

/// Whether two start pressures, in bar, can be one cylinder's: the same log
/// read through two paths (an export's whole psi, a raw log's 2 psi steps, a
/// file's pascals) differs only by unit rounding, a fraction of a bar. Used
/// to confirm a pairing before a cylinder takes a transmitter serial, since
/// a wrong serial would carry another cylinder's role and size (#4388).
bool sameCylinderStartPressure(double a, double b) => (a - b).abs() <= 1.0;
