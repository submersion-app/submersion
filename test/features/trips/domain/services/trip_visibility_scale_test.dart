import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/effective_visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_scale.dart';

/// A dive's visibility scale (issue #5543): its trip's, else its valid
/// parent trip's, else the diver's scale for its water type.
void main() {
  const diver = VisibilityScales(
    salt: VisibilityScale.coldWater,
    fresh: VisibilityScale.temperate,
    brackish: VisibilityScale.coldWater,
  );
  const custom = VisibilityScale(
    excellentAtOrAboveM: 8,
    goodAtOrAboveM: 4,
    moderateAtOrAboveM: 1.5,
  );

  Trip trip({
    VisibilityScalePreset? preset,
    double? excellent,
    double? good,
    double? moderate,
  }) => Trip(
    id: 't',
    name: 'Trip',
    startDate: DateTime(2026, 6, 1),
    endDate: DateTime(2026, 6, 8),
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    visibilityScalePreset: preset,
    visibilityExcellentM: excellent,
    visibilityGoodM: good,
    visibilityModerateM: moderate,
  );

  group('Trip.visibilityScale', () {
    test('none set reads null', () {
      expect(trip().visibilityScale, isNull);
    });

    test('a preset reads its scale', () {
      expect(
        trip(preset: VisibilityScalePreset.tropical).visibilityScale,
        VisibilityScale.tropical,
      );
    });

    test('custom with three valid thresholds reads them', () {
      expect(
        trip(
          preset: VisibilityScalePreset.custom,
          excellent: 8,
          good: 4,
          moderate: 1.5,
        ).visibilityScale,
        custom,
      );
    });

    test('custom with a missing threshold reads null', () {
      expect(
        trip(
          preset: VisibilityScalePreset.custom,
          excellent: 8,
          moderate: 1.5,
        ).visibilityScale,
        isNull,
      );
    });

    test('custom thresholds that do not descend read null', () {
      expect(
        trip(
          preset: VisibilityScalePreset.custom,
          excellent: 4,
          good: 8,
          moderate: 1.5,
        ).visibilityScale,
        isNull,
      );
    });

    test('kept custom values do not count under a preset', () {
      expect(
        trip(
          preset: VisibilityScalePreset.temperate,
          excellent: 8,
          good: 4,
          moderate: 1.5,
        ).visibilityScale,
        VisibilityScale.temperate,
      );
    });
  });

  group('tripVisibilityScale', () {
    test('no trip is null', () {
      expect(tripVisibilityScale(null), isNull);
    });

    test('a side trip with none takes its parent', () {
      expect(
        tripVisibilityScale(
          trip(),
          validParent: trip(preset: VisibilityScalePreset.tropical),
        ),
        VisibilityScale.tropical,
      );
    });

    test('a side trip with its own scale ignores the parent', () {
      expect(
        tripVisibilityScale(
          trip(preset: VisibilityScalePreset.coldWater),
          validParent: trip(preset: VisibilityScalePreset.tropical),
        ),
        VisibilityScale.coldWater,
      );
    });

    test('a broken custom side trip falls to the parent', () {
      expect(
        tripVisibilityScale(
          trip(preset: VisibilityScalePreset.custom, excellent: 8),
          validParent: trip(preset: VisibilityScalePreset.tropical),
        ),
        VisibilityScale.tropical,
      );
    });
  });

  group('effectiveVisibilityScale', () {
    test('no trip scale uses the water type', () {
      expect(
        effectiveVisibilityScale(
          diverScales: diver,
          waterType: WaterType.fresh,
          tripScale: null,
        ),
        VisibilityScale.temperate,
      );
    });

    test('a trip scale replaces every water type', () {
      for (final water in [null, ...WaterType.values]) {
        expect(
          effectiveVisibilityScale(
            diverScales: diver,
            waterType: water,
            tripScale: VisibilityScale.tropical,
          ),
          VisibilityScale.tropical,
          reason: '$water',
        );
      }
    });
  });

  group('visibilityScaleSource', () {
    test('names where the scale comes from', () {
      final tropical = trip(preset: VisibilityScalePreset.tropical);
      expect(visibilityScaleSource(null), VisibilityScaleSource.diver);
      expect(visibilityScaleSource(trip()), VisibilityScaleSource.diver);
      expect(visibilityScaleSource(tropical), VisibilityScaleSource.trip);
      expect(
        visibilityScaleSource(trip(), validParent: tropical),
        VisibilityScaleSource.parentTrip,
      );
      expect(
        visibilityScaleSource(tropical, validParent: tropical),
        VisibilityScaleSource.trip,
      );
    });
  });
}
