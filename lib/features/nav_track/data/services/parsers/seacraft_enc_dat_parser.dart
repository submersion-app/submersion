import 'dart:typed_data';

import 'package:submersion/features/nav_track/data/services/parsers/parsed_nav_track.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_marker.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';

/// Bytes per record in a Seacraft ENC `.DAT` file.
const int kSeacraftEncDatRecordBytes = 36;

/// One record of a Seacraft ENC `.DAT` file, with the console's scaling
/// applied but nothing else interpreted: the time is real UTC and [aux] is
/// the raw battery/marker word (design spec
/// 2026-12-09-seacraft-enc-ble-import-design.md, "`NNN.DAT`").
class SeacraftEncRecord {
  final int utcSeconds;
  final double north;
  final double east;
  final double depth;
  final double course;
  final double pitch;
  final double roll;
  final double distance;
  final double speedMetresPerMinute;
  final double temperature;

  /// Battery volts x 100, or a marker the console set when negative.
  final int aux;

  const SeacraftEncRecord({
    required this.utcSeconds,
    required this.north,
    required this.east,
    required this.depth,
    required this.course,
    required this.pitch,
    required this.roll,
    required this.distance,
    required this.speedMetresPerMinute,
    required this.temperature,
    required this.aux,
  });
}

/// The records of a `.DAT` file. Throws [NavTrackParseException] when the
/// file is not a whole number of records; an empty file has none.
List<SeacraftEncRecord> readSeacraftEncDat(Uint8List bytes) {
  if (bytes.length % kSeacraftEncDatRecordBytes != 0) {
    throw NavTrackParseException(
      '.DAT file of ${bytes.length} byte(s) is not a whole number of '
      '$kSeacraftEncDatRecordBytes-byte records',
    );
  }
  final data = ByteData.sublistView(bytes);
  final count = bytes.length ~/ kSeacraftEncDatRecordBytes;
  validateNavTrackPointCount(count);
  return List.unmodifiable([
    for (var i = 0; i < count; i++)
      _record(data, i * kSeacraftEncDatRecordBytes),
  ]);
}

SeacraftEncRecord _record(ByteData d, int o) => SeacraftEncRecord(
  utcSeconds: d.getUint32(o, Endian.little),
  north: d.getFloat32(o + 4, Endian.little),
  east: d.getFloat32(o + 8, Endian.little),
  depth: d.getFloat32(o + 12, Endian.little),
  course: d.getInt16(o + 16, Endian.little) / 10,
  pitch: d.getInt16(o + 18, Endian.little) / 10,
  roll: d.getInt16(o + 20, Endian.little) / 10,
  distance: d.getFloat32(o + 24, Endian.little),
  speedMetresPerMinute: d.getInt16(o + 28, Endian.little) / 10,
  temperature: d.getInt16(o + 30, Endian.little) / 100,
  aux: d.getInt16(o + 32, Endian.little),
);

/// [records] as route points and markers, with the same rules as the CSV
/// parser (`parseSeacraftEncCsv`), so a route reads the same whichever way
/// it arrived:
///
/// - The time becomes the app's wall-clock-as-UTC by adding
///   [utcOffsetMinutes]; the console itself records real UTC.
/// - A negative battery word after the first record is a marker; the first
///   record's never is.
/// - A depth above -1 m is clamped to the surface, anything higher rejects
///   the file, as does a time going backwards or a non-finite position.
///
/// Positions come back as recorded, not rebased: the caller needs the
/// console's own frame to place GPS fixes and the plan origin first.
({List<NavTrackPoint> points, List<NavTrackMarker> markers})
navTrackPointsFromEnc(
  List<SeacraftEncRecord> records, {
  required int utcOffsetMinutes,
}) {
  if (records.length < 2) {
    throw const NavTrackParseException(
      'file has fewer than two samples',
      reason: NavTrackParseReason.tooShort,
    );
  }
  final shift = utcOffsetMinutes * 60;
  final points = <NavTrackPoint>[];
  final markers = <NavTrackMarker>[];
  int? lastTime;
  for (var i = 0; i < records.length; i++) {
    final r = records[i];
    final recordNumber = i + 1;
    if (lastTime != null && r.utcSeconds < lastTime) {
      throw NavTrackParseException(
        'Record $recordNumber: timestamp goes backwards',
        reason: NavTrackParseReason.badData,
      );
    }
    lastTime = r.utcSeconds;
    if (!r.north.isFinite || !r.east.isFinite || !r.depth.isFinite) {
      throw NavTrackParseException(
        'Record $recordNumber: non-finite position',
        reason: NavTrackParseReason.badData,
      );
    }
    var depth = r.depth;
    if (depth < -1) {
      throw NavTrackParseException(
        'Record $recordNumber: depth ${depth}m is implausibly above the '
        'surface',
        reason: NavTrackParseReason.badData,
      );
    }
    if (depth < 0) depth = 0;

    double? battery = r.aux / 100;
    if (r.aux < 0) {
      if (i > 0) {
        markers.add(NavTrackMarker(index: points.length, rawValue: r.aux));
      }
      battery = null;
    }

    points.add(
      NavTrackPoint(
        timestamp: r.utcSeconds + shift,
        north: r.north,
        east: r.east,
        depth: depth,
        course: r.course >= 0 && r.course <= 360 ? r.course : null,
        pitch: r.pitch,
        roll: r.roll,
        distance: r.distance.isFinite ? r.distance : null,
        // The console logs m/min; every other speed field in the app is SI.
        speed: r.speedMetresPerMinute / 60.0,
        temperature: r.temperature,
        batteryVolts: battery,
      ),
    );
  }
  return (
    points: List.unmodifiable(points),
    markers: List.unmodifiable(markers),
  );
}
