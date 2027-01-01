import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/features/dive_sites/domain/services/water_type_suggestion.dart';

/// Which water type a site is offered (issue #6387).
void main() {
  WaterEvidence sea({
    WaterType? type = WaterType.salt,
    bool contained = true,
    bool confirmed = true,
  }) => WaterEvidence(
    type: type,
    isSea: true,
    contained: contained,
    confirmed: confirmed,
  );
  WaterEvidence tagged(WaterType type, {bool contained = true}) =>
      WaterEvidence(type: type, isSea: false, contained: contained);

  test('a sea that was not confirmed is not certain', () {
    expect(suggestWaterType(sea(confirmed: false), const []), (
      type: WaterType.salt,
      certain: false,
    ));
  });

  test('a salt lagoon beside a quarry is not its water', () {
    expect(
      suggestWaterType(tagged(WaterType.salt, contained: false), ['quarry']),
      (type: WaterType.fresh, certain: false),
    );
  });

  test('a river only near a tagged feature takes its water', () {
    expect(
      suggestWaterType(tagged(WaterType.fresh, contained: false), ['river']),
      (type: WaterType.fresh, certain: false),
    );
  });

  test('a site in a confirmed sea takes its water, for certain', () {
    expect(suggestWaterType(sea(), const ['reef']), (
      type: WaterType.salt,
      certain: true,
    ));
    expect(suggestWaterType(sea(type: WaterType.brackish), const []), (
      type: WaterType.brackish,
      certain: true,
    ));
  });

  test('a site only near a sea is not certain', () {
    expect(suggestWaterType(sea(contained: false), const []), (
      type: WaterType.salt,
      certain: false,
    ));
  });

  test('a sea of no one kind suggests nothing', () {
    expect(suggestWaterType(sea(type: null), const []), isNull);
  });

  test('a tagged lake speaks before the site type', () {
    expect(suggestWaterType(tagged(WaterType.salt), const ['lake']), (
      type: WaterType.salt,
      certain: true,
    ));
    expect(
      suggestWaterType(tagged(WaterType.fresh, contained: false), const []),
      (type: WaterType.fresh, certain: false),
    );
  });

  test('an inland type alone is fresh but never certain', () {
    for (final type in ['lake', 'quarry', 'river']) {
      expect(suggestWaterType(null, [type]), (
        type: WaterType.fresh,
        certain: false,
      ), reason: type);
    }
  });

  test('a quarry by the coast is not the sea', () {
    expect(suggestWaterType(sea(), const ['quarry']), (
      type: WaterType.fresh,
      certain: false,
    ));
  });

  test('a river by the sea may be its estuary', () {
    expect(suggestWaterType(sea(), const ['river']), isNull);
  });

  test('a cenote, spring or pool is never guessed', () {
    for (final type in ['cenote', 'spring', 'pool']) {
      expect(suggestWaterType(sea(), [type]), isNull, reason: type);
      expect(
        suggestWaterType(tagged(WaterType.fresh), [type, 'lake']),
        isNull,
        reason: type,
      );
      expect(suggestWaterType(null, [type]), isNull, reason: type);
    }
  });

  test('nothing known suggests nothing', () {
    expect(suggestWaterType(null, const ['reef']), isNull);
  });
}
