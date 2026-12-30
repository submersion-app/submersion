import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_mark.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_phone_state.dart';
import 'package:submersion/features/watch_companion/domain/entities/watch_site_catalog.dart';

void main() {
  group('a mark from the watch', () {
    // As the watch's `Mark.wireJSON` writes it.
    const full =
        '{"accuracyM":8,"action":"surfaced","at":1798000000250,'
        '"enteredId":"e1","fixAt":1797999990000,"id":"m1","lat":47.6,'
        '"lon":-122.3,"v":1}';

    test('reads every field', () {
      final mark = WatchMark.fromJsonString(full)!;
      expect(mark.id, 'm1');
      expect(mark.action, WatchMarkAction.surfaced);
      expect(
        mark.at,
        DateTime.fromMillisecondsSinceEpoch(1798000000250, isUtc: true),
      );
      expect(mark.at.isUtc, isTrue);
      expect(mark.enteredId, 'e1');
      expect(mark.position, const GeoPoint(47.6, -122.3));
      expect(mark.accuracyMeters, 8);
      expect(
        mark.fixAt,
        DateTime.fromMillisecondsSinceEpoch(1797999990000, isUtc: true),
      );
    });

    test('reads the diver the watch belonged to', () {
      final named = WatchMark.fromJsonString(
        '{"action":"entered","at":1798000000250,"diverId":"a1","id":"m1","v":1}',
      )!;
      expect(named.diverId, 'a1');
      // None named, or an empty one, is no diver.
      expect(WatchMark.fromJsonString(full)!.diverId, isNull);
      expect(
        WatchMark.fromJsonString(
          '{"action":"entered","at":1798000000250,"diverId":"","id":"m1","v":1}',
        )!.diverId,
        isNull,
      );
    });

    test('reads a mark with no fix', () {
      final mark = WatchMark.fromJsonString(
        '{"action":"entered","at":1798000000000,"id":"e1","v":1}',
      )!;
      expect(mark.action, WatchMarkAction.entered);
      expect(mark.position, isNull);
      expect(mark.enteredId, isNull);
      expect(mark.fixAt, isNull);
    });

    Map<String, Object?> base() => {
      'v': 1,
      'id': 'm1',
      'action': 'entered',
      'at': 1798000000000,
    };

    test('reads the zone the tap was made in', () {
      final mark = WatchMark.fromJson({...base(), 'utcOffsetS': 28800})!;
      expect(mark.utcOffset, const Duration(hours: 8));
      expect(WatchMark.fromJson(base())!.utcOffset, isNull);
    });

    test('a zone no clock keeps is left out, and the mark still read', () {
      for (final bad in [86400, -86400, 'eight', 1e12]) {
        final mark = WatchMark.fromJson({...base(), 'utcOffsetS': bad});
        expect(mark, isNotNull, reason: '$bad');
        expect(mark!.utcOffset, isNull, reason: '$bad');
      }
    });

    test('is refused when it lacks what every mark has', () {
      expect(WatchMark.fromJson({...base()}..remove('id')), isNull);
      expect(WatchMark.fromJson({...base(), 'id': ''}), isNull);
      expect(WatchMark.fromJson({...base()}..remove('at')), isNull);
      expect(WatchMark.fromJson({...base(), 'at': 'noon'}), isNull);
      expect(WatchMark.fromJson({...base(), 'action': 'floated'}), isNull);
    });

    test('is refused in a format this build does not read', () {
      expect(WatchMark.fromJson({...base(), 'v': 2}), isNull);
      expect(WatchMark.fromJson({...base()}..remove('v')), isNull);
    });

    test('is refused with half a position, or one off the Earth', () {
      expect(WatchMark.fromJson({...base(), 'lat': 47.6}), isNull);
      expect(WatchMark.fromJson({...base(), 'lon': -122.3}), isNull);
      expect(WatchMark.fromJson({...base(), 'lat': 91, 'lon': 0}), isNull);
      expect(WatchMark.fromJson({...base(), 'lat': 0, 'lon': 181}), isNull);
      expect(
        WatchMark.fromJson({...base(), 'lat': double.nan, 'lon': 0}),
        isNull,
      );
    });

    test('takes a whole-number position', () {
      final mark = WatchMark.fromJson({...base(), 'lat': 0, 'lon': 1})!;
      expect(mark.position, const GeoPoint(0, 1));
    });

    test('is refused when it is not JSON, or not an object', () {
      expect(WatchMark.fromJsonString(''), isNull);
      expect(WatchMark.fromJsonString('not json'), isNull);
      expect(WatchMark.fromJsonString('[1]'), isNull);
    });
  });

  group('the state the phone sends', () {
    final computed = DateTime.utc(2026, 12, 23, 20, 0, 0, 750);

    WatchPhoneState state({
      DateTime? inWaterSince,
      DateTime? lastSurfacedAt,
      DateTime? noFlyUntil,
      NoFlyCategory? category,
    }) => WatchPhoneState(
      enabled: true,
      diverName: 'Alex',
      computedAt: computed,
      inWaterSince: inWaterSince,
      lastSurfacedAt: lastSurfacedAt,
      noFlyUntil: noFlyUntil,
      noFlyCategory: category,
      noFlyPreset: NoFlyPreset.strict,
      distanceUnit: DistanceUnit.miles,
      timeFormat: TimeFormat.twelveHour,
      sitesHash: 'abc',
    );

    test('writes instants as whole seconds and choices by name', () {
      final json = state(
        lastSurfacedAt: DateTime.utc(2026, 12, 23, 19),
        noFlyUntil: DateTime.utc(2026, 12, 25, 19),
        category: NoFlyCategory.deco,
      ).toJson();

      expect(json, {
        'v': 1,
        'enabled': true,
        'diverName': 'Alex',
        'computedAt': computed.millisecondsSinceEpoch ~/ 1000,
        'lastSurfacedAt':
            DateTime.utc(2026, 12, 23, 19).millisecondsSinceEpoch ~/ 1000,
        'noFlyUntil':
            DateTime.utc(2026, 12, 25, 19).millisecondsSinceEpoch ~/ 1000,
        'noFlyCategory': 'deco',
        'noFlyPreset': 'strict',
        'distanceUnit': 'miles',
        'timeFormat': 'h12',
        'sitesHash': 'abc',
      });
    });

    test('names its diver, so the watch can tell a hand-over', () {
      final named = WatchPhoneState(
        enabled: true,
        diverName: 'Alex',
        diverId: 'a1',
        computedAt: computed,
        noFlyPreset: NoFlyPreset.standard,
        distanceUnit: DistanceUnit.kilometers,
        timeFormat: TimeFormat.twentyFourHour,
        sitesHash: '',
      );
      expect(named.toJson()['diverId'], 'a1');
      expect(named, isNot(state()));
      // The link switched off is nobody's.
      final off = WatchPhoneState.disabled(now: computed);
      expect(off.toJson().containsKey('diverId'), isFalse);
    });

    test('leaves out what it does not have', () {
      final json = state().toJson();
      expect(json.containsKey('diverId'), isFalse);
      expect(json.containsKey('inWaterSince'), isFalse);
      expect(json.containsKey('lastSurfacedAt'), isFalse);
      expect(json.containsKey('noFlyUntil'), isFalse);
      expect(json.containsKey('noFlyCategory'), isFalse);
    });

    test('a local instant is sent as the same moment', () {
      final local = DateTime(2026, 12, 23, 12);
      expect(
        state(inWaterSince: local).toJson()['inWaterSince'],
        local.toUtc().millisecondsSinceEpoch ~/ 1000,
      );
    });

    test('the 24 hour clock is h24, and the string is JSON', () {
      final other = WatchPhoneState(
        enabled: false,
        diverName: '',
        computedAt: computed,
        noFlyPreset: NoFlyPreset.standard,
        distanceUnit: DistanceUnit.kilometers,
        timeFormat: TimeFormat.twentyFourHour,
        sitesHash: '',
      );
      final decoded = jsonDecode(other.toJsonString()) as Map<String, Object?>;
      expect(decoded['timeFormat'], 'h24');
      expect(decoded['enabled'], isFalse);
      expect(decoded['distanceUnit'], 'kilometers');
    });

    test('two states with the same values are equal', () {
      expect(state(), state());
      expect(state(), isNot(state(category: NoFlyCategory.single)));
    });
  });

  group('the site list the phone sends', () {
    const mooring = WatchSiteFeature(
      id: 'f2',
      name: 'North mooring',
      type: 'mooring',
      position: GeoPoint(28.571, 34.541),
    );
    const arch = WatchSiteFeature(
      id: 'f1',
      name: 'Arch été',
      type: 'swimThrough',
      position: GeoPoint(28.572, 34.542),
    );
    const blueHole = WatchSite(
      id: 's2',
      name: 'الثقب الأزرق',
      position: GeoPoint(28.57, 34.54),
      shoreBearingDeg: 275,
      features: [mooring, arch],
    );
    const reef = WatchSite(id: 's1', name: 'Reef', position: GeoPoint(1, 2));

    test('is sorted, so the same sites always hash the same', () {
      final a = WatchSiteCatalog(const [blueHole, reef]);
      final b = WatchSiteCatalog(const [reef, blueHole]);
      expect(a.sites.map((s) => s.id), ['s1', 's2']);
      expect(a.sites.last.features.map((f) => f.id), ['f1', 'f2']);
      expect(a.hash, b.hash);
      expect(a.hash, hasLength(64));
    });

    test('a changed bearing, name or feature changes the hash', () {
      final base = WatchSiteCatalog(const [blueHole, reef]).hash;
      WatchSite changed({
        String name = 'الثقب الأزرق',
        double? bearing = 275,
        List<WatchSiteFeature> features = const [mooring, arch],
      }) => WatchSite(
        id: 's2',
        name: name,
        position: const GeoPoint(28.57, 34.54),
        shoreBearingDeg: bearing,
        features: features,
      );
      expect(WatchSiteCatalog([changed(bearing: 90), reef]).hash, isNot(base));
      expect(
        WatchSiteCatalog([changed(bearing: null), reef]).hash,
        isNot(base),
      );
      expect(WatchSiteCatalog([changed(name: 'Blue'), reef]).hash, isNot(base));
      expect(
        WatchSiteCatalog([
          changed(features: const [mooring]),
          reef,
        ]).hash,
        isNot(base),
      );
      expect(WatchSiteCatalog([changed(), reef]).hash, base);
    });

    test('writes the format the watch reads', () {
      final catalog = WatchSiteCatalog(const [blueHole, reef]);
      final json = jsonDecode(catalog.toJsonString()) as Map<String, Object?>;

      expect(json['v'], 1);
      expect(json['hash'], catalog.hash);
      final sites = (json['sites']! as List).cast<Map<String, Object?>>();
      expect(sites[0], {
        'id': 's1',
        'name': 'Reef',
        'lat': 1,
        'lon': 2,
        'features': <Object?>[],
      });
      expect(sites[1]['name'], 'الثقب الأزرق');
      expect(sites[1]['shoreBearingDeg'], 275);
      expect((sites[1]['features']! as List).first, {
        'id': 'f1',
        'name': 'Arch été',
        'type': 'swimThrough',
        'lat': 28.572,
        'lon': 34.542,
      });
    });

    test('an empty list has a stable hash', () {
      expect(WatchSiteCatalog(const []).hash, WatchSiteCatalog(const []).hash);
      expect(
        jsonDecode(WatchSiteCatalog(const []).toJsonString()),
        containsPair('sites', <Object?>[]),
      );
    });
  });
}
