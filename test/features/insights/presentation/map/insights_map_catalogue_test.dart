import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/layers/journey_layer.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  group('catalogue', () {
    test('layer ids are unique and every layer has a title', () {
      final ids = [for (final l in kInsightsMapLayers) l.id];
      expect(ids.toSet(), hasLength(ids.length));
      for (final layer in kInsightsMapLayers) {
        expect(layer.title(l10n), isNotEmpty, reason: layer.id);
      }
    });

    test('lists Sites, Dive density and Journey lines in panel order', () {
      expect(
        [for (final l in kInsightsMapLayers) l.title(l10n)],
        ['Sites', 'Dive density', 'Journey lines'],
      );
    });

    test('only Sites is on at first', () {
      expect(defaultInsightsMapLayers(), {'sites'});
    });

    test('enabled layers draw density, then journeys, then sites', () {
      expect(
        [
          for (final l in enabledLayersInDrawOrder({
            'sites',
            'density',
            'journey',
          }))
            l.id,
        ],
        ['density', 'journey', 'sites'],
      );
      expect(enabledLayersInDrawOrder(const {}), isEmpty);
      expect(enabledLayersInDrawOrder({'nope'}), isEmpty);
    });
  });

  group('journey line scales', () {
    test('width grows with trips, from the thinnest to the thickest', () {
      // Never thinner than 3 px, so the thinnest line still reads over its
      // edges on any basemap.
      expect(journeyLineWidth(1, 1), 4);
      expect(journeyLineWidth(1, 9), 3);
      expect(journeyLineWidth(3, 9), 5.5);
      expect(journeyLineWidth(9, 9), 8);
    });

    test('the newest pair is strongest, the oldest faintest', () {
      // The oldest stays above half strength: fainter, never hard to see.
      expect(journeyLineOpacity(0, 3), 0.55);
      expect(journeyLineOpacity(1, 3), closeTo(0.775, 1e-9));
      expect(journeyLineOpacity(2, 3), 1.0);
      expect(journeyLineOpacity(0, 1), 1.0);
    });
  });
}
