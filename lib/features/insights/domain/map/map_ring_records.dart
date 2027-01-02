import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';

import 'package:submersion/core/text/text_sort.dart';

/// What the Insights map's Seasons and Buddies layers read (issue #6412),
/// and the rules that turn it into rings. Everything here is counts, so a
/// merged mark is its sites' counts added together and nothing else.

/// Each site's dives by month, January first (12 counts).
@immutable
class MapSeasons {
  const MapSeasons({required this.diverId, required this.bySite});

  /// The diver these were read for (null: no active diver). A provider
  /// keeps its last result while it re-reads and after a failed read, so
  /// whoever shows this checks it against the diver now active.
  final String? diverId;
  final Map<String, List<int>> bySite;
}

/// The twelve sums of [months]; twelve zeros for none.
List<int> addMonths(Iterable<List<int>> months) {
  final sums = List<int>.filled(12, 0);
  for (final site in months) {
    for (var m = 0; m < 12; m++) {
      sums[m] += site[m];
    }
  }
  return sums;
}

/// The index of the month with the most dives, the first of several; -1
/// when no month has any.
int busiestMonthIndex(List<int> months) {
  var best = -1;
  for (var m = 0; m < months.length; m++) {
    if (months[m] > (best < 0 ? 0 : months[best])) best = m;
  }
  return best;
}

int monthsWithDives(List<int> months) => months.where((n) => n > 0).length;

/// How many tones a month with dives can take.
const int kMonthSteps = 4;

/// A month's tone against its site's [busiest] month: 0 for a month with no
/// dives, else 1 to [kMonthSteps]. Relative to the site, not to the map, so
/// a site with four dives shows its season as clearly as one with 400.
int monthStep(int dives, int busiest) =>
    dives <= 0 || busiest <= 0 ? 0 : (kMonthSteps * dives / busiest).ceil();

/// A buddy the map may name, with their dives at the sites on it.
class MapBuddy extends Equatable {
  const MapBuddy({required this.id, required this.label, required this.dives});

  final String id;

  /// The name as the rankings show it, suffix included.
  final String label;
  final int dives;

  @override
  List<Object?> get props => [id, label, dives];
}

/// Who one site's dives were with.
class MapBuddySite extends Equatable {
  const MapBuddySite({
    this.byBuddy = const {},
    this.unnamed = 0,
    this.noBuddy = 0,
    required this.dives,
  });

  /// Dives by buddy id, for the buddies the map may name. A dive with two
  /// of them counts under each.
  final Map<String, int> byBuddy;

  /// Dives whose only counted buddies are excluded from rankings: buddy
  /// dives, but with nobody to name.
  final int unnamed;

  /// Dives with no counted buddy.
  final int noBuddy;

  /// All of the site's dives.
  final int dives;

  /// Whether the Buddies layer draws a ring here: with a buddy [picked],
  /// only where they dived.
  bool drawsFor(String? picked) =>
      picked == null ? dives > 0 : byBuddy.containsKey(picked);

  static MapBuddySite combine(Iterable<MapBuddySite> sites) {
    final byBuddy = <String, int>{};
    var unnamed = 0;
    var noBuddy = 0;
    var dives = 0;
    for (final site in sites) {
      for (final MapEntry(:key, :value) in site.byBuddy.entries) {
        byBuddy[key] = (byBuddy[key] ?? 0) + value;
      }
      unnamed += site.unnamed;
      noBuddy += site.noBuddy;
      dives += site.dives;
    }
    return MapBuddySite(
      byBuddy: byBuddy,
      unnamed: unnamed,
      noBuddy: noBuddy,
      dives: dives,
    );
  }

  @override
  List<Object?> get props => [byBuddy, unnamed, noBuddy, dives];
}

/// How many buddies get a color of their own.
const int kColouredBuddies = 7;

/// Who the dives on the map were with, by site.
@immutable
class MapBuddies {
  const MapBuddies({
    required this.diverId,
    required this.buddies,
    required this.bySite,
    this.textOnlyDives = 0,
    this.offMapDives = 0,
  });

  /// As [MapSeasons.diverId].
  final String? diverId;

  /// Everyone the map may name, as [rankBuddies] orders them.
  final List<MapBuddy> buddies;
  final Map<String, MapBuddySite> bySite;

  /// Dives on the map with no linked buddy whose free text names one.
  final int textOnlyDives;

  /// Dives with a counted buddy that have no site on the map.
  final int offMapDives;

  /// This data with [buddies] as its list of buddies.
  MapBuddies withBuddies(List<MapBuddy> buddies) => MapBuddies(
    diverId: diverId,
    buddies: buddies,
    bySite: bySite,
    textOnlyDives: textOnlyDives,
    offMapDives: offMapDives,
  );

  /// The buddies with a color, in palette order.
  List<String> get colouredIds => [
    for (final b in buddies.take(kColouredBuddies)) b.id,
  ];
}

/// The buddies of [sites] named by [labels], most dives first, ties by
/// label and then by id, so two namesakes never swap colors.
List<MapBuddy> rankBuddies(
  Map<String, String> labels,
  Iterable<MapBuddySite> sites,
) {
  final totals = MapBuddySite.combine(sites).byBuddy;
  final collator = TextCollator();
  return [
    for (final MapEntry(:key, :value) in totals.entries)
      MapBuddy(id: key, label: labels[key] ?? key, dives: value),
  ]..sort((a, b) {
    final byDives = b.dives.compareTo(a.dives);
    if (byDives != 0) return byDives;
    final byLabel = collator.compare(a.label, b.label);
    return byLabel != 0 ? byLabel : a.id.compareTo(b.id);
  });
}

enum MapBuddyArcKind { buddy, others, noBuddy }

/// One arc of a site's split ring. [start] and [sweep] are fractions of a
/// turn, clockwise from the top.
class MapBuddyArc extends Equatable {
  const MapBuddyArc({
    required this.kind,
    required this.count,
    required this.start,
    required this.sweep,
    this.buddyId,
    this.colourIndex,
  });

  final MapBuddyArcKind kind;
  final int count;
  final double start;
  final double sweep;

  /// Set for [MapBuddyArcKind.buddy] only.
  final String? buddyId;
  final int? colourIndex;

  @override
  List<Object?> get props => [kind, count, start, sweep, buddyId, colourIndex];
}

/// [site]'s ring: the [colouredIds] present, in palette order, then
/// everyone else with a buddy, then the dives with none. A dive with two
/// buddies counts under each, so the arcs are shares of the ring and not
/// percentages of the dives.
List<MapBuddyArc> buddyArcs(MapBuddySite site, List<String> colouredIds) {
  final coloured = colouredIds.toSet();
  var others = site.unnamed;
  for (final MapEntry(:key, :value) in site.byBuddy.entries) {
    if (!coloured.contains(key)) others += value;
  }
  final counts = [
    for (final (i, id) in colouredIds.indexed)
      (MapBuddyArcKind.buddy, site.byBuddy[id] ?? 0, id, i),
    (MapBuddyArcKind.others, others, null, null),
    (MapBuddyArcKind.noBuddy, site.noBuddy, null, null),
  ];
  final total = counts.fold<int>(0, (n, c) => n + c.$2);
  final arcs = <MapBuddyArc>[];
  var before = 0;
  for (final (kind, count, id, index) in counts) {
    if (count == 0) continue;
    arcs.add(
      MapBuddyArc(
        kind: kind,
        count: count,
        start: before / total,
        sweep: count / total,
        buddyId: id,
        colourIndex: index,
      ),
    );
    before += count;
  }
  return arcs;
}

/// Where each of [shares] (parts of a ring, adding up to 1) is drawn so that
/// none is thinner than [least]: one that would be is widened to it, and the
/// others give up the room in proportion to their size. With too many to
/// give each [least], they are drawn as they are.
List<({double start, double sweep})> ringSlices(
  List<double> shares,
  double least,
) {
  final widened = <int>{};
  var scale = 1.0;
  if (shares.length * least < 1) {
    // Widening one narrows the rest, which can bring another under.
    for (var settled = false; !settled;) {
      var kept = 0.0;
      for (final (i, share) in shares.indexed) {
        if (!widened.contains(i)) kept += share;
      }
      scale = kept == 0 ? 1 : (1 - widened.length * least) / kept;
      settled = true;
      for (final (i, share) in shares.indexed) {
        if (share * scale < least && widened.add(i)) settled = false;
      }
    }
  }
  final slices = <({double start, double sweep})>[];
  var start = 0.0;
  for (final (i, share) in shares.indexed) {
    final sweep = widened.contains(i) ? least : share * scale;
    slices.add((start: start, sweep: sweep));
    start += sweep;
  }
  return slices;
}

/// The share of [site]'s dives done with [buddyId]; null when there are
/// none.
double? buddyShare(MapBuddySite site, String buddyId) {
  final dives = site.byBuddy[buddyId] ?? 0;
  return dives == 0 || site.dives == 0 ? null : dives / site.dives;
}
