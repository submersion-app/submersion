import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'package:submersion/features/media/domain/entities/media_map_placement.dart';

/// What the Insights map's sightings and photo layers read (issue #6086):
/// light values, never sighting or media entities.

/// How many species a sightings card lists before "and N more".
const int kMapTopSpecies = 5;

/// The smallest and largest a sightings diamond is drawn.
const double kSightingMinSize = 18;
const double kSightingMaxSize = 40;

/// A species and how many sightings of it were counted. One sighting is
/// one species on one dive.
class MapSpeciesCount {
  const MapSpeciesCount({
    required this.speciesId,
    required this.name,
    required this.sightings,
  });

  final String speciesId;

  /// The species' stored common name; display localizes it by id.
  final String name;
  final int sightings;
}

/// The sightings logged on the dives at one site.
class MapSightingSite {
  const MapSightingSite({
    required this.siteId,
    required this.name,
    required this.position,
    required this.sightings,
    required this.dives,
    required this.top,
    required this.speciesCount,
    this.groupCount = 0,
  });

  final String siteId;
  final String name;
  final LatLng position;

  /// Distinct (dive, species) pairs, those of a group of animals included.
  final int sightings;

  /// Dives that had at least one.
  final int dives;

  /// The most sighted species, then the most sighted groups (issue #5692):
  /// at most [kMapTopSpecies] together.
  final List<MapSpeciesCount> top;

  /// How many different species were sighted there, groups left out.
  final int speciesCount;

  /// How many different groups of animals were sighted there.
  final int groupCount;
}

/// The sites with sightings the map can draw, and how many sightings it
/// cannot place (their dive has no site, or one without coordinates).
class MapSightings {
  const MapSightings(this.sites, this.unplaced);

  static const empty = MapSightings([], 0);

  final List<MapSightingSite> sites;
  final int unplaced;
}

/// The side of a sightings diamond for [sightings], when the sites in the
/// data run from [least] to [most]. Its area follows the count (the side
/// follows the square root), between [kSightingMinSize] and
/// [kSightingMaxSize]. One site, or every site equal, takes the middle; a
/// merged mark above [most] takes the largest.
double sightingMarkSize(int sightings, int least, int most) {
  if (most <= least) return (kSightingMinSize + kSightingMaxSize) / 2;
  final t = ((sightings - least) / (most - least)).clamp(0.0, 1.0);
  return kSightingMinSize +
      (kSightingMaxSize - kSightingMinSize) * math.sqrt(t);
}

/// How many of a photo spot's items its card shows as thumbnails.
const int kMapPhotoSamples = 12;

/// The photos and videos at one position.
class MapPhotoSpot {
  const MapPhotoSpot({
    required this.position,
    required this.count,
    this.first,
    this.last,
    required this.diveIds,
    required this.sampleIds,
  });

  final LatLng position;
  final int count;

  /// When the earliest and the latest of them were taken, where known.
  final DateTime? first;
  final DateTime? last;

  /// The dives in scope they belong to.
  final Set<String> diveIds;

  /// The newest of them, at most [kMapPhotoSamples], newest first.
  final List<String> sampleIds;

  /// The spot's key on the map: its position, rounded as spots are formed.
  String get key =>
      '${position.latitude.toStringAsFixed(5)},'
      '${position.longitude.toStringAsFixed(5)}';
}

/// What joins the keys of several spots into the key of them all. A spot's
/// key holds digits, a comma, a point and a minus sign, never this.
const String _spotKeySeparator = '|';

/// One key for the spots with these keys: what a merged mark's card and its
/// thumbnails are read by. The key of one spot is that spot's own.
String mapPhotoSpotsKey(Iterable<String> keys) => keys.join(_spotKeySeparator);

/// The spots of [spots] that [key] names, in their own order: one for a
/// spot's key, several for a key from [mapPhotoSpotsKey].
List<MapPhotoSpot> spotsForKey(Iterable<MapPhotoSpot> spots, String key) {
  final wanted = key.split(_spotKeySeparator).toSet();
  return [
    for (final spot in spots)
      if (wanted.contains(spot.key)) spot,
  ];
}

/// [spots] as one spot, for the card of a merged mark: their photos and
/// dives added up, the dates they span, and the newest of their samples.
/// Null for no spots; one spot is returned as it is.
///
/// A spot knows the date of its newest photo and not of each sample, so
/// the samples are taken spot by spot, the spot with the newest photo
/// first, until there are [samples]. Spots with no date come last, and
/// equal dates fall back to the key, so the same spots always show the
/// same thumbnails.
MapPhotoSpot? mergedMapPhotoSpot(
  Iterable<MapPhotoSpot> spots, {
  int samples = kMapPhotoSamples,
}) {
  final newestFirst = [...spots]
    ..sort((a, b) {
      final at = a.last, bt = b.last;
      if (at != null && bt != null && at != bt) return bt.compareTo(at);
      if ((at == null) != (bt == null)) return at == null ? 1 : -1;
      return a.key.compareTo(b.key);
    });
  if (newestFirst.isEmpty) return null;
  if (newestFirst.length == 1) return newestFirst.single;

  DateTime? first, last;
  var count = 0;
  for (final spot in newestFirst) {
    count += spot.count;
    final from = spot.first, to = spot.last;
    if (from != null && (first == null || from.isBefore(first))) first = from;
    if (to != null && (last == null || to.isAfter(last))) last = to;
  }
  return MapPhotoSpot(
    position: newestFirst.first.position,
    count: count,
    first: first,
    last: last,
    diveIds: {for (final spot in newestFirst) ...spot.diveIds},
    sampleIds: [
      for (final spot in newestFirst) ...spot.sampleIds,
    ].take(samples).toList(),
  );
}

/// The photo spots the map draws, and how many items the filter keeps that
/// have no position.
class MapPhotos {
  const MapPhotos(this.spots, this.unplaced);

  static const empty = MapPhotos([], 0);

  final List<MapPhotoSpot> spots;
  final int unplaced;
}

/// The dives that count on the map now: those under the statistics scope
/// and the Insights filter, and whether the filter narrowed them. For the
/// layers whose records another feature's repository reads (photos) and
/// that are matched to the Insights scope afterwards.
class MapDiveScope {
  const MapDiveScope(this.diveIds, {required this.filtered});

  final Set<String> diveIds;

  /// False when the filter keeps every dive: then a record is drawn whether
  /// or not it has a dive in [diveIds].
  final bool filtered;
}

/// [placements] as spots under the filter rule.
///
/// With no filter every item is kept, on a dive or not. With one, an item
/// is kept when any of its dives is in scope, so one on no dive (a photo
/// attached only to a site or a trip) is dropped. Kept items at one
/// position, to five decimals (about a metre), form one spot.
///
/// A spot's dives are always narrowed to the dives in scope, filter or
/// not: a photo on a planned dive, or on one excluded from statistics, is
/// the diver's record and is drawn, but that dive is not one the map can
/// open, so it is not behind the spot.
MapPhotos buildMapPhotos(
  MediaMapPlacements placements,
  MapDiveScope scope, {
  int samples = kMapPhotoSamples,
}) {
  bool kept(Set<String> diveIds) =>
      !scope.filtered || diveIds.any(scope.diveIds.contains);

  final groups = <String, List<MediaMapPlacement>>{};
  for (final p in placements.placed) {
    if (!kept(p.diveIds)) continue;
    final key =
        '${p.point.latitude.toStringAsFixed(5)},'
        '${p.point.longitude.toStringAsFixed(5)}';
    (groups[key] ??= []).add(p);
  }

  final spots = <MapPhotoSpot>[];
  for (final items in groups.values) {
    // Newest first; an item with no date sorts last, then by id so the
    // samples are the same on every read.
    final sorted = [...items]
      ..sort((a, b) {
        final at = a.takenAt, bt = b.takenAt;
        if (at != null && bt != null && at != bt) return bt.compareTo(at);
        if ((at == null) != (bt == null)) return at == null ? 1 : -1;
        return a.id.compareTo(b.id);
      });
    final dated = [
      for (final p in sorted)
        if (p.takenAt != null) p.takenAt!,
    ];
    spots.add(
      MapPhotoSpot(
        position: sorted.first.point,
        count: sorted.length,
        first: dated.isEmpty ? null : dated.last,
        last: dated.isEmpty ? null : dated.first,
        diveIds: {
          for (final p in sorted)
            for (final id in p.diveIds)
              if (scope.diveIds.contains(id)) id,
        },
        sampleIds: [for (final p in sorted.take(samples)) p.id],
      ),
    );
  }
  // Largest first, so the marker list has a stable order.
  spots.sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    return byCount != 0 ? byCount : a.key.compareTo(b.key);
  });
  return MapPhotos(spots, placements.unplaced.where(kept).length);
}
