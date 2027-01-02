import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/journey_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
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

  group('the options a saved view keeps', () {
    final options = [
      for (final l in kInsightsMapLayers)
        for (final o in l.savedOptions) (l.id, o),
    ];

    test('start as their providers do, and read back what they write', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      for (final (layer, option) in options) {
        final reason = '$layer.${option.key}';
        if (!_needsDiver.contains(reason)) {
          final json = option.jsonOf(container.read(option.provider));
          expect(json, option.initialJson, reason: reason);
        }
        final again = jsonDecode(jsonEncode(option.initialJson));
        expect(option.normalize(again), option.initialJson, reason: reason);
      }
    });

    test('every value of a choice is read back', () {
      final sites = const SitesLayer().savedOptions;
      final colorBy = sites.singleWhere((o) => o.key == 'colorBy');
      for (final color in [
        const SiteMapColorNone(),
        const SiteMapColorCompare(),
        for (final m in SiteMapMeasure.values) SiteMapColorMeasure(m),
        for (final c in SiteMapCategory.values) SiteMapColorCategory(c),
      ]) {
        expect(colorBy.decode(colorBy.jsonOf(color)), color);
      }
    });

    test('a value this build cannot read is the option\'s start', () {
      for (final (layer, option) in options) {
        for (final bad in [
          const {'x': 1},
          3,
          if (option.initialJson is! String? || option.initialJson != null)
            'noSuchValue',
        ]) {
          expect(
            option.normalize(bad),
            option.initialJson,
            reason: '$layer.${option.key} from $bad',
          );
        }
      }
      final colorBy = const SitesLayer().savedOptions.singleWhere(
        (o) => o.key == 'colorBy',
      );
      for (final bad in ['measure:x', 'category:', 'glow:depth', '']) {
        expect(colorBy.normalize(bad), 'none', reason: bad);
      }
    });

    test('have a key of their own in their layer', () {
      for (final layer in kInsightsMapLayers) {
        final keys = [for (final o in layer.savedOptions) o.key];
        expect(keys.toSet(), hasLength(keys.length), reason: layer.id);
      }
    });

    test('are all there: no choice is made on the map that a view '
        'forgets', () {
      // A new `StateProvider` of the map is either a layer's saved option or
      // listed here with why a view does not keep it.
      const notKept = {
        'enabledInsightsMapLayersProvider': 'kept as the layers that are on',
        'insightsMapTimeRangeProvider': 'kept as the time range',
        'insightsMapTimeStripOpenProvider': 'what is open is not the setup',
        'insightsMapLegendOpenProvider': 'what is open is not the setup',
        'selectedMapItemProvider': 'a card is not the setup',
        'lastMapViewIdProvider': 'the view itself',
        'mapGridLevelProvider': 'reported by the map, not chosen',
        'mapLandmarksZoomedInProvider': 'reported by the map, not chosen',
      };
      final presentation = p.join(
        'lib',
        'features',
        'insights',
        'presentation',
      );
      final sources = [
        for (final dir in ['map', 'providers'])
          for (final f in Directory(
            p.join(presentation, dir),
          ).listSync(recursive: true))
            if (f is File &&
                (dir == 'map' || p.basename(f.path).contains('_map_')))
              f.readAsStringSync(),
      ];
      final declared = {
        for (final s in sources)
          for (final m in RegExp(
            r'^final (\w+) = StateProvider',
            multiLine: true,
          ).allMatches(s))
            m[1]!,
      };
      final saved = {
        for (final s in sources)
          for (final block in RegExp(
            r'get savedOptions => \[(.*?)\n  \];',
            dotAll: true,
          ).allMatches(s))
            for (final m in RegExp(r'\b(\w+Provider)\b').allMatches(block[1]!))
              m[1]!,
      };
      expect(saved, hasLength(options.length));
      expect(declared.difference(saved), notKept.keys.toSet());
    });
  });
}

/// Options that start again with the diver, whose providers need one.
const _needsDiver = {'buddies.buddy', 'sites.compareGroup'};
