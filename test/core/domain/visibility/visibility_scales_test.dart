import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';

/// One visibility scale per water type (issue #5212).
void main() {
  const scales = VisibilityScales(
    salt: VisibilityScale.tropical,
    fresh: VisibilityScale.coldWater,
    brackish: VisibilityScale.temperate,
  );

  group('forWaterType', () {
    test('an unknown water type uses the salt scale', () {
      expect(scales.forWaterType(null), VisibilityScale.tropical);
    });

    test('each water type uses its own scale', () {
      expect(scales.forWaterType(WaterType.salt), VisibilityScale.tropical);
      expect(scales.forWaterType(WaterType.fresh), VisibilityScale.coldWater);
      expect(
        scales.forWaterType(WaterType.brackish),
        VisibilityScale.temperate,
      );
    });
  });

  group('resolveOverride', () {
    test('no preset means the same as salt', () {
      expect(
        VisibilityScales.resolveOverride(
          salt: VisibilityScale.temperate,
          preset: null,
        ),
        VisibilityScale.temperate,
      );
    });

    test('a named preset gives that preset', () {
      expect(
        VisibilityScales.resolveOverride(
          salt: VisibilityScale.tropical,
          preset: VisibilityScalePreset.coldWater,
        ),
        VisibilityScale.coldWater,
      );
    });

    test('a custom preset missing a threshold falls back to salt, '
        'not tropical', () {
      expect(
        VisibilityScales.resolveOverride(
          salt: VisibilityScale.temperate,
          preset: VisibilityScalePreset.custom,
          excellentM: 10,
          goodM: 5,
        ),
        VisibilityScale.temperate,
      );
    });

    test('a custom preset out of order falls back to salt', () {
      expect(
        VisibilityScales.resolveOverride(
          salt: VisibilityScale.temperate,
          preset: VisibilityScalePreset.custom,
          excellentM: 5,
          goodM: 10,
          moderateM: 2,
        ),
        VisibilityScale.temperate,
      );
    });

    test('a valid custom preset gives its own thresholds', () {
      expect(
        VisibilityScales.resolveOverride(
          salt: VisibilityScale.tropical,
          preset: VisibilityScalePreset.custom,
          excellentM: 10,
          goodM: 5,
          moderateM: 2,
        ),
        const VisibilityScale(
          excellentAtOrAboveM: 10,
          goodAtOrAboveM: 5,
          moderateAtOrAboveM: 2,
        ),
      );
    });
  });

  test('equal scales make equal instances', () {
    const twin = VisibilityScales(
      salt: VisibilityScale.tropical,
      fresh: VisibilityScale.coldWater,
      brackish: VisibilityScale.temperate,
    );
    expect(twin, scales);
    expect(twin.hashCode, scales.hashCode);
    expect(
      scales,
      isNot(
        const VisibilityScales(
          salt: VisibilityScale.tropical,
          fresh: VisibilityScale.tropical,
          brackish: VisibilityScale.temperate,
        ),
      ),
    );
  });

  test('isUniform is true only when fresh and brackish match salt', () {
    const uniform = VisibilityScales(
      salt: VisibilityScale.tropical,
      fresh: VisibilityScale.tropical,
      brackish: VisibilityScale.tropical,
    );
    expect(uniform.isUniform, isTrue);
    expect(scales.isUniform, isFalse);
  });

  test('uniform gives every water type the same scale', () {
    const uniform = VisibilityScales.uniform(VisibilityScale.coldWater);
    expect(uniform.salt, VisibilityScale.coldWater);
    expect(uniform.fresh, VisibilityScale.coldWater);
    expect(uniform.brackish, VisibilityScale.coldWater);
    expect(uniform.isUniform, isTrue);
  });
}
