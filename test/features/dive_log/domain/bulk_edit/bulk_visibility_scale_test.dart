import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_visibility_scale.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Which scale bulk edit's Visibility row reads (issue #5212): the one every
/// selected dive will be on once the edit is written, or none when they will
/// be on different ones.
void main() {
  const scales = VisibilityScales(
    salt: VisibilityScale.tropical,
    fresh: VisibilityScale.coldWater,
    brackish: VisibilityScale.temperate,
  );
  const lake = DiveSite(id: 'lake', name: 'Lake', waterType: WaterType.fresh);
  const noWater = DiveSite(id: 'pier', name: 'Pier');

  const freshDive = (own: WaterType.fresh, site: null);
  const saltDive = (own: WaterType.salt, site: null);
  const unknownDive = (own: null, site: null);
  const onSaltSite = (own: null, site: WaterType.salt);

  group('waterTypeAfterBulkEdit', () {
    test('an untouched dive keeps its own, else its site', () {
      expect(waterTypeAfterBulkEdit(freshDive), WaterType.fresh);
      expect(waterTypeAfterBulkEdit(onSaltSite), WaterType.salt);
      expect(waterTypeAfterBulkEdit(unknownDive), isNull);
    });

    test('a site with a water type replaces the dive own', () {
      expect(
        waterTypeAfterBulkEdit(saltDive, setsSite: true, site: lake),
        WaterType.fresh,
      );
    });

    test('a site with no water type keeps the dive own', () {
      expect(
        waterTypeAfterBulkEdit(saltDive, setsSite: true, site: noWater),
        WaterType.salt,
      );
    });

    test('clearing the site leaves only the dive own', () {
      expect(waterTypeAfterBulkEdit(onSaltSite, setsSite: true), isNull);
    });

    test('a water type set in the edit wins over the site', () {
      expect(
        waterTypeAfterBulkEdit(
          onSaltSite,
          setsSite: true,
          site: lake,
          setsWaterType: true,
          waterType: WaterType.brackish,
        ),
        WaterType.brackish,
      );
    });

    test('clearing the water type falls back to the site', () {
      expect(
        waterTypeAfterBulkEdit((
          own: WaterType.fresh,
          site: WaterType.salt,
        ), setsWaterType: true),
        WaterType.salt,
      );
    });
  });

  group('bulkVisibilityScale', () {
    test('one water type gives its scale', () {
      expect(
        bulkVisibilityScale(scales, [freshDive, freshDive]),
        VisibilityScale.coldWater,
      );
    });

    test('salt and unknown share the salt scale', () {
      expect(
        bulkVisibilityScale(scales, [saltDive, unknownDive, onSaltSite]),
        VisibilityScale.tropical,
      );
    });

    test('mixed water types give no single scale', () {
      expect(bulkVisibilityScale(scales, [freshDive, saltDive]), isNull);
    });

    test('a water type set for every dive makes them one scale', () {
      expect(
        bulkVisibilityScale(
          scales,
          [freshDive, saltDive],
          setsWaterType: true,
          waterType: WaterType.fresh,
        ),
        VisibilityScale.coldWater,
      );
    });

    test('mixed water types on equal scales still give one scale', () {
      // Fresh left as Same as salt reads on the salt scale.
      const sameAsSalt = VisibilityScales.uniform(VisibilityScale.tropical);
      expect(
        bulkVisibilityScale(sameAsSalt, [freshDive, saltDive]),
        VisibilityScale.tropical,
      );
    });

    test('an empty selection reads on salt', () {
      expect(bulkVisibilityScale(scales, const []), VisibilityScale.tropical);
    });
  });

  group('before the selection water types load', () {
    const scales = VisibilityScales(
      salt: VisibilityScale.tropical,
      fresh: VisibilityScale.coldWater,
      brackish: VisibilityScale.temperate,
    );

    test('no single scale is claimed', () {
      expect(bulkVisibilityScale(scales, null), isNull);
    });

    // A dive's trip may lend a scale that wins over its water type (issue
    // #5543), and the trips are read with the water types, so a water type
    // alone no longer settles it.
    test('a water type set for every dive claims nothing alone', () {
      expect(
        bulkVisibilityScale(
          scales,
          null,
          setsWaterType: true,
          waterType: WaterType.fresh,
        ),
        isNull,
      );
    });

    test('a trip set for every dive decides it', () {
      expect(
        bulkVisibilityScale(
          scales,
          null,
          setsTrip: true,
          newTripScale: VisibilityScale.temperate,
        ),
        VisibilityScale.temperate,
      );
    });

    test('a scale-less trip and a water type set for every dive decide it', () {
      expect(
        bulkVisibilityScale(
          scales,
          null,
          setsTrip: true,
          setsWaterType: true,
          waterType: WaterType.fresh,
        ),
        VisibilityScale.coldWater,
      );
    });
  });

  group('a trip scale (issue #5543)', () {
    test('dives on one trip read its scale whatever their water', () {
      expect(
        bulkVisibilityScale(
          scales,
          [freshDive, saltDive],
          tripScales: [VisibilityScale.coldWater, VisibilityScale.coldWater],
        ),
        VisibilityScale.coldWater,
      );
    });

    test('a trip dive and an off-trip dive on other scales give none', () {
      expect(
        bulkVisibilityScale(
          scales,
          [saltDive, saltDive],
          tripScales: [VisibilityScale.coldWater, null],
        ),
        isNull,
      );
    });

    test('a trip set in the edit replaces each dive scale', () {
      expect(
        bulkVisibilityScale(
          scales,
          [freshDive, saltDive],
          tripScales: [VisibilityScale.coldWater, null],
          setsTrip: true,
          newTripScale: VisibilityScale.temperate,
        ),
        VisibilityScale.temperate,
      );
    });

    test('a trip cleared or set to one with none falls to water type', () {
      expect(
        bulkVisibilityScale(
          scales,
          [saltDive, saltDive],
          tripScales: [VisibilityScale.coldWater, null],
          setsTrip: true,
        ),
        VisibilityScale.tropical,
      );
    });
  });
}
