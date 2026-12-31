/// The fix ([latitude], [longitude]) as a usable position, or null when
/// either is missing or not finite, when it is one of libdivecomputer's
/// no-fix pairs, (0,0) and (-1,-1), or when it lies off the globe (latitude
/// past 90 degrees or longitude past 180). Checked as a pair, so a bad half
/// never leaves the other written on its own.
({double latitude, double longitude})? parsedGpsFix(
  double? latitude,
  double? longitude,
) {
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite) {
    return null;
  }
  if (latitude == 0.0 && longitude == 0.0) return null;
  if (latitude == -1.0 && longitude == -1.0) return null;
  if (latitude.abs() > 90 || longitude.abs() > 180) return null;
  return (latitude: latitude, longitude: longitude);
}
