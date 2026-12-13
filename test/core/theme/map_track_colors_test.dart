import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/theme/map_track_colors.dart';

/// What the light map tiles under a track look like. The tiles do not follow
/// the app theme, so neither do the track colours, and these are the
/// backdrops they must hold up on in light and dark mode alike.
const _osmWater = Color(0xFFAAD3DF);
const _osmLand = Color(0xFFF2EFE9);
const _osmPark = Color(0xFFC8FACC);

const _lightTiles = [_osmWater, _osmLand, _osmPark];

/// True when [c] is a saturated colour in the blue and cyan band of water.
bool _isWaterHue(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl.saturation > 0.25 && hsl.hue >= 170 && hsl.hue <= 250;
}

void main() {
  final trackColours = <String, Color>{
    'track': MapTrackColors.track,
    'speed slow': MapTrackColors.speedRamp.$1,
    'speed fast': MapTrackColors.speedRamp.$2,
    'elapsed start': MapTrackColors.elapsedRamp.$1,
    'elapsed end': MapTrackColors.elapsedRamp.$2,
  };

  group('MapTrackColors', () {
    test('no track colour is a water blue', () {
      for (final MapEntry(:key, :value) in trackColours.entries) {
        expect(_isWaterHue(value), isFalse, reason: '$key is a water hue');
      }
    });

    test('the one-colour track reaches 3:1 on every light tile', () {
      for (final tile in _lightTiles) {
        expect(
          contrastRatio(MapTrackColors.track, tile),
          greaterThanOrEqualTo(3.0),
          reason: 'track on $tile',
        );
      }
    });

    test('the casing reaches 3:1 on every light tile', () {
      for (final tile in _lightTiles) {
        expect(
          contrastRatio(MapTrackColors.casing, tile),
          greaterThanOrEqualTo(3.0),
          reason: 'casing on $tile',
        );
      }
    });

    test('every track colour reaches 3:1 against its casing', () {
      // On dark satellite imagery the casing blends in, so the line itself
      // has to stand out from it.
      for (final MapEntry(:key, :value) in trackColours.entries) {
        expect(
          contrastRatio(value, MapTrackColors.casing),
          greaterThanOrEqualTo(3.0),
          reason: '$key on casing',
        );
      }
    });

    test('the one-colour track stands apart from the muted inactive one', () {
      expect(
        HSLColor.fromColor(MapTrackColors.inactive).saturation,
        lessThan(0.1),
      );
      expect(
        HSLColor.fromColor(MapTrackColors.track).saturation,
        greaterThan(0.5),
      );
    });

    test('the inactive track and the drift line reach 3:1 on light tiles', () {
      for (final tile in _lightTiles) {
        expect(
          contrastRatio(MapTrackColors.inactive, tile),
          greaterThanOrEqualTo(3.0),
        );
        expect(
          contrastRatio(MapTrackColors.driftLine, tile),
          greaterThanOrEqualTo(3.0),
        );
      }
    });

    test('ramps have distinct ends', () {
      expect(
        MapTrackColors.speedRamp.$1,
        isNot(equals(MapTrackColors.speedRamp.$2)),
      );
      expect(
        MapTrackColors.elapsedRamp.$1,
        isNot(equals(MapTrackColors.elapsedRamp.$2)),
      );
    });

    test('every colour is opaque', () {
      for (final c in [
        ...trackColours.values,
        MapTrackColors.inactive,
        MapTrackColors.casing,
        MapTrackColors.driftLine,
      ]) {
        expect(c.a, 1.0);
      }
    });
  });
}
