/// [degrees] held on the compass: from 0 up to, but not including, 360.
/// So 360 is 0, 725 is 5 and -10 is 350.
double normalizeBearingDegrees(double degrees) {
  final wrapped = degrees % 360;
  // A tiny negative number wraps to a value that rounds to 360 itself.
  return wrapped >= 360 ? 0 : wrapped;
}

/// A compass bearing read from a file or from another device: a number, or
/// text holding one, wrapped onto the compass. Null when [raw] is anything
/// else, so a value nothing can read is stored as none rather than as 0.
double? bearingFromImport(Object? raw) {
  final value = switch (raw) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text.trim()),
    _ => null,
  };
  if (value == null || !value.isFinite) return null;
  return normalizeBearingDegrees(value);
}
