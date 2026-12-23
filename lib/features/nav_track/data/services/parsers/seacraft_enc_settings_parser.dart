import 'dart:typed_data';

import 'package:submersion/core/utils/utf8_or_latin1.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// What a Seacraft ENC `.T` file says about a recording: its settings under
/// the console's own names, and the dive plan the route was driven with,
/// whose start point is the origin of the recording's north/east frame
/// (design specs 2026-12-09-seacraft-enc-ble-import-design.md, "`NNN.T`",
/// and 2026-12-19-seacraft-enc-plan-and-source-names-design.md).
class SeacraftEncSettings {
  /// `MODE`, `CALIB`, `DECL`, `DEV`, `LOG`, `INST.ANGLE` and `SEL`, as the
  /// file wrote them; only those present.
  final Map<String, String> values;

  /// The dive plan, or null when the file has none.
  final SeacraftEncPlan? plan;

  /// When the plan was loaded onto the console (`@@@<unix seconds>`), in
  /// UTC; null on recordings without that header.
  final DateTime? planLoadedAt;

  const SeacraftEncSettings({
    required this.values,
    this.plan,
    this.planLoadedAt,
  });

  /// The plan's `$` point, or null without a plan or with an implausible one.
  GeoPoint? get planOrigin => plan?.origin;

  /// The selected target (`SEL n`) as a 1-based waypoint number
  /// ([SeacraftEncWaypoint.number]), or null when it names none of the
  /// plan's waypoints (D7), a dropped one included.
  int? get selectedWaypoint {
    final n = int.tryParse(values['SEL'] ?? '');
    if (n == null) return null;
    return plan?.waypointNumbered(n) == null ? null : n;
  }
}

/// A dive plan from a `.T` file: its name, its start point and its
/// waypoints in metres from that start point.
class SeacraftEncPlan {
  /// The plan's name (`@<name>`), or null.
  final String? name;

  /// The start point (`$<lat> <lon>`), or null when missing or implausible.
  final GeoPoint? origin;

  /// The waypoints in file order.
  final List<SeacraftEncWaypoint> waypoints;

  const SeacraftEncPlan({this.name, this.origin, this.waypoints = const []});

  /// The waypoint the console numbers [number], or null when the plan has
  /// none by that number or it was dropped.
  SeacraftEncWaypoint? waypointNumbered(int number) {
    for (final waypoint in waypoints) {
      if (waypoint.number == number) return waypoint;
    }
    return null;
  }
}

/// One waypoint of a plan, in metres from the plan's start point: north
/// first, then east (D1), and a third value seen as 0 in every plan so far
/// (D2).
class SeacraftEncWaypoint {
  /// The number the console gives it: its 1-based place among the plan's
  /// waypoint lines, counting lines the parser could not read or dropped,
  /// so it matches `SEL` and the console's own numbering.
  final int number;
  final double north;
  final double east;
  final double z;
  final String? name;

  const SeacraftEncWaypoint({
    required this.number,
    required this.north,
    required this.east,
    this.z = 0,
    this.name,
  });
}

/// The latest second DateTime can hold (8.64e15 ms).
const _maxUnixSeconds = 8640000000000;

/// The farthest a waypoint may lie north or east of the plan's start point,
/// in metres. A scooter dive covers a few kilometres; an offset past this is
/// damage, and one large enough overflows the distance and the map's
/// projection into NaN, which would reach the route map (#5921).
const _maxWaypointOffsetMetres = 100000.0;

const _keys = {'MODE', 'CALIB', 'DECL', 'DEV', 'LOG', 'INST.ANGLE', 'SEL'};

final _keyValue = RegExp(r'^([A-Z.]+)\s*[:=\s]\s*(.*)$');
final _loadedAt = RegExp(r'^@@@\s*(\d+)');
const _number = r'(-?\d+(?:\.\d+)?)';
final _planOrigin = RegExp(r'^\$\s*' + _number + r'\s+' + _number);
final _waypoint = RegExp(
  '^$_number\\s+$_number(?:\\s+$_number)?(?:\\s+(.*))?\$',
);

/// Reads a `.T` file. Never throws: the settings only describe a recording
/// that stands on its own.
SeacraftEncSettings readSeacraftEncSettings(Uint8List bytes) {
  // The console writes names as UTF-8 (#6035).
  final text = decodeUtf8OrLatin1(bytes);
  final values = <String, String>{};
  DateTime? loadedAt;
  String? planName;
  GeoPoint? origin;
  var hasOriginLine = false;
  final waypoints = <SeacraftEncWaypoint>[];
  // Every waypoint line takes a number, also one that is then skipped, so
  // the kept waypoints keep the console's numbers (SEL counts them).
  var waypointLines = 0;
  var inPlan = false;
  var planEnded = false;
  for (var line in text.split(RegExp(r'\r?\n'))) {
    line = line.trim();
    if (line.isEmpty) continue;
    if (!inPlan && line.startsWith('PLAN:')) {
      inPlan = true;
      continue;
    }
    if (inPlan) {
      // The start point is read as before #5921: the first plausible `$`
      // line anywhere after `PLAN:`, since it feeds the route's fallback
      // anchor (D4: the anchor logic does not change).
      if (line.startsWith(r'$')) {
        hasOriginLine = true;
        origin ??= _originOf(line);
        continue;
      }
      if (planEnded) continue;
      if (line.startsWith('##')) {
        planEnded = true;
        continue;
      }
      if (line.startsWith('@')) {
        final name = line.substring(1).trim();
        if (name.isNotEmpty) planName ??= name;
        continue;
      }
      if (line.startsWith('#')) continue;
      final number = ++waypointLines;
      final match = _waypoint.firstMatch(line);
      if (match == null) continue;
      final north = double.parse(match.group(1)!);
      final east = double.parse(match.group(2)!);
      // Written as `!(x <= max)` so an infinite value is dropped too.
      if (!(north.abs() <= _maxWaypointOffsetMetres) ||
          !(east.abs() <= _maxWaypointOffsetMetres)) {
        continue;
      }
      final name = match.group(4)?.trim();
      waypoints.add(
        SeacraftEncWaypoint(
          number: number,
          north: north,
          east: east,
          z: double.tryParse(match.group(3) ?? '') ?? 0,
          name: name == null || name.isEmpty ? null : name,
        ),
      );
      continue;
    }
    final loaded = _loadedAt.firstMatch(line);
    if (loaded != null) {
      final seconds = int.tryParse(loaded.group(1)!);
      // Within DateTime's range: a damaged header must not fail the route.
      if (seconds != null && seconds > 0 && seconds <= _maxUnixSeconds) {
        loadedAt = DateTime.fromMillisecondsSinceEpoch(
          seconds * 1000,
          isUtc: true,
        );
      }
    }
    // The plan header puts the mode after the upload time:
    // `@@@<time> - MODE:M-P`.
    final modeAt = line.indexOf('MODE:');
    if (modeAt > 0) line = line.substring(modeAt);
    final match = _keyValue.firstMatch(line);
    if (match == null) continue;
    final key = match.group(1)!;
    if (_keys.contains(key)) values[key] = match.group(2)!.trim();
  }
  final hasPlan = planName != null || hasOriginLine || waypoints.isNotEmpty;
  return SeacraftEncSettings(
    values: Map.unmodifiable(values),
    plan: hasPlan
        ? SeacraftEncPlan(
            name: planName,
            origin: origin,
            waypoints: List.unmodifiable(waypoints),
          )
        : null,
    planLoadedAt: loadedAt,
  );
}

GeoPoint? _originOf(String line) {
  final match = _planOrigin.firstMatch(line);
  if (match == null) return null;
  final lat = double.parse(match.group(1)!);
  final lon = double.parse(match.group(2)!);
  if (lat.abs() > 90 || lon.abs() > 180 || (lat == 0 && lon == 0)) {
    return null;
  }
  return GeoPoint(lat, lon);
}
