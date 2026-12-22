import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/domain/visibility/visibility_range.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/trips/domain/services/trip_visibility_rerate.dart';

/// Which dives a trip's new visibility scale offers to re-rate (issue
/// #5543): a range that is exactly a chip on the scale the dive read on
/// before moves to that chip's range on the new scale.
void main() {
  const diver = VisibilityScales(
    salt: VisibilityScale.coldWater,
    fresh: VisibilityScale.temperate,
    brackish: VisibilityScale.coldWater,
  );
  final coldGood = VisibilityScale.coldWater.rangeFor(VisibilityBand.good);
  final tropicalGood = VisibilityScale.tropical.rangeFor(VisibilityBand.good);

  ReRateDive dive(String id, VisibilityRange range, {WaterType? water}) =>
      (diveId: id, waterType: water, range: range);

  test('a Cold water Good moves to the Tropical Good', () {
    final moves = reRateMoves(
      dives: [dive('d1', coldGood)],
      diverScales: diver,
      oldTripScale: null,
      newTripScale: VisibilityScale.tropical,
    );
    expect(moves, [
      (
        diveId: 'd1',
        band: VisibilityBand.good,
        from: coldGood,
        to: tropicalGood,
      ),
    ]);
  });

  test('a typed range that is no chip stays', () {
    expect(
      reRateMoves(
        dives: [dive('d1', const VisibilityRange(minM: 7, maxM: 11))],
        diverScales: diver,
        oldTripScale: null,
        newTripScale: VisibilityScale.tropical,
      ),
      isEmpty,
    );
  });

  test('with no old trip scale each dive is judged on its water type', () {
    final freshGood = VisibilityScale.temperate.rangeFor(VisibilityBand.good);
    final moves = reRateMoves(
      dives: [
        dive('lake', freshGood, water: WaterType.fresh),
        // Cold water's Good on a fresh dive was never a chip there.
        dive('odd', coldGood, water: WaterType.fresh),
      ],
      diverScales: diver,
      oldTripScale: null,
      newTripScale: VisibilityScale.tropical,
    );
    expect(moves.map((m) => m.diveId), ['lake']);
    expect(moves.single.to, tropicalGood);
  });

  test('clearing the trip scale moves back to each water type', () {
    final moves = reRateMoves(
      dives: [dive('d1', tropicalGood, water: WaterType.fresh)],
      diverScales: diver,
      oldTripScale: VisibilityScale.tropical,
      newTripScale: null,
    );
    expect(
      moves.single.to,
      VisibilityScale.temperate.rangeFor(VisibilityBand.good),
    );
  });

  test('a band with the same range on both scales is not offered', () {
    // Excellent on both custom scales starts at 20 m.
    const a = VisibilityScale(
      excellentAtOrAboveM: 20,
      goodAtOrAboveM: 10,
      moderateAtOrAboveM: 4,
    );
    const b = VisibilityScale(
      excellentAtOrAboveM: 20,
      goodAtOrAboveM: 12,
      moderateAtOrAboveM: 4,
    );
    final excellent = a.rangeFor(VisibilityBand.excellent);
    expect(
      reRateMoves(
        dives: [dive('d1', excellent)],
        diverScales: diver,
        oldTripScale: a,
        newTripScale: b,
      ),
      isEmpty,
    );
  });

  test('no change of scale offers nothing', () {
    expect(
      reRateMoves(
        dives: [dive('d1', tropicalGood)],
        diverScales: diver,
        oldTripScale: VisibilityScale.tropical,
        newTripScale: VisibilityScale.tropical,
      ),
      isEmpty,
    );
  });

  test('moves group by band, from and to', () {
    final moves = reRateMoves(
      dives: [
        dive('a', coldGood),
        dive('b', coldGood),
        dive('c', VisibilityScale.coldWater.rangeFor(VisibilityBand.poor)),
      ],
      diverScales: diver,
      oldTripScale: null,
      newTripScale: VisibilityScale.tropical,
    );
    final groups = groupReRateMoves(moves);
    expect(groups.map((g) => (g.band, g.count)), [
      (VisibilityBand.good, 2),
      (VisibilityBand.poor, 1),
    ]);
  });
}
