import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';

/// What the Insights map's Near-misses and Safety findings layers read
/// (issue #6306): light values, never the records themselves. A near-miss
/// report's narrative, factors and lessons are not here and are never read
/// for the map.

/// One near-miss report, placed at its dive's site when it has one the map
/// can draw.
@immutable
class MapIncident {
  const MapIncident({
    required this.id,
    required this.occurredAt,
    required this.category,
    required this.severity,
    this.diveId,
    this.siteId,
    this.siteName,
    this.position,
  });

  final String id;

  /// When it happened, wall clock as UTC.
  final DateTime occurredAt;
  final IncidentCategory category;
  final IncidentSeverity severity;
  final String? diveId;
  final String? siteId;
  final String? siteName;

  /// Null when the report has no dive, its dive has no site, or the site
  /// has no usable coordinates.
  final LatLng? position;
}

/// The near-misses at one site.
@immutable
class MapIncidentSite {
  const MapIncidentSite({
    required this.siteId,
    required this.name,
    required this.position,
    required this.incidents,
  });

  final String siteId;
  final String name;
  final LatLng position;

  /// Newest first.
  final List<MapIncident> incidents;

  int get count => incidents.length;

  IncidentSeverity get worst =>
      worstIncidentSeverity(incidents.map((i) => i.severity));
}

/// The near-misses the map can place, by site, and how many it cannot.
@immutable
class MapIncidents {
  const MapIncidents(this.sites, this.unplaced, {this.diverId});

  static const empty = MapIncidents([], 0);

  final List<MapIncidentSite> sites;
  final int unplaced;

  /// The diver these were read for (null: no active diver). A report is
  /// private to its diver, and a provider keeps its last result while it
  /// re-reads and after a failed read, so whoever shows these checks this
  /// against the diver now active and shows nothing on a mismatch.
  final String? diverId;
}

/// The most serious of [all]; minor when there is none.
IncidentSeverity worstIncidentSeverity(Iterable<IncidentSeverity> all) =>
    all.fold(
      IncidentSeverity.minor,
      (worst, s) => s.index > worst.index ? s : worst,
    );

/// [incidents] by site, each site's newest first, in the order of each
/// site's newest report; a report with no position is counted as unplaced.
MapIncidents groupIncidentSites(
  List<MapIncident> incidents, {
  String? diverId,
}) {
  final sorted = [...incidents]
    ..sort((a, b) {
      final byTime = b.occurredAt.compareTo(a.occurredAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  final bySite = <String, List<MapIncident>>{};
  var unplaced = 0;
  for (final incident in sorted) {
    final siteId = incident.siteId;
    if (siteId == null || incident.position == null) {
      unplaced++;
    } else {
      (bySite[siteId] ??= []).add(incident);
    }
  }
  return MapIncidents(
    [
      for (final MapEntry(:key, :value) in bySite.entries)
        MapIncidentSite(
          siteId: key,
          name: value.first.siteName ?? '',
          position: value.first.position!,
          incidents: List.unmodifiable(value),
        ),
    ],
    unplaced,
    diverId: diverId,
  );
}

/// How many open findings of one rule and severity a site's dives carry.
@immutable
class MapFindingCount {
  const MapFindingCount(this.ruleId, this.severity, this.count);

  /// The stored rule id, which may be one this build does not know.
  final String ruleId;
  final SafetySeverity severity;
  final int count;
}

/// The open safety findings on the dives at one site. Read once with every
/// severity, so the "Include info-level" switch never re-reads.
@immutable
class MapFindingSite {
  const MapFindingSite({
    required this.siteId,
    required this.name,
    required this.position,
    required this.counts,
    required this.dives,
    required this.divesAboveInfo,
  });

  final String siteId;
  final String name;
  final LatLng position;
  final List<MapFindingCount> counts;

  /// The dives with any counted finding, and those with one above info.
  final int dives;
  final int divesAboveInfo;

  Iterable<MapFindingCount> _counted(bool includeInfo) => includeInfo
      ? counts
      : counts.where((c) => c.severity != SafetySeverity.info);

  int total({required bool includeInfo}) =>
      _counted(includeInfo).fold(0, (n, c) => n + c.count);

  int diveCount({required bool includeInfo}) =>
      includeInfo ? dives : divesAboveInfo;

  /// The most severe counted finding; null when the floor leaves none.
  SafetySeverity? worst({required bool includeInfo}) => worstFindingSeverity(
    _counted(includeInfo).where((c) => c.count > 0).map((c) => c.severity),
  );

  /// The counted findings by rule, most first and then by rule id. Rules
  /// not in [knownRuleIds] (from a newer build on another device) are
  /// summed into one last entry with a null id.
  List<(String? ruleId, int count)> byRule(
    Set<String> knownRuleIds, {
    required bool includeInfo,
  }) {
    final known = <String, int>{};
    var other = 0;
    for (final c in _counted(includeInfo)) {
      if (knownRuleIds.contains(c.ruleId)) {
        known[c.ruleId] = (known[c.ruleId] ?? 0) + c.count;
      } else {
        other += c.count;
      }
    }
    final rules = known.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return [
      for (final e in rules) (e.key, e.value),
      if (other > 0) (null, other),
    ];
  }
}

/// The sites with open safety findings, and what the map cannot show: the
/// dives with findings and no site on the map, and the dives in scope that
/// have a profile and were never reviewed.
@immutable
class MapSafetyFindings {
  const MapSafetyFindings({
    required this.sites,
    required this.unplacedDives,
    required this.unplacedDivesAboveInfo,
    required this.unreviewedDives,
  });

  static const empty = MapSafetyFindings(
    sites: [],
    unplacedDives: 0,
    unplacedDivesAboveInfo: 0,
    unreviewedDives: 0,
  );

  final List<MapFindingSite> sites;
  final int unplacedDives;
  final int unplacedDivesAboveInfo;
  final int unreviewedDives;

  /// The sites that have something to draw under the severity floor.
  List<MapFindingSite> drawn({required bool includeInfo}) => [
    for (final s in sites)
      if (s.total(includeInfo: includeInfo) > 0) s,
  ];

  int unplaced({required bool includeInfo}) =>
      includeInfo ? unplacedDives : unplacedDivesAboveInfo;
}

/// The most severe of [all]; null when there is none.
SafetySeverity? worstFindingSeverity(Iterable<SafetySeverity> all) {
  SafetySeverity? worst;
  for (final s in all) {
    if (worst == null || s.index > worst.index) worst = s;
  }
  return worst;
}
