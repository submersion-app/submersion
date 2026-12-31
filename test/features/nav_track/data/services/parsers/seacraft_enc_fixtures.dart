import 'dart:typed_data';

/// Synthetic Seacraft ENC binary files for tests. Every value is invented;
/// no recording from a real console is kept in the repository.

/// One `.DAT` record as the console writes it (36 bytes, little endian).
class EncRecordSpec {
  const EncRecordSpec({
    required this.utcSeconds,
    this.north = 0,
    this.east = 0,
    this.depth = 0,
    this.course10 = 0,
    this.pitch10 = 0,
    this.roll10 = 0,
    this.distance = 0,
    this.speed10 = 0,
    this.temp100 = 2000,
    this.aux = 400,
  });

  final int utcSeconds;
  final double north;
  final double east;
  final double depth;
  final int course10;
  final int pitch10;
  final int roll10;
  final double distance;
  final int speed10;
  final int temp100;
  final int aux;
}

Uint8List encDat(List<EncRecordSpec> records) {
  final data = ByteData(records.length * 36);
  for (var i = 0; i < records.length; i++) {
    final r = records[i];
    final o = i * 36;
    data
      ..setUint32(o, r.utcSeconds, Endian.little)
      ..setFloat32(o + 4, r.north, Endian.little)
      ..setFloat32(o + 8, r.east, Endian.little)
      ..setFloat32(o + 12, r.depth, Endian.little)
      ..setInt16(o + 16, r.course10, Endian.little)
      ..setInt16(o + 18, r.pitch10, Endian.little)
      ..setInt16(o + 20, r.roll10, Endian.little)
      ..setInt16(o + 22, 0x7EF1, Endian.little)
      ..setFloat32(o + 24, r.distance, Endian.little)
      ..setInt16(o + 28, r.speed10, Endian.little)
      ..setInt16(o + 30, r.temp100, Endian.little)
      ..setInt16(o + 32, r.aux, Endian.little)
      ..setInt16(o + 34, 0x3F81, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// One `.LOC` record (16 bytes, little endian).
Uint8List encLoc(List<({int utcSeconds, double lat, double lon})> fixes) {
  final data = ByteData(fixes.length * 16);
  for (var i = 0; i < fixes.length; i++) {
    final f = fixes[i];
    final o = i * 16;
    data
      ..setUint32(o, f.utcSeconds, Endian.little)
      ..setFloat32(o + 4, f.lat, Endian.little)
      ..setFloat32(o + 8, f.lon, Endian.little)
      ..setUint16(o + 12, 4000 + i, Endian.little)
      ..setUint16(o + 14, 30, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// A `.T` settings file, optionally with a plan starting at [planLat] /
/// [planLon].
String encSettings({
  String mode = 'M-P',
  double? planLat,
  double? planLon,
  bool header = true,
}) {
  final plan = planLat == null
      ? ''
      : '@Test_Plan\n#1\n\$${planLat.toStringAsFixed(6)} '
            '${planLon!.toStringAsFixed(6)} 0\n-120 80 0\n##END\r\n';
  return '${header ? '@@@1700000000 - ' : ''}MODE:$mode\r\n\r\n'
      'CALIB:  15d, 94.7%, 45.9uT\r\n'
      'DECL=+1.5\r\n'
      'DEV=+0.0\r\n'
      'LOG:  EXT, 1550 pp100m\r\n'
      'INST.ANGLE=-29.7\r\n\r\n'
      'Target:\r\n'
      'SEL 1\r\n\r\n'
      'PLAN:\r\n'
      '$plan';
}
