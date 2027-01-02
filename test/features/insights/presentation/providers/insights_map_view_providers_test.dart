import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/data/repositories/insights_map_view_repository.dart';
import 'package:submersion/features/insights/domain/map/map_grid.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_grid_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_view_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_diver_guard_cases.dart';

/// Saved views of the Insights map (issue #6431): the setup they hold and
/// which one the map is on.
void main() {
  final spring = MapTimeRange(
    DateTime.utc(2019, 3, 1),
    DateTime.utc(2019, 5, 31),
  );

  group('the setup', () {
    setUp(setUpTestDatabase);
    tearDown(tearDownTestDatabase);

    Future<(ProviderContainer, void Function(MapViewSetup))> pump(
      WidgetTester tester,
    ) async {
      late WidgetRef held;
      await tester.pumpWidget(
        testApp(
          overrides: [
            ...await getBaseOverrides(),
            mapDiveDaysReadProvider.overrideWith(
              (ref, diver) => [MapDiveDay(DateTime.utc(2023), 1)],
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              held = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return (
        ProviderScope.containerOf(tester.element(find.byType(SizedBox).last)),
        (setup) => applyMapViewSetup(held, setup),
      );
    }

    testWidgets('opens as the default, and follows a layer, an option and '
        'the range asked for', (tester) async {
      final (c, _) = await pump(tester);
      MapViewSetup now() => c.read(currentMapViewSetupProvider);
      expect(now(), defaultMapViewSetup());
      expect(now().layers, {'sites'});
      c.read(enabledInsightsMapLayersProvider.notifier).state = {'grid'};
      c.read(mapGridShowProvider.notifier).state = MapGridShow.time;
      c.read(insightsMapTimeRangeProvider.notifier).state = spring;
      expect(now().layers, {'grid'});
      expect(now().options['grid'], {'show': 'time'});
      expect(now().time, spring);
    });

    testWidgets('applied, it sets its layers and options and puts all others '
        'back to their start', (tester) async {
      final (c, apply) = await pump(tester);
      c.read(enabledInsightsMapLayersProvider.notifier).state = {
        'sites',
        'photos',
      };
      c.read(mapChamberRingsProvider.notifier).state = false;
      c.read(siteMapSizeByProvider.notifier).state = SiteMapSizeBy.time;
      c.read(selectedMapItemProvider.notifier).state =
          const InsightsMapSelection('sites', 'a');
      apply(
        MapViewSetup(
          layers: const {'grid', 'hologram'},
          options: const {
            'grid': {'show': 'sites', 'glow': 3},
            'hologram': {'x': 1},
          },
          time: spring,
        ),
      );
      expect(c.read(enabledInsightsMapLayersProvider), {'grid'});
      expect(c.read(mapGridShowProvider), MapGridShow.sites);
      expect(c.read(mapChamberRingsProvider), isTrue);
      expect(c.read(siteMapSizeByProvider), SiteMapSizeBy.dives);
      expect(c.read(selectedMapItemProvider), isNull);
      // The range is not on this log: it shows all time, and stays asked
      // for, so the view still reads as itself.
      expect(c.read(insightsMapTimeRangeProvider), spring);
      await tester.pump();
      expect(c.read(mapShownTimeRangeProvider), isNull);
    });

    testWidgets('applied, it leaves the Insights filter alone', (tester) async {
      final (c, apply) = await pump(tester);
      const filter = DiveFilterState(minDepth: 20);
      c.read(insightsFilterProvider.notifier).state = filter;
      apply(defaultMapViewSetup());
      expect(c.read(insightsFilterProvider), filter);
    });

    testWidgets('reads as itself once applied, whichever build wrote it', (
      tester,
    ) async {
      final (c, apply) = await pump(tester);
      const older = MapViewSetup(layers: {'grid'}, options: {});
      apply(older);
      expect(c.read(currentMapViewSetupProvider), normalizeMapViewSetup(older));
    });
  });

  group('the views', () {
    late MapTestSeed seed;
    late InsightsMapViewRepository repository;
    setUp(() async {
      seed = MapTestSeed(await setUpTestDatabase());
      repository = InsightsMapViewRepository();
    });
    tearDown(tearDownTestDatabase);

    Future<String> save(
      String diver,
      String name,
      MapViewSetup setup, {
      MapViewCamera? camera,
    }) => repository.create(
      diverId: diver,
      name: name,
      config: encodeMapViewConfig(setup, camera),
    );
    MapViewSetup only(String layer) =>
        normalizeMapViewSetup(MapViewSetup(layers: {layer}, options: const {}));
    String names(ProviderContainer c) =>
        [for (final v in c.read(insightsMapViewsProvider)) v.name].join(',');
    String active(ProviderContainer c) =>
        switch (c.read(activeMapViewProvider)) {
          ActiveMapViewDefault() => '(default)',
          ActiveMapViewCustom() => '(custom)',
          ActiveMapViewSaved(:final view) => view.name,
        };

    Future<ProviderContainer> container(String diver) async {
      final c = await ringContainer(diver);
      addTearDown(c.listen(activeMapViewProvider, (_, _) {}).close);
      return c;
    }

    test('are the active diver\'s, and none of the last diver\'s after a '
        'switch', () async {
      final a = await seed.diver(name: 'A');
      final b = await seed.diver(name: 'B');
      await save(a, 'Mine', only('grid'));
      await save(b, 'Theirs', only('grid'));
      final c = await container(a);
      expect(await settleTo(() => names(c), 'Mine'), 'Mine');
      final seen = <String>{};
      c.listen(insightsMapViewsProvider, (_, next) {
        seen.add([for (final v in next) v.name].join(','));
      });
      await c.read(currentDiverIdProvider.notifier).setCurrentDiver(b);
      expect(names(c), isEmpty);
      expect(await settleTo(() => names(c), 'Theirs'), 'Theirs');
      expect(seen, isNot(contains('Mine')));
    });

    test('a failed read shows none', () async {
      final a = await seed.diver(name: 'A');
      final c = await ringContainer(a, [
        insightsMapViewsReadProvider.overrideWith(
          (ref, diver) async => throw StateError('unreadable'),
        ),
      ]);
      expect(names(c), isEmpty);
      expect(active(c), '(default)');
    });

    test('one this build cannot read is not listed, and not deleted', () async {
      final a = await seed.diver();
      await save(a, 'Good', only('grid'));
      await repository.create(diverId: a, name: 'Bad', config: '[]');
      final c = await container(a);
      expect(await settleTo(() => names(c), 'Good'), 'Good');
      expect(await repository.getAll(a), hasLength(2));
    });

    test('the map is on the view whose setup it has, whatever it looks '
        'at', () async {
      final a = await seed.diver();
      await save(a, 'Cells', only('grid'));
      final c = await container(a);
      await settleTo(() => names(c), 'Cells');
      expect(active(c), '(default)');
      final layers = c.read(enabledInsightsMapLayersProvider.notifier);
      layers.state = {'grid'};
      expect(active(c), 'Cells');
      c.read(mapGridShowProvider.notifier).state = MapGridShow.time;
      expect(active(c), '(custom)');
      c.read(mapGridShowProvider.notifier).state = MapGridShow.dives;
      expect(active(c), 'Cells');
    });

    test('the map is on the default again once everything is put '
        'back', () async {
      final c = await container(await seed.diver());
      expect(active(c), '(default)');
      final layers = c.read(enabledInsightsMapLayersProvider.notifier);
      final color = c.read(siteMapColorByProvider.notifier);
      layers.state = {'grid', 'sites'};
      color.state = const SiteMapColorCompare();
      c.read(insightsMapTimeRangeProvider.notifier).state = spring;
      expect(active(c), '(custom)');
      layers.state = {'sites'};
      color.state = const SiteMapColorNone();
      c.read(insightsMapTimeRangeProvider.notifier).state = null;
      expect(active(c), '(default)');
    });

    test('of two views that differ only in where they look, it is on the '
        'one picked', () async {
      final a = await seed.diver();
      MapViewCamera at(double lat) =>
          MapViewCamera(latitude: lat, longitude: 0, zoom: 5, rotation: 0);
      final bonaire = await save(a, 'Bonaire', only('sites'), camera: at(12));
      final egypt = await save(a, 'Egypt', only('sites'), camera: at(27));
      final c = await container(a);
      await settleTo(() => names(c), 'Bonaire,Egypt');
      // Both are the opening setup, each somewhere of its own.
      expect(active(c), '(default)');
      final last = c.read(lastMapViewIdProvider.notifier);
      last.state = egypt;
      expect(active(c), 'Egypt');
      last.state = bonaire;
      expect(active(c), 'Bonaire');
      c.read(enabledInsightsMapLayersProvider.notifier).state = {'grid'};
      expect(active(c), '(custom)');
    });
  });
}
