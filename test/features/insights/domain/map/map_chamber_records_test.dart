import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';

const _distance = Distance(roundResult: false, calculator: Haversine());

EmergencyChamber chamber(
  String id, {
  double? lat,
  double? lon,
  ChamberCapability capability = ChamberCapability.divingEmergency,
  bool builtIn = true,
}) => EmergencyChamber(
  id: id,
  name: 'Chamber $id',
  country: 'XX',
  phone: '1',
  latitude: lat,
  longitude: lon,
  capability: capability,
  isBuiltIn: builtIn,
);

MapSitePoint site(String id, LatLng at) =>
    MapSitePoint(siteId: id, name: 'Site $id', position: at);

/// A point [km] due east of [from].
LatLng east(LatLng from, double km) => _distance.offset(from, km * 1000, 90);

void main() {
  const home = LatLng(12.0, -68.0);
  const outer = 250000.0;

  test('ring radii in both units', () {
    expect(chamberRingMeters(DistanceUnit.kilometers), [50000, 100000, 250000]);
    final miles = chamberRingMeters(DistanceUnit.miles);
    expect(miles[0], closeTo(48280.32, 0.01));
    expect(miles[1], closeTo(96560.64, 0.01));
    expect(miles[2], closeTo(241401.6, 0.01));
  });

  test('a chamber treats divers when it is the diver\'s own or says so', () {
    expect(chamberTreatsDivers(chamber('a')), isTrue);
    expect(
      chamberTreatsDivers(
        chamber('b', capability: ChamberCapability.hyperbaricUnit),
      ),
      isTrue,
    );
    expect(
      chamberTreatsDivers(chamber('c', capability: ChamberCapability.elective)),
      isFalse,
    );
    expect(
      chamberTreatsDivers(chamber('d', capability: ChamberCapability.unknown)),
      isFalse,
    );
    expect(
      chamberTreatsDivers(
        chamber('e', capability: ChamberCapability.unknown, builtIn: false),
      ),
      isTrue,
    );
  });

  group('selectMapChambers', () {
    test('a chamber inside the outer ring is drawn and one outside is '
        'not', () {
      final near = east(home, 249), far = east(home, 251);
      final nearest = east(home, 10);
      final result = selectMapChambers(
        chambers: [
          chamber('near', lat: near.latitude, lon: near.longitude),
          chamber('far', lat: far.latitude, lon: far.longitude),
          chamber('nearest', lat: nearest.latitude, lon: nearest.longitude),
        ],
        sites: [site('s', home)],
        outerMeters: outer,
      );
      expect(result.chambers.map((c) => c.key), ['near', 'nearest']);
      expect(result.sitesBeyond, 0);
      expect(result.siteCount, 1);
    });

    test('a remote site still gets its nearest chamber that treats '
        'divers', () {
      final elective = east(home, 600), treats = east(home, 900);
      final further = east(home, 1500);
      final result = selectMapChambers(
        chambers: [
          chamber(
            'elective',
            lat: elective.latitude,
            lon: elective.longitude,
            capability: ChamberCapability.elective,
          ),
          chamber('treats', lat: treats.latitude, lon: treats.longitude),
          chamber('further', lat: further.latitude, lon: further.longitude),
        ],
        sites: [site('remote', home)],
        outerMeters: outer,
      );
      final drawn = result.chambers.single;
      expect(drawn.key, 'treats');
      expect(drawn.nearestSite?.siteId, 'remote');
      expect(drawn.nearestSiteMeters, closeTo(900000, 2000));
      expect(result.sitesBeyond, 1);
    });

    test('a hidden chamber is not in the list, so the next nearest is '
        'chosen', () {
      final next = east(home, 1200);
      final result = selectMapChambers(
        chambers: [chamber('next', lat: next.latitude, lon: next.longitude)],
        sites: [site('remote', home)],
        outerMeters: outer,
      );
      expect(result.chambers.single.key, 'next');
    });

    test('a library-only site draws nothing: only the diver\'s own chamber '
        'shows with no sites', () {
      final result = selectMapChambers(
        chambers: [
          chamber('bundled', lat: 12.1, lon: -68.1),
          chamber('mine', lat: -30, lon: 150, builtIn: false),
        ],
        sites: const [],
        outerMeters: outer,
      );
      final drawn = result.chambers.single;
      expect(drawn.key, 'mine');
      expect(drawn.nearestSite, isNull);
      expect(drawn.nearestSiteMeters, isNull);
      expect(result.siteCount, 0);
      expect(result.sitesBeyond, 0);
    });

    test('nearness is measured across the date line', () {
      final result = selectMapChambers(
        chambers: [chamber('west', lat: -17.0, lon: -179.9)],
        sites: [site('east', const LatLng(-17.0, 179.9))],
        outerMeters: 50000,
      );
      final drawn = result.chambers.single;
      expect(drawn.nearestSiteMeters, lessThan(25000));
      expect(result.sitesBeyond, 0);
    });

    test('a chamber without a usable position is counted', () {
      final result = selectMapChambers(
        chambers: [
          chamber('none', builtIn: false),
          chamber('bad', lat: 95, lon: 10, builtIn: false),
          chamber('half', lat: 12, builtIn: false),
          chamber('nan', lat: double.nan, lon: 3, builtIn: false),
        ],
        sites: [site('s', home)],
        outerMeters: outer,
      );
      expect(result.chambers, isEmpty);
      expect(result.noPosition, 4);
      // With no chamber to measure to, the site is beyond every ring.
      expect(result.sitesBeyond, 1);
    });

    test('no sites and no usable chamber', () {
      final result = selectMapChambers(
        chambers: [chamber('mine', builtIn: false)],
        sites: const [],
        outerMeters: outer,
      );
      expect(result.chambers, isEmpty);
      expect(result.noPosition, 1);
      expect(result.sitesBeyond, 0);
      expect(result.siteCount, 0);
    });

    test('sitesBeyond counts sites past the outer ring of every chamber '
        'that treats divers', () {
      final c = east(home, 100);
      final result = selectMapChambers(
        chambers: [
          chamber('c', lat: c.latitude, lon: c.longitude),
          chamber(
            'clinic',
            lat: 40.0,
            lon: 20.0,
            capability: ChamberCapability.elective,
          ),
        ],
        sites: [
          site('near', home),
          site('far', const LatLng(40.0, 20.01)),
          site('far2', const LatLng(-40.0, 100.0)),
        ],
        outerMeters: outer,
      );
      expect(result.sitesBeyond, 2);
      // The clinic is within range of a site, so it is drawn, unconfirmed.
      final clinic = result.chambers.firstWhere((c) => c.key == 'clinic');
      expect(clinic.treatsDivers, isFalse);
    });

    test('drawn chambers come back in id order with their nearest site', () {
      final a = east(home, 20), b = east(home, 40);
      final result = selectMapChambers(
        chambers: [
          chamber('b', lat: b.latitude, lon: b.longitude),
          chamber('a', lat: a.latitude, lon: a.longitude),
        ],
        sites: [site('s1', home), site('s2', east(home, 39))],
        outerMeters: outer,
      );
      expect(result.chambers.map((c) => c.key), ['a', 'b']);
      expect(result.chambers.last.nearestSite?.siteId, 's2');
    });
  });

  group('chamberRingLines', () {
    test('every ring point is the radius away', () {
      const centre = LatLng(45.0, 10.0);
      final lines = chamberRingLines(centre, 250000);
      expect(lines, hasLength(1));
      for (final p in lines.single) {
        expect(_distance(centre, p), closeTo(250000, 1250));
      }
    });

    test('a ring away from the date line is one closed line', () {
      final line = chamberRingLines(const LatLng(12, -68), 50000).single;
      expect(line.first.latitude, closeTo(line.last.latitude, 1e-9));
      expect(line.first.longitude, closeTo(line.last.longitude, 1e-9));
      expect(line.length, 73);
    });

    test('a ring that encloses a pole is never joined across the map', () {
      final lines = chamberRingLines(const LatLng(88.5, 0), 250000);
      expect(lines, isNotEmpty);
      for (final line in lines) {
        for (var i = 1; i < line.length; i++) {
          expect(
            (line[i].longitude - line[i - 1].longitude).abs(),
            lessThan(180),
          );
        }
      }
    });

    test('a ring that crosses the date line is split there', () {
      final lines = chamberRingLines(const LatLng(0, 179.5), 250000);
      expect(lines.length, greaterThanOrEqualTo(2));
      for (final line in lines) {
        expect(line.length, greaterThanOrEqualTo(2));
        for (final p in line) {
          expect(p.longitude, inInclusiveRange(-180, 180));
        }
        // No piece jumps across the map.
        for (var i = 1; i < line.length; i++) {
          expect(
            (line[i].longitude - line[i - 1].longitude).abs(),
            lessThan(180),
          );
        }
      }
      // Each cut lands on the date line.
      final ends = [
        for (final line in lines) ...[line.first, line.last],
      ];
      expect(ends.where((p) => p.longitude.abs() == 180).length, 4);
    });
  });
}
