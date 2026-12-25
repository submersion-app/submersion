import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';

void main() {
  // About 1 m of latitude, for placing points at known distances.
  const metre = 1 / 111195.0;
  const origin = GeoPoint(46.5, 7.5);
  GeoPoint north(double metres) =>
      GeoPoint(origin.latitude + metres * metre, origin.longitude);

  DiveSite site(String id, GeoPoint? location) =>
      DiveSite(id: id, name: 'Site $id', location: location);

  group('validGpsFix', () {
    test('keeps a real position', () {
      expect(validGpsFix(origin), origin);
    });

    test('drops null, 0/0, out-of-range and non-finite values', () {
      expect(validGpsFix(null), isNull);
      expect(validGpsFix(const GeoPoint(0, 0)), isNull);
      expect(validGpsFix(const GeoPoint(91, 7)), isNull);
      expect(validGpsFix(const GeoPoint(46, -181)), isNull);
      expect(validGpsFix(const GeoPoint(double.nan, 7)), isNull);
    });
  });

  group('phoneFixApplies', () {
    final takenAt = DateTime.utc(2026, 7, 1, 15);
    final fix = PhoneFix(
      point: origin,
      accuracyMeters: 20,
      takenAtWallClock: takenAt,
    );

    test('applies to a dive that ended within the last 3 hours', () {
      expect(
        phoneFixApplies(
          fix,
          diveEndWallClock: takenAt.subtract(const Duration(hours: 2)),
          maxAccuracyMeters: 100,
        ),
        isTrue,
      );
    });

    test('does not apply to a dive that ended more than 3 hours before', () {
      expect(
        phoneFixApplies(
          fix,
          diveEndWallClock: takenAt.subtract(
            const Duration(hours: 3, minutes: 1),
          ),
          maxAccuracyMeters: 100,
        ),
        isFalse,
      );
    });

    test('allows a computer clock running up to 30 minutes ahead', () {
      expect(
        phoneFixApplies(
          fix,
          diveEndWallClock: takenAt.add(const Duration(minutes: 30)),
          maxAccuracyMeters: 100,
        ),
        isTrue,
      );
      expect(
        phoneFixApplies(
          fix,
          diveEndWallClock: takenAt.add(const Duration(minutes: 31)),
          maxAccuracyMeters: 100,
        ),
        isFalse,
      );
    });

    test('does not apply when the fix is less accurate than the radius', () {
      final coarse = PhoneFix(
        point: origin,
        accuracyMeters: 250,
        takenAtWallClock: takenAt,
      );
      expect(
        phoneFixApplies(
          coarse,
          diveEndWallClock: takenAt,
          maxAccuracyMeters: 100,
        ),
        isFalse,
      );
    });

    test('does not apply when the fix has no usable accuracy', () {
      final unknown = PhoneFix(
        point: origin,
        accuracyMeters: double.nan,
        takenAtWallClock: takenAt,
      );
      expect(
        phoneFixApplies(
          unknown,
          diveEndWallClock: takenAt,
          maxAccuracyMeters: 100,
        ),
        isFalse,
      );
    });

    test('does not apply when the fix reports an unknown accuracy as 0.0', () {
      final unknown = PhoneFix(
        point: origin,
        accuracyMeters: 0,
        takenAtWallClock: takenAt,
      );
      expect(
        phoneFixApplies(
          unknown,
          diveEndWallClock: takenAt,
          maxAccuracyMeters: 100,
        ),
        isFalse,
      );
    });
  });

  group('autoSitePosition', () {
    final takenAt = DateTime.utc(2026, 7, 1, 15);
    final phone = PhoneFix(
      point: north(500),
      accuracyMeters: 10,
      takenAtWallClock: takenAt,
    );

    test('prefers the dive computer exit fix over the entry fix', () {
      final result = autoSitePosition(
        entry: north(50),
        exit: north(20),
        diveEndWallClock: takenAt,
        phoneFix: phone,
        maxAccuracyMeters: 100,
      );
      expect(result?.point, north(20));
      expect(result?.source, AutoSitePointSource.diveComputer);
    });

    test('falls back to the entry fix when the exit fix is invalid', () {
      final result = autoSitePosition(
        entry: north(50),
        exit: const GeoPoint(0, 0),
        diveEndWallClock: takenAt,
        maxAccuracyMeters: 100,
      );
      expect(result?.point, north(50));
      expect(result?.source, AutoSitePointSource.diveComputer);
    });

    test('uses the phone fix when the computer recorded no position', () {
      final result = autoSitePosition(
        diveEndWallClock: takenAt.subtract(const Duration(hours: 1)),
        phoneFix: phone,
        maxAccuracyMeters: 100,
      );
      expect(result?.point, north(500));
      expect(result?.source, AutoSitePointSource.phone);
    });

    test('gives no position for an old dive without computer GPS', () {
      final result = autoSitePosition(
        diveEndWallClock: takenAt.subtract(const Duration(days: 2)),
        phoneFix: phone,
        maxAccuracyMeters: 100,
      );
      expect(result, isNull);
    });

    test('gives no position without any source', () {
      expect(
        autoSitePosition(diveEndWallClock: takenAt, maxAccuracyMeters: 100),
        isNull,
      );
    });
  });

  group('nearestSiteWithin', () {
    test('links the nearest own site, however close the runner-up', () {
      final result = nearestSiteWithin(origin, [
        site('far', north(90)),
        site('near', north(60)),
      ], radiusMeters: 100);
      expect(result?.site.id, 'near');
      expect(result?.distanceMeters, closeTo(60, 0.5));
    });

    test('finds nothing beyond the radius', () {
      expect(
        nearestSiteWithin(origin, [site('a', north(140))], radiusMeters: 100),
        isNull,
      );
    });

    test('counts a site exactly on the radius', () {
      final onEdge = nearestSiteWithin(origin, [
        site('edge', north(100)),
      ], radiusMeters: 100.5);
      expect(onEdge?.site.id, 'edge');
    });

    test('skips sites without coordinates and handles an empty list', () {
      expect(
        nearestSiteWithin(origin, [site('none', null)], radiusMeters: 100),
        isNull,
      );
      expect(nearestSiteWithin(origin, const [], radiusMeters: 100), isNull);
    });
  });
}
