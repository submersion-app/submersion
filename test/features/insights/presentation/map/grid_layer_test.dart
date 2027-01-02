import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/features/insights/domain/map/map_grid.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/grid_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/grid_layer_parts.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_grid_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import '../../data/repositories/map_test_seed.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';
import 'site_totals_override.dart';

/// The Insights map's Grid layer (issue #6431).
void main() {
  late AppDatabase db;
  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = GridLayer();
  const home = LatLng(12.1, -68.28);

  SiteMapAggregate site(
    String id,
    LatLng at, {
    int dives = 1,
    int hours = 0,
    String? name,
  }) => SiteMapAggregate(
    siteId: id,
    name: name ?? 'Site $id',
    latitude: at.latitude,
    longitude: at.longitude,
    values: SiteMapValues(diveCount: dives, runtimeSeconds: hours * 3600),
  );

  /// Two sites a stone's throw apart, and one across the bay.
  final sites = [
    site('a', home, dives: 12000, hours: 30),
    site('b', const LatLng(12.1005, -68.2805), dives: 400, hours: 10),
    site('c', const LatLng(12.2, -68.2), dives: 3, hours: 2),
  ];

  final cells = find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('insights_map_grid_cell'),
  );
  Finder cellAt(LatLng at, double zoom) => find.byKey(
    ValueKey(
      'insights_map_grid_cell_${gridCellId(gridCellOf(at.latitude, at.longitude, gridLevelForZoom(zoom)))}',
    ),
  );
  Finder inCard(String text) => find.descendant(
    of: find.byType(MapRecordCard),
    matching: find.text(text),
  );
  Color fill(WidgetTester tester, Finder cell) =>
      (tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: cell,
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration)
          .color!;
  Color shade(int i, int classes) => MapDataColors.sequentialAt(
    i,
    classes,
  ).withValues(alpha: kMapGridFillOpacity);

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    List<SiteMapAggregate>? at,
    List<SiteMapAggregate>? track,
    List<Object> extra = const [],
    double zoom = 11,
    LatLng center = home,
    double? textScale,
    Size size = const Size(900, 900),
  }) => pumpMapLayer(
    tester,
    layer,
    zoom: zoom,
    center: center,
    textScale: textScale,
    size: size,
    overrides: [
      siteTotalsOverride(
        (ref) => at ?? sites,
        track: track == null ? null : (ref) => track,
      ),
      ...extra,
    ],
  );

  testWidgets('a cell holds the dives of the sites inside it, in short '
      'form, and the cells follow the zoom', (tester) async {
    await pump(tester);
    expect(cells, findsNWidgets(2));
    expect(find.descendant(of: cells, matching: find.text('12K')), findsOne);
    expect(find.descendant(of: cells, matching: find.text('3')), findsOne);
    final side = tester.getSize(cells.first).width;
    expect(side, inInclusiveRange(62, 128));

    await moveMap(tester, zoom: 6);
    expect(cells, findsOneWidget);
    await moveMap(tester, zoom: 18, center: home);
    expect(cells, findsNWidgets(2));
  });

  testWidgets('panning keeps a cell on its stretch of sea', (tester) async {
    await pump(tester);
    final cell = cellAt(home, 11);
    final before = tester.getTopLeft(cell);
    final controller = MapController.of(
      tester.element(find.byType(MobileLayerTransformer).first),
    );
    final camera = controller.camera;
    controller.move(camera.center, camera.zoom, offset: const Offset(40, 25));
    await settleMap(tester);
    expect(tester.getTopLeft(cell) - before, const Offset(40, 25));
  });

  testWidgets('Show switches the figures to time and to sites', (tester) async {
    final c = await pump(tester);
    c.read(mapGridShowProvider.notifier).state = MapGridShow.time;
    await settleMap(tester);
    expect(find.descendant(of: cells, matching: find.text('40 h')), findsOne);
    c.read(mapGridShowProvider.notifier).state = MapGridShow.sites;
    await settleMap(tester);
    expect(find.descendant(of: cells, matching: find.text('2')), findsOne);
    expect(find.descendant(of: cells, matching: find.text('1')), findsOne);
  });

  testWidgets('a figure too wide for its cell is left out, and the cell '
      'still says it', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, textScale: 3);
    expect(
      find.descendant(of: cells, matching: find.text('12K')),
      findsNothing,
    );
    expect(find.bySemanticsLabel('Grid, 12400 dives, 2 sites'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('while the time range is narrowed a cell is shaded against the '
      'whole track, and the legend stays', (tester) async {
    final far = [for (var i = 0; i < 5; i++) LatLng(12.1, -68.5 + i * 0.1)];
    final track = [
      for (final (i, at) in far.indexed) site('s$i', at, dives: (i + 1) * 10),
    ];
    final c = await pump(
      tester,
      at: [site('s0', far.first, dives: 40)],
      track: track,
      extra: [
        mapDiveDaysReadProvider.overrideWith(
          (ref, diver) => [
            MapDiveDay(DateTime.utc(2019), 1),
            MapDiveDay(DateTime.utc(2021), 1),
          ],
        ),
      ],
    );
    expect(fill(tester, cells), shade(0, 1), reason: 'its own scale');
    c.read(insightsMapTimeRangeProvider.notifier).state = MapTimeRange(
      DateTime.utc(2019),
      DateTime.utc(2019, 12, 31),
    );
    await settleMap(tester);
    // 40 dives are the fourth of the track's five classes.
    expect(fill(tester, cells), shade(3, 5));
    for (final text in ['10\u201319', '40\u201349', '50']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('a tap anywhere in a cell opens its card, and again closes '
      'it', (tester) async {
    final c = await pump(tester);
    final box = tester.getRect(cellAt(home, 11));
    await tester.tapAt(box.topLeft + const Offset(3, 3));
    await settleMap(tester);
    expect(inCard('2 sites'), findsOneWidget);
    expect(inCard('12400 dives \u2022 40h 0m'), findsOneWidget);
    expect(inCard('Open site'), findsNothing);
    await tester.tapAt(box.bottomRight - const Offset(3, 3));
    await settleMap(tester);
    expect(c.read(selectedMapItemProvider), isNull);

    await tester.tap(cellAt(const LatLng(12.2, -68.2), 11));
    await settleMap(tester);
    expect(inCard('Site c'), findsOneWidget);
    expect(inCard('Open site'), findsOneWidget);
  });

  testWidgets('a new level closes the card of a cell that is gone', (
    tester,
  ) async {
    final c = await pump(tester);
    await tester.tap(cellAt(home, 11));
    await settleMap(tester);
    await moveMap(tester, zoom: 11.6);
    expect(find.byType(MapRecordCard), findsOneWidget, reason: 'same level');
    await moveMap(tester, zoom: 12);
    expect(c.read(selectedMapItemProvider), isNull);
  });

  testWidgets('View dives opens every dive in the cell', (tester) async {
    late List<String> ids;
    late List<String> dives;
    await tester.runAsync(() async {
      final seed = MapTestSeed(db);
      ids = [await seed.site(), await seed.site(), await seed.site()];
      dives = [
        await seed.dive(siteId: ids[0]),
        await seed.dive(siteId: ids[1]),
      ];
      await seed.dive(siteId: ids[2]);
    });
    final level = gridLevelForZoom(11);
    expect(
      await openedFromCard(
        tester,
        layer,
        InsightsMapSelection(
          kGridLayerId,
          gridCellId(gridCellOf(home.latitude, home.longitude, level)),
        ),
        overrides: [
          siteTotalsOverride(
            (ref) => [
              site(ids[0], home),
              site(ids[1], home),
              site(ids[2], const LatLng(12.6, -68.9)),
            ],
          ),
        ],
      ),
      unorderedEquals(dives),
    );
  });

  testWidgets('a cell on the far side of the date line is drawn beside the '
      'near one', (tester) async {
    await pump(
      tester,
      at: [
        site('east', const LatLng(-17, 179.9)),
        site('west', const LatLng(-17, -179.9)),
      ],
      center: const LatLng(-17, 179.95),
      zoom: 9,
    );
    expect(cells, findsNWidgets(2));
    final rects = [
      for (final e in cells.evaluate()) tester.getRect(find.byWidget(e.widget)),
    ];
    final map = tester.getRect(find.byType(FlutterMap));
    for (final r in rects) {
      expect(r.overlaps(map), isTrue);
    }
    expect((rects[0].left - rects[1].left).abs(), lessThan(200));
  });

  testWidgets('with no dive on the map the legend and the switch both say '
      'so', (tester) async {
    await pump(tester, at: const []);
    expect(cells, findsNothing);
    expect(find.text('None in this view'), findsNWidgets(2));
  });

  testWidgets('a failed read says so, with a retry', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        siteTotalsOverride((ref) async => throw StateError('unreadable')),
      ],
    );
    expect(find.text("Couldn't load this layer"), findsNWidgets(2));
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('two thousand sites draw at the world and at a coast', (
    tester,
  ) async {
    final many = [
      for (var i = 0; i < 2000; i++)
        site('s$i', LatLng(-60 + i * 0.06, -179 + (i * 7 % 358)), dives: i + 1),
    ];
    await pump(tester, at: many, zoom: 2, center: const LatLng(0, 0));
    expect(tester.takeException(), isNull);
    expect(cells.evaluate().length, lessThan(600));
    await moveMap(tester, zoom: 12, center: const LatLng(12, -60));
    expect(tester.takeException(), isNull);
  });

  testWidgets('it frames the sites it counts', (tester) async {
    expect(
      await readFramePoints(
        tester,
        layer,
        overrides: [
          ...await getBaseOverrides(),
          siteTotalsOverride((ref) => sites),
        ],
      ),
      hasLength(3),
    );
  });
}
