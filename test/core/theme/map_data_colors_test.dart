import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/theme/map_data_colors.dart';

void main() {
  group('MapDataColors', () {
    test('the sequential ramp has five steps, lightest first', () {
      const ramp = MapDataColors.sequential;
      expect(ramp, hasLength(5));
      for (var i = 1; i < ramp.length; i++) {
        expect(
          ramp[i].computeLuminance(),
          lessThan(ramp[i - 1].computeLuminance()),
          reason: 'step $i is not darker than step ${i - 1}',
        );
      }
    });

    test('the categorical palette has seven distinct colors, none shared '
        'with Other or No data', () {
      const cats = MapDataColors.categorical;
      expect(cats, hasLength(7));
      expect(cats.toSet(), hasLength(7));
      expect(cats, isNot(contains(MapDataColors.other)));
      expect(cats, isNot(contains(MapDataColors.noData)));
      expect(MapDataColors.other, isNot(MapDataColors.noData));
    });

    test('every fill stands out from the bubble outline', () {
      final fills = <String, Color>{
        for (var i = 0; i < 5; i++)
          'sequential $i': MapDataColors.sequential[i],
        for (var i = 0; i < 7; i++)
          'categorical $i': MapDataColors.categorical[i],
        for (var i = 0; i < 5; i++) 'diverging $i': MapDataColors.diverging[i],
        'other': MapDataColors.other,
        'noData': MapDataColors.noData,
        'single': MapDataColors.single,
      };
      for (final MapEntry(:key, :value) in fills.entries) {
        expect(
          contrastRatio(value, MapDataColors.outline),
          greaterThanOrEqualTo(3.0),
          reason: '$key is too close to the outline',
        );
      }
    });

    test('layer hues are distinct from each other and from the single '
        'color', () {
      final hues = [...MapDataColors.layerHues.values, MapDataColors.single];
      expect(MapDataColors.layerHues, hasLength(23));
      expect(hues.toSet(), hasLength(24));
    });

    test('every layer hue is opaque and stands out from the outline', () {
      for (final MapEntry(:key, :value) in MapDataColors.layerHues.entries) {
        expect(value.a, 1.0, reason: '$key is not opaque');
        expect(
          contrastRatio(value, MapDataColors.outline),
          greaterThanOrEqualTo(3.0),
          reason: '$key is too close to the outline',
        );
      }
    });

    test('the severity tones of a layer run light to dark', () {
      const hues = MapDataColors.layerHues;
      for (final tones in [
        ['incidentsMinor', 'incidentsModerate', 'incidentsSerious'],
        ['findingsInfo', 'findingsCaution', 'findingsSignificant'],
      ]) {
        final contrasts = [
          for (final name in tones)
            contrastRatio(hues[name]!, MapDataColors.outline),
        ];
        expect(contrasts[0], lessThan(contrasts[1]), reason: '$tones');
        expect(contrasts[1], lessThan(contrasts[2]), reason: '$tones');
      }
    });

    test('the season tones run light to dark and each stands out from the '
        'outline', () {
      const tones = MapDataColors.seasonsTones;
      expect(tones, hasLength(4));
      expect(tones.last, MapDataColors.seasons);
      final contrasts = [
        for (final tone in tones) contrastRatio(tone, MapDataColors.outline),
      ];
      expect(contrasts.first, greaterThanOrEqualTo(3.0));
      for (var i = 1; i < contrasts.length; i++) {
        expect(contrasts[i], greaterThan(contrasts[i - 1]), reason: 'tone $i');
      }
    });

    test('a tone that carries its count in white keeps the count '
        'readable', () {
      // A findings pill writes its count in small white text on the tone.
      for (final name in [
        'findingsInfo',
        'findingsCaution',
        'findingsSignificant',
      ]) {
        expect(
          contrastRatio(MapDataColors.layerHues[name]!, MapDataColors.outline),
          greaterThanOrEqualTo(4.5),
          reason: name,
        );
      }
    });

    test('sequentialAt spreads fewer classes across the ramp', () {
      const ramp = MapDataColors.sequential;
      expect(MapDataColors.sequentialAt(0, 1), ramp[2]);
      expect(MapDataColors.sequentialAt(0, 2), ramp[0]);
      expect(MapDataColors.sequentialAt(1, 2), ramp[4]);
      expect(MapDataColors.sequentialAt(1, 3), ramp[2]);
      for (var i = 0; i < 5; i++) {
        expect(MapDataColors.sequentialAt(i, 5), ramp[i]);
      }
    });

    test('sequentialAt clamps an index past the last class', () {
      expect(MapDataColors.sequentialAt(9, 5), MapDataColors.sequential[4]);
      expect(MapDataColors.sequentialAt(-1, 5), MapDataColors.sequential[0]);
    });

    test('diverging has five colours, its ends darker than its middle', () {
      const ramp = MapDataColors.diverging;
      expect(ramp, hasLength(5));
      final middle = ramp[2].computeLuminance();
      expect(ramp[0].computeLuminance(), lessThan(middle));
      expect(ramp[4].computeLuminance(), lessThan(middle));
      expect(ramp[0].computeLuminance(), lessThan(ramp[1].computeLuminance()));
      expect(ramp[4].computeLuminance(), lessThan(ramp[3].computeLuminance()));
    });

    test('diverging middle differs from noData', () {
      expect(MapDataColors.diverging[2], isNot(MapDataColors.noData));
    });
  });
}
