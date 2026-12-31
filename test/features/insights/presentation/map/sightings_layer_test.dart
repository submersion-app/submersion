import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/sightings_layer.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';

void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = SightingsLayer();
  const saltPier = LatLng(12.08, -68.28);
  const karpata = LatLng(12.22, -68.35);

  MapSpeciesCount species(String id, String name, int n) =>
      MapSpeciesCount(speciesId: id, name: name, sightings: n);

  MapSightingSite site(
    String id,
    LatLng at, {
    required int sightings,
    int dives = 1,
    List<MapSpeciesCount> top = const [],
    int? speciesCount,
    int groupCount = 0,
    String? name,
  }) => MapSightingSite(
    siteId: id,
    name: name ?? 'Site $id',
    position: at,
    sightings: sightings,
    dives: dives,
    top: top,
    speciesCount: speciesCount ?? top.length,
    groupCount: groupCount,
  );

  final sighted = [
    species('turtle', 'Hawksbill Turtle', 12),
    species('tarpon', 'Tarpon', 4),
  ];

  /// All-species data, and what the layer gets for each picked species.
  List<Object> data(
    List<MapSightingSite> all, {
    Map<String, List<MapSightingSite>> bySpecies = const {},
    List<MapSpeciesCount>? picker,
    int unplaced = 0,
  }) => [
    mapSightedSpeciesProvider.overrideWith((ref) async => picker ?? sighted),
    mapSightingsProvider.overrideWith((ref) async {
      final speciesId = await ref.watch(mapSightingsSpeciesProvider.future);
      return MapSightings(
        speciesId == null ? all : bySpecies[speciesId] ?? const [],
        unplaced,
      );
    }),
  ];

  MapMark mark(WidgetTester tester, String id) =>
      tester.widget<MapMark>(find.byKey(ValueKey('sightings_mark_$id')));

  testWidgets('a diamond per site, larger where more was sighted', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        site('a', saltPier, sightings: 40),
        site('b', karpata, sightings: 2),
      ]),
      center: const LatLng(12.15, -68.3),
      zoom: 10,
    );
    expect(mark(tester, 'a').shape, MapMarkShape.diamond);
    expect(mark(tester, 'a').size, kSightingMaxSize);
    expect(mark(tester, 'b').size, kSightingMinSize);
  });

  testWidgets('picking a species redraws for it and the legend names it', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data(
        [site('a', saltPier, sightings: 40), site('b', karpata, sightings: 2)],
        bySpecies: {
          'turtle': [site('a', saltPier, sightings: 12)],
        },
      ),
      center: const LatLng(12.15, -68.3),
      zoom: 10,
    );
    expect(find.byKey(const ValueKey('sightings_mark_b')), findsOneWidget);

    container.read(mapSightingsSpeciesChoiceProvider.notifier).state = 'turtle';
    await settleMap(tester);

    expect(find.byKey(const ValueKey('sightings_mark_a')), findsOneWidget);
    expect(find.byKey(const ValueKey('sightings_mark_b')), findsNothing);
    expect(find.text('Species: Hawksbill Turtle'), findsOneWidget);
  });

  testWidgets('the Species row offers All species and each sighted species', (
    tester,
  ) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([site('a', saltPier, sightings: 40)]),
    );
    expect(find.text('Species'), findsOneWidget);
    final menu = tester.widget<DropdownMenu<String>>(
      find.byKey(const ValueKey('insights_map_sightings_species')),
    );
    expect(
      [for (final e in menu.dropdownMenuEntries) (e.value, e.label)],
      [
        (kAllSpeciesChoice, 'All species'),
        ('turtle', 'Hawksbill Turtle'),
        ('tarpon', 'Tarpon'),
      ],
    );
    expect(menu.enableFilter, isTrue);
    // All species shows as picked, not as an empty field.
    expect(menu.initialSelection, kAllSpeciesChoice);
    expect(find.text('All species'), findsWidgets);
  });

  testWidgets('a picked species that leaves scope falls back to all', (
    tester,
  ) async {
    // The picker no longer lists the turtle: the filter removed it.
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...data(
          [site('b', karpata, sightings: 2)],
          bySpecies: {'turtle': const []},
          picker: [species('tarpon', 'Tarpon', 4)],
        ),
        mapSightingsSpeciesChoiceProvider.overrideWith((ref) => 'turtle'),
      ],
      center: karpata,
      zoom: 10,
    );
    expect(await container.read(mapSightingsSpeciesProvider.future), isNull);
    expect(find.byKey(const ValueKey('sightings_mark_b')), findsOneWidget);
    expect(find.textContaining('Hawksbill'), findsNothing);
    final menu = tester.widget<DropdownMenu<String>>(
      find.byKey(const ValueKey('insights_map_sightings_species')),
    );
    expect(menu.initialSelection, kAllSpeciesChoice);
  });

  testWidgets('the card lists the top five and counts the rest', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        site(
          'a',
          saltPier,
          name: 'Salt Pier',
          sightings: 31,
          dives: 9,
          speciesCount: 8,
          top: [
            species('turtle', 'Hawksbill Turtle', 9),
            species('tarpon', 'Tarpon', 7),
            species('eel', 'Spotted Moray', 6),
            species('frog', 'Longlure Frogfish', 5),
            species('ray', 'Southern Stingray', 2),
          ],
        ),
      ]),
      center: saltPier,
      zoom: 10,
    );
    await tester.tap(find.byKey(const ValueKey('sightings_mark_a')));
    await settleMap(tester);

    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kSightingsLayerId, 'a'),
    );
    final card = find.byType(MapRecordCard);
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Salt Pier')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('31 sightings')),
      findsOneWidget,
    );
    expect(find.text('Hawksbill Turtle'), findsOneWidget);
    expect(find.text('Southern Stingray'), findsOneWidget);
    expect(find.text('and 3 more'), findsOneWidget);
    expect(find.text('View dives'), findsOneWidget);
    expect(find.text('Open site'), findsOneWidget);
  });

  testWidgets('the rest on the card includes the groups not listed', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        site(
          'a',
          saltPier,
          sightings: 9,
          speciesCount: 5,
          groupCount: 2,
          top: [for (var i = 0; i < 5; i++) species('s$i', 'Fish $i', 1)],
        ),
      ]),
      center: saltPier,
      zoom: 10,
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kSightingsLayerId, 'a');
    await settleMap(tester);
    expect(find.text('and 2 more'), findsOneWidget);
  });

  testWidgets('with one species the card says how many dives saw it', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...data(
          const [],
          bySpecies: {
            'turtle': [
              site(
                'a',
                saltPier,
                sightings: 4,
                dives: 4,
                top: [species('turtle', 'Hawksbill Turtle', 4)],
              ),
            ],
          },
        ),
        mapSightingsSpeciesChoiceProvider.overrideWith((ref) => 'turtle'),
      ],
      center: saltPier,
      zoom: 10,
    );
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kSightingsLayerId, 'a');
    await settleMap(tester);
    expect(
      find.textContaining('Hawksbill Turtle \u2022 Seen on 4 dives'),
      findsOneWidget,
    );
  });

  testWidgets('the legend shows the size range and counts unplaced '
      'sightings only above zero', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data([
        site('a', saltPier, sightings: 40),
        site('b', karpata, sightings: 2),
      ]),
    );
    expect(find.text('Species sightings'), findsOneWidget);
    expect(find.text('2 sightings'), findsOneWidget);
    expect(find.text('40 sightings'), findsOneWidget);
    expect(find.textContaining('on the map'), findsNothing);

    await pumpMapLayer(
      tester,
      layer,
      overrides: data([site('a', saltPier, sightings: 1)], unplaced: 6),
    );
    expect(find.text("6 sightings aren't on the map"), findsOneWidget);
  });

  testWidgets('with no sightings the legend says none and there is no '
      'picker', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: data(const [], picker: const []),
    );
    expect(find.text('None in this view'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('insights_map_sightings_species')),
      findsNothing,
    );
  });

  testWidgets('Retry reloads the species list a picked species is checked '
      'against', (tester) async {
    var reads = 0;
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        mapSightingsSpeciesChoiceProvider.overrideWith((ref) => 'turtle'),
        mapSightedSpeciesProvider.overrideWith((ref) async {
          reads++;
          if (reads == 1) throw StateError('unreadable');
          return sighted;
        }),
      ],
    );
    expect(find.text("Couldn't load this layer"), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await settleMap(tester);
    expect(reads, 2);
    expect(find.text("Couldn't load this layer"), findsNothing);
  });
}
