import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';

void main() {
  const home = LatLng(12.1, -68.3);
  const away = LatLng(25.3, 34.9);

  MapIncident incident(
    String id,
    DateTime at, {
    IncidentSeverity severity = IncidentSeverity.minor,
    String? siteId,
    LatLng? position,
  }) => MapIncident(
    id: id,
    occurredAt: at,
    category: IncidentCategory.buoyancy,
    severity: severity,
    diveId: siteId == null ? null : 'dive-$id',
    siteId: siteId,
    siteName: siteId == null ? null : 'Site $siteId',
    position: position,
  );

  group('groupIncidentSites', () {
    test('reports group by site, newest first, with the worst severity', () {
      final grouped = groupIncidentSites([
        incident('a', DateTime.utc(2024, 1, 1), siteId: 's1', position: home),
        incident(
          'b',
          DateTime.utc(2025, 6, 1),
          severity: IncidentSeverity.serious,
          siteId: 's1',
          position: home,
        ),
        incident(
          'c',
          DateTime.utc(2025, 1, 1),
          severity: IncidentSeverity.moderate,
          siteId: 's2',
          position: away,
        ),
      ]);
      expect(grouped.unplaced, 0);
      expect(grouped.sites.map((s) => s.siteId), ['s1', 's2']);
      final first = grouped.sites.first;
      expect(first.count, 2);
      expect(first.incidents.map((i) => i.id), ['b', 'a']);
      expect(first.worst, IncidentSeverity.serious);
      expect(grouped.sites.last.worst, IncidentSeverity.moderate);
    });

    test('a report with no position is unplaced', () {
      final grouped = groupIncidentSites([
        incident('a', DateTime.utc(2024)),
        incident('b', DateTime.utc(2024), siteId: 's1'),
        incident('c', DateTime.utc(2024), siteId: 's2', position: home),
      ]);
      expect(grouped.unplaced, 2);
      expect(grouped.sites.single.siteId, 's2');
    });

    test('the worst of nothing is minor', () {
      expect(worstIncidentSeverity(const []), IncidentSeverity.minor);
    });
  });

  group('MapFindingSite', () {
    MapFindingSite site(List<MapFindingCount> counts, int dives, int above) =>
        MapFindingSite(
          siteId: 's1',
          name: 'Site',
          position: home,
          counts: counts,
          dives: dives,
          divesAboveInfo: above,
        );

    const mixed = [
      MapFindingCount('sawtoothProfile', SafetySeverity.info, 2),
      MapFindingCount('rapidAscent', SafetySeverity.caution, 1),
    ];

    test('totals and dive counts follow the info switch', () {
      final s = site(mixed, 2, 1);
      expect(s.total(includeInfo: false), 1);
      expect(s.total(includeInfo: true), 3);
      expect(s.diveCount(includeInfo: false), 1);
      expect(s.diveCount(includeInfo: true), 2);
      expect(s.worst(includeInfo: true), SafetySeverity.caution);
    });

    test('worst is null when the floor leaves nothing', () {
      final s = site(
        const [MapFindingCount('sawtoothProfile', SafetySeverity.info, 4)],
        3,
        0,
      );
      expect(s.total(includeInfo: false), 0);
      expect(s.worst(includeInfo: false), isNull);
      expect(s.worst(includeInfo: true), SafetySeverity.info);
    });

    test('unknown rules merge into Other', () {
      final s = site(
        const [
          MapFindingCount('rapidAscent', SafetySeverity.caution, 2),
          MapFindingCount('rapidAscent', SafetySeverity.significant, 1),
          MapFindingCount('futureRule', SafetySeverity.caution, 2),
          MapFindingCount('otherFuture', SafetySeverity.caution, 1),
        ],
        4,
        4,
      );
      expect(s.byRule({'rapidAscent'}, includeInfo: true), [
        ('rapidAscent', 3),
        (null, 3),
      ]);
    });

    test('rules are listed most first, then by id', () {
      final s = site(
        const [
          MapFindingCount('b', SafetySeverity.caution, 2),
          MapFindingCount('a', SafetySeverity.caution, 2),
          MapFindingCount('c', SafetySeverity.caution, 5),
        ],
        4,
        4,
      );
      expect(s.byRule({'a', 'b', 'c'}, includeInfo: false), [
        ('c', 5),
        ('a', 2),
        ('b', 2),
      ]);
    });
  });

  group('MapSafetyFindings', () {
    test('drawn drops a site the floor empties', () {
      final findings = MapSafetyFindings(
        sites: [
          const MapFindingSite(
            siteId: 'info-only',
            name: 'A',
            position: home,
            counts: [MapFindingCount('x', SafetySeverity.info, 1)],
            dives: 1,
            divesAboveInfo: 0,
          ),
          const MapFindingSite(
            siteId: 'caution',
            name: 'B',
            position: away,
            counts: [MapFindingCount('x', SafetySeverity.caution, 1)],
            dives: 1,
            divesAboveInfo: 1,
          ),
        ],
        unplacedDives: 3,
        unplacedDivesAboveInfo: 1,
        unreviewedDives: 7,
      );
      expect(findings.drawn(includeInfo: false).map((s) => s.siteId), [
        'caution',
      ]);
      expect(findings.drawn(includeInfo: true), hasLength(2));
      expect(findings.unplaced(includeInfo: false), 1);
      expect(findings.unplaced(includeInfo: true), 3);
    });
  });
}
