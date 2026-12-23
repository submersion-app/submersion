import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/gps_log/domain/track_colorization.dart';
import 'package:submersion/features/gps_log/presentation/widgets/gps_track_polyline_layer.dart';

/// What the map tiles under a track look like. The tiles do not follow the
/// app theme, so neither do the track colours, and these are the backdrops
/// they must hold up on in light and dark mode alike.
///
/// Light tiles: OpenStreetMap water, land and park.
const _lightTiles = [Color(0xFFAAD3DF), Color(0xFFF2EFE9), Color(0xFFC8FACC)];

/// Dark tiles: Esri satellite deep water, shallow water and forest.
const _darkTiles = [Color(0xFF0B1A2A), Color(0xFF10202E), Color(0xFF1E2A1E)];

/// True when [c] is a saturated colour in the blue and cyan band of water.
bool _isWaterHue(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl.saturation > 0.25 && hsl.hue >= 170 && hsl.hue <= 250;
}

void main() {
  // Every colour a line is drawn in over a dark edge: the one-colour track
  // and every bucket of both ramps, as the GPS track page draws them.
  final speed = trackBucketColors(TrackColorMode.speed, kTrackColorBuckets);
  final elapsed = trackBucketColors(TrackColorMode.elapsed, kTrackColorBuckets);
  final casedColours = <String, Color>{
    'track': MapTrackColors.track,
    for (var i = 0; i < speed.length; i++) 'speed bucket $i': speed[i],
    for (var i = 0; i < elapsed.length; i++) 'elapsed bucket $i': elapsed[i],
  };

  group('MapTrackColors', () {
    test('no line colour is a water blue', () {
      for (final MapEntry(:key, :value) in casedColours.entries) {
        expect(_isWaterHue(value), isFalse, reason: '$key is a water hue');
      }
    });

    test('every cased line colour reaches 3:1 against the dark edge', () {
      for (final MapEntry(:key, :value) in casedColours.entries) {
        expect(
          contrastRatio(value, MapTrackColors.casing),
          greaterThanOrEqualTo(3.0),
          reason: '$key on casing',
        );
      }
    });

    test('the dark edge reaches 3:1 on every light tile', () {
      for (final tile in _lightTiles) {
        expect(
          contrastRatio(MapTrackColors.casing, tile),
          greaterThanOrEqualTo(3.0),
          reason: 'casing on $tile',
        );
      }
    });

    test('the light edge reaches 3:1 on every dark tile', () {
      for (final tile in _darkTiles) {
        expect(
          contrastRatio(MapTrackColors.halo, tile),
          greaterThanOrEqualTo(3.0),
          reason: 'halo on $tile',
        );
      }
    });

    test('the light and dark edges stand apart from each other', () {
      expect(
        contrastRatio(MapTrackColors.halo, MapTrackColors.casing),
        greaterThanOrEqualTo(3.0),
      );
    });

    test('the lines drawn on the light edge alone reach 3:1 against it and '
        'on every light tile', () {
      for (final line in [MapTrackColors.inactive, MapTrackColors.driftLine]) {
        expect(
          contrastRatio(line, MapTrackColors.halo),
          greaterThanOrEqualTo(3.0),
        );
        for (final tile in _lightTiles) {
          expect(contrastRatio(line, tile), greaterThanOrEqualTo(3.0));
        }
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

    test('lightness changes steadily along each ramp, so its ends stay apart '
        'without telling hues apart', () {
      for (final (name, ramp) in [('speed', speed), ('elapsed', elapsed)]) {
        final lightness = [for (final c in ramp) c.computeLuminance()];
        final rising = lightness.last > lightness.first;
        for (var i = 1; i < lightness.length; i++) {
          expect(
            rising
                ? lightness[i] > lightness[i - 1]
                : lightness[i] < lightness[i - 1],
            isTrue,
            reason: '$name bucket $i breaks the lightness order',
          );
        }
        expect(
          contrastRatio(ramp.first, ramp.last),
          greaterThanOrEqualTo(3.0),
          reason: '$name ends',
        );
      }
    });

    test('every colour is opaque', () {
      for (final c in [
        ...casedColours.values,
        MapTrackColors.inactive,
        MapTrackColors.casing,
        MapTrackColors.halo,
        MapTrackColors.driftLine,
      ]) {
        expect(c.a, 1.0);
      }
    });
  });

  group('lake outline', () {
    test('reaches 3:1 on every light tile', () {
      for (final tile in _lightTiles) {
        expect(
          contrastRatio(MapTrackColors.lakeOutline, tile),
          greaterThanOrEqualTo(3.0),
          reason: 'lake outline on $tile',
        );
      }
    });

    test('its halo reaches 3:1 on every dark tile', () {
      for (final tile in _darkTiles) {
        expect(
          contrastRatio(MapTrackColors.halo, tile),
          greaterThanOrEqualTo(3.0),
          reason: 'halo on $tile',
        );
      }
    });
  });
}
