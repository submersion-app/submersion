import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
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

    test('lists the layers in panel order, section by section', () {
      List<String> titles(InsightsMapLayerGroup group) => [
        for (final l in kInsightsMapLayers)
          if (l.group == group) l.title(l10n),
      ];
      expect(titles(InsightsMapLayerGroup.yourDives), [
        'Sites',
        'Dive density',
        'Grid',
        'Area totals',
        'Journey lines',
        'Seasons',
        'Buddies',
        'Current',
        'Wind',
        'Entry and exit points',
        'Records and extremes',
        'Planned dives',
        'Near-misses',
        'Safety findings',
      ]);
      expect(titles(InsightsMapLayerGroup.routesAndTrips), [
        'GPS tracks',
        'Underwater tracks',
        'Underwater coverage',
        'Trips',
      ]);
      expect(titles(InsightsMapLayerGroup.lifeAndPhotos), [
        'Species sightings',
        'Photos',
        'Photo density',
      ]);
      expect(titles(InsightsMapLayerGroup.places), [
        'Dive centers',
        'Emergency chambers',
        'Wish list',
        'Sites not dived',
        'Landmarks',
      ]);
      // The catalogue lists each section's layers together, in group order.
      expect(
        [for (final l in kInsightsMapLayers) l.group.index],
        [
          ...List.filled(14, 0),
          ...List.filled(4, 1),
          ...List.filled(3, 2),
          ...List.filled(5, 3),
        ],
      );
    });

    test('draws areas under lines, lines under points, the fewest points '
        'on top', () {
      expect(
        [
          for (final l in enabledLayersInDrawOrder({
            for (final l in kInsightsMapLayers) l.id,
          }))
            l.id,
        ],
        [
          'density',
          'photoDensity',
          'coverage',
          'grid',
          'journey',
          'trips',
          'gpsTracks',
          // Drawn around the bubble of a site, so under it.
          'seasons',
          'buddies',
          'current',
          'wind',
          // Over all four: a merged mark of theirs takes every tap in its
          // box, which would leave a site not dived beside it untappable.
          'undived',
          'sites',
          // Above the site bubbles: a track anchored at its site has its
          // glyph beside the site, where a large bubble would hide it.
          'routes',
          'planned',
          'diveCentres',
          'sightings',
          'wishList',
          'photos',
          'landmarks',
          'entryExit',
          // Above the site bubbles, rings and all: a chamber beside a site
          // must not be hidden under that site's bubble.
          'chambers',
          'records',
          'findings',
          'incidents',
          // A box over the map, not a mark on it.
          'areaTotals',
        ],
      );
    });

    test('every layer has its own draw order', () {
      final orders = [for (final l in kInsightsMapLayers) l.drawOrder];
      expect(orders.toSet(), hasLength(orders.length));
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
