import 'dart:typed_data';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

const int _recordBytes = 16;

/// One GPS fix from a Seacraft ENC `.LOC` file. The time is real UTC.
class SeacraftEncGpsFix {
  final int utcSeconds;
  final GeoPoint position;

  const SeacraftEncGpsFix({required this.utcSeconds, required this.position});
}

/// The usable fixes of a `.LOC` file, in file order.
///
/// Never throws: the file only adds a position to a recording that stands on
/// its own, so an unreadable fix is skipped rather than failing the import.
/// A fix off the globe or at exactly 0/0 (a receiver with no fix yet) is
/// skipped, as is a trailing partial record. The two 16-bit words after the
/// position are not read; their meaning is unknown.
List<SeacraftEncGpsFix> readSeacraftEncLoc(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final fixes = <SeacraftEncGpsFix>[];
  for (var o = 0; o + _recordBytes <= bytes.length; o += _recordBytes) {
    final lat = data.getFloat32(o + 4, Endian.little);
    final lon = data.getFloat32(o + 8, Endian.little);
    if (!lat.isFinite || !lon.isFinite) continue;
    if (lat.abs() > 90 || lon.abs() > 180) continue;
    if (lat == 0 && lon == 0) continue;
    fixes.add(
      SeacraftEncGpsFix(
        utcSeconds: data.getUint32(o, Endian.little),
        position: GeoPoint(lat, lon),
      ),
    );
  }
  return List.unmodifiable(fixes);
}
