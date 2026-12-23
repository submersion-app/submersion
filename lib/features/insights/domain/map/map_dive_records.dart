import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// What the Insights map's dive record layers read (issue #6086): light
/// values, never dive entities.

const Distance _distance = Distance(roundResult: false);

/// One dive's GPS fixes: where it started, where it ended, or both.
@immutable
class MapDiveFix {
  const MapDiveFix({
    required this.diveId,
    this.diveNumber,
    required this.date,
    this.siteName,
    this.entry,
    this.exit,
  }) : assert(entry != null || exit != null, 'a fix needs an entry or exit');

  final String diveId;
  final int? diveNumber;

  /// The dive's date, wall clock as UTC.
  final DateTime date;
  final String? siteName;
  final LatLng? entry;
  final LatLng? exit;

  /// Where the dive is placed when only one mark can stand for it.
  LatLng get anchor => entry ?? exit!;

  /// How far the dive ended from where it started, in metres; null without
  /// both fixes.
  double? get driftMeters {
    final from = entry, to = exit;
    if (from == null || to == null) return null;
    return _distance.distance(from, to);
  }

  /// The compass bearing from entry to exit in whole degrees true, 0 to
  /// 359; null without both fixes.
  int? get driftBearing {
    final from = entry, to = exit;
    if (from == null || to == null) return null;
    return (_distance.bearing(from, to).round() % 360 + 360) % 360;
  }
}

/// The fixes of the dives in scope, newest first, and how many dives were
/// in scope in all, so the legend can say how many have a fix.
@immutable
class MapDiveFixes {
  const MapDiveFixes(this.fixes, this.divesInScope);

  static const empty = MapDiveFixes([], 0);

  final List<MapDiveFix> fixes;
  final int divesInScope;
}

/// The records the map flags, in the order a flag lists them: the seven
/// the Records page shows, then the three that only a map can.
enum MapRecordKind {
  deepest,
  longest,
  coldest,
  warmest,
  shallowest,
  first,
  last,
  northernmost,
  southernmost,
  highestAltitude,
}

/// One record: the dive that holds it, where that dive's site is (null when
/// the map cannot draw it) and the record's value.
class MapRecordEntry {
  const MapRecordEntry({
    required this.kind,
    required this.diveId,
    this.diveNumber,
    required this.date,
    this.siteName,
    this.position,
    this.value,
  });

  final MapRecordKind kind;
  final String diveId;
  final int? diveNumber;
  final DateTime date;
  final String? siteName;
  final LatLng? position;

  /// Metres for the two depths and the altitude, seconds for the longest
  /// dive, degrees Celsius for the two temperatures; null for the records
  /// that are a dive and not a number (first, last, north, south).
  final double? value;

  MapRecordEntry placedAt(String? siteName, LatLng? position) => MapRecordEntry(
    kind: kind,
    diveId: diveId,
    diveNumber: diveNumber,
    date: date,
    siteName: siteName ?? this.siteName,
    position: position,
    value: value,
  );
}

/// The records at one position, in [MapRecordKind] order.
class MapRecordFlag {
  const MapRecordFlag(this.position, this.entries);

  final LatLng position;
  final List<MapRecordEntry> entries;

  /// The flag's key on the map: its position, which is what makes it one
  /// flag, so it stays the same when a record joins or leaves it.
  String get key => '${position.latitude},${position.longitude}';
}

/// [entries] as flags, one per position in the order of each flag's first
/// record, and the records the map cannot place.
({List<MapRecordFlag> flags, List<MapRecordKind> offMap}) groupRecordFlags(
  List<MapRecordEntry> entries,
) {
  final sorted = [...entries]
    ..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  final byPosition = <LatLng, List<MapRecordEntry>>{};
  final offMap = <MapRecordKind>[];
  for (final entry in sorted) {
    final position = entry.position;
    if (position == null) {
      offMap.add(entry.kind);
    } else {
      (byPosition[position] ??= []).add(entry);
    }
  }
  return (
    flags: [
      for (final MapEntry(:key, :value) in byPosition.entries)
        MapRecordFlag(key, List.unmodifiable(value)),
    ],
    offMap: offMap,
  );
}

/// Where a dive's site is, for placing a record.
class MapDivePlace {
  const MapDivePlace(this.siteName, this.position);

  final String siteName;
  final LatLng position;
}

/// A site with dives planned and not yet dived.
class MapPlannedSite {
  const MapPlannedSite({
    required this.siteId,
    required this.name,
    required this.position,
    required this.count,
    this.next,
  });

  final String siteId;
  final String name;
  final LatLng position;

  /// How many dives are planned there.
  final int count;

  /// The earliest planned date among them from today on; null when every
  /// plan there is before today.
  final DateTime? next;
}

/// The sites with planned dives the map can draw, and how many planned
/// dives it cannot place (no site, or a site without usable coordinates).
class MapPlannedSites {
  const MapPlannedSites(this.sites, this.unplaced);

  static const empty = MapPlannedSites([], 0);

  final List<MapPlannedSite> sites;
  final int unplaced;
}
