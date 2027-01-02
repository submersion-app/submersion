import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_options.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/current_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/planned_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/seasons_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/wind_layer.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/insights/presentation/providers/site_map_measure_providers.dart';

import '../../../../helpers/test_database.dart';
import 'map_layer_harness.dart';
import 'site_anchored_fixtures.dart';

/// The mark the four layers share, with Seasons as the layer under test.
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  const layer = SeasonsLayer();
  const sitesLayer = SitesLayer();
  final july = ringMonths({7: 4});

  Finder inSeasons(Type type) => find.descendant(
    of: find.byKey(const ValueKey('draw_seasons')),
    matching: find.byType(type),
  );

  /// The radius in the middle of the ring around the mark at [mark].
  double ringRadius(WidgetTester tester, Finder mark) {
    final band = tester.widget<SiteAnchoredMark>(mark).bands.seasons!;
    return (band.inner + band.outer) / 2;
  }

  testWidgets('there is one mark per site the Sites layer draws, in its '
      'order', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [
          ringSite('b', at: const LatLng(12.0, -68.4)),
          ringSite('a'),
          // A site the layer has nothing for keeps its place in the merge.
          ringSite('c', at: const LatLng(12.2, -68.1)),
        ],
        on: {'sites', 'seasons'},
        months: {'a': july, 'b': july},
      ),
      alsoDrawn: const [sitesLayer],
    );
    final options = tester
        .widget<MarkerClusterLayer>(inSeasons(MarkerClusterLayer))
        .options;
    final sites = tester
        .widget<MarkerClusterLayer>(
          find.descendant(
            of: find.byKey(const ValueKey('draw_sites')),
            matching: find.byType(MarkerClusterLayer),
          ),
        )
        .options;
    expect(
      [for (final m in options.markers) m.key],
      const [ValueKey('b'), ValueKey('a'), ValueKey('c')],
    );
    expect(
      [for (final m in options.markers) m.point],
      [for (final m in sites.markers) m.point],
    );
    expect(options.maxClusterRadius, sites.maxClusterRadius);
    expect(partsOf(tester, ringMarkOf('a')), hasLength(1));
    expect(partsOf(tester, ringMarkOf('c')), isEmpty);
  });

  testWidgets('a merged ring is centred on its merged bubble', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [
          ringSite('a', dives: 9),
          ringSite('b', at: const LatLng(12.1027, -68.28)),
          ringSite('c', at: const LatLng(12.1, -68.2773)),
          ringSite('d', at: const LatLng(12.16, -68.2)),
        ],
        on: {'sites', 'seasons'},
        months: {'a': july, 'b': july, 'c': july, 'd': july},
      ),
      alsoDrawn: const [sitesLayer],
    );
    Set<(int, int)> centres(Finder finder) => {
      for (final element in finder.evaluate())
        if (tester.getCenter(find.byWidget(element.widget)) case final c)
          (c.dx.round(), c.dy.round()),
    };
    for (final (zoom, marks) in [(6.0, 1), (9.0, 2), (12.0, 2), (16.0, 3)]) {
      await moveMap(tester, zoom: zoom);
      final bubbles = centres(find.byType(SiteBubble));
      expect(bubbles, hasLength(marks), reason: 'zoom $zoom');
      expect(centres(ringMarks), bubbles, reason: 'zoom $zoom');
    }
    // The merged mark adds its sites' months.
    await moveMap(tester, zoom: 12, center: kRingHome);
    final merged = find.byWidgetPredicate(
      (w) => w is SiteAnchoredMark && w.siteIds.length == 3,
    );
    expect(
      (partsOf(tester, merged).single as MonthRingPart).months,
      ringMonths({7: 12}),
    );
  });

  testWidgets('switching a second layer on merges rings and bubbles sooner, '
      'together, and switching it off parts them', (tester) async {
    final container = await pumpMapLayer(
      tester,
      sitesLayer,
      overrides: ringOverrides(
        // About 58 px apart: past the usual distance, within the wider one.
        sites: [
          ringSite('a'),
          ringSite('b', at: const LatLng(12.1, -68.24)),
        ],
        on: {'sites', 'seasons'},
        months: {'a': july, 'b': july},
        currents: const MapArrows(
          diverId: null,
          bySite: {'a': MapArrowTally(none: 1), 'b': MapArrowTally(none: 1)},
        ),
      ),
      alsoDrawn: const [layer, CurrentLayer()],
    );
    Set<(int, int)> centres(Finder finder) => {
      for (final element in finder.evaluate())
        if (tester.getCenter(find.byWidget(element.widget)) case final c)
          (c.dx.round(), c.dy.round()),
    };
    final layers = container.read(enabledInsightsMapLayersProvider.notifier);
    for (final (on, marks) in [
      (const {'sites', 'seasons'}, 2),
      (const {'sites', 'seasons', 'current'}, 1),
      // One layer of arrows: the next site's bubble could cover them.
      (const {'sites', 'current'}, 1),
      (const {'sites'}, 2),
    ]) {
      layers.state = on;
      await settleMap(tester);
      final bubbles = centres(find.byType(SiteBubble));
      expect(bubbles, hasLength(marks), reason: '$on');
      if (on.length > 1) expect(centres(ringMarks), bubbles, reason: '$on');
    }
  });

  testWidgets('sites whose arrows could meet are one mark, and how near that '
      'is follows the size of the bubbles', (tester) async {
    final container = await pumpMapLayer(
      tester,
      sitesLayer,
      overrides: ringOverrides(
        // About 112 px apart, both with the largest bubble: an arrow east
        // from one and west from the other would share the room between.
        sites: [
          ringSite('a'),
          ringSite('b', at: const LatLng(12.1, -68.2031)),
        ],
        on: {'sites', 'seasons', 'current'},
        months: {'a': july, 'b': july},
        currents: const MapArrows(
          diverId: null,
          bySite: {'a': MapArrowTally(none: 1), 'b': MapArrowTally(none: 1)},
        ),
      ),
      alsoDrawn: const [layer, CurrentLayer()],
    );
    expect(find.byType(SiteBubble), findsOneWidget);
    expect(ringMarks, findsOneWidget);

    container.read(siteMapSizeByProvider.notifier).state = SiteMapSizeBy.same;
    await settleMap(tester);
    expect(find.byType(SiteBubble), findsNWidgets(2));
    expect(ringMarks, findsNWidgets(2));
  });

  testWidgets('sites close together across the date line merge like any '
      'others, bubbles and marks alike', (tester) async {
    // About 58 px apart, either side of 180.
    final sites = [
      ringSite('a', at: const LatLng(12.1, 179.98)),
      ringSite('b', at: const LatLng(12.1, -179.98)),
    ];
    const both = MapArrows(
      diverId: null,
      bySite: {'a': MapArrowTally(none: 1), 'b': MapArrowTally(none: 1)},
    );
    for (final (on, marks) in [
      (const {'current', 'wind'}, 1),
      (const {'sites', 'seasons', 'current'}, 1),
      (const {'sites', 'seasons'}, 2),
    ]) {
      (LatLngBounds, double)? framed;
      await pumpMapLayer(
        tester,
        sitesLayer,
        overrides: ringOverrides(
          sites: sites,
          on: on,
          months: {'a': july, 'b': july},
          currents: both,
          winds: both,
        ),
        alsoDrawn: const [layer, CurrentLayer(), WindLayer()],
        center: const LatLng(12.1, 180),
        onFrameAround: (bounds, centre) => framed = (bounds, centre),
      );
      expect(ringMarks, findsNWidgets(marks), reason: '$on');
      final middle = tester.getCenter(find.byType(FlutterMap)).dx;
      final xs = [
        for (final mark in ringMarks.evaluate())
          tester.getCenter(find.byWidget(mark.widget)).dx - middle,
      ]..sort();
      if (marks == 2) {
        expect(xs, [closeTo(-29, 1), closeTo(29, 1)], reason: '$on');
        continue;
      }
      expect(xs, [closeTo(0, 1)], reason: '$on');
      await tester.tap(ringMarks, warnIfMissed: false);
      await settleMap(tester);
      // The narrow way round, not the whole world between them.
      final (bounds, centre) = framed!;
      expect(bounds.east - bounds.west, closeTo(0.04, 1e-6), reason: '$on');
      expect(centre.abs(), closeTo(180, 1e-6), reason: '$on');
    }
  });

  testWidgets('with Sites off the ring draws round a centre dot at the '
      'smallest radius', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a', dives: 200)],
        on: {'seasons'},
        months: {'a': july},
      ),
    );
    final parts = partsOf(tester);
    expect(parts.first, isA<CentreDotPart>());
    expect(parts.last, isA<MonthRingPart>());
    expect(
      tester.widget<SiteAnchoredMark>(ringMarks).bands.bubble,
      kSiteBubbleMinRadius,
    );
    await tester.tapAt(tester.getCenter(ringMarks));
    await settleMap(tester);
    expect(find.text('Site a'), findsOneWidget);
  });

  testWidgets('with Sites on and its sizes or colors failed to load, the ring '
      'draws as with Sites off', (tester) async {
    final error = StateError('no');
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...ringOverrides(
          sites: [ringSite('a', dives: 200)],
          on: {'sites', 'seasons'},
          months: {'a': july},
        ),
        siteMapSitesProvider.overrideWithValue(
          AsyncError(error, StackTrace.empty),
        ),
      ],
      alsoDrawn: const [sitesLayer],
    );
    expect(find.byType(SiteBubble), findsNothing);
    expect(partsOf(tester).first, isA<CentreDotPart>());
    expect(partsOf(tester).last, isA<MonthRingPart>());
    expect(
      tester.widget<SiteAnchoredMark>(ringMarks).bands.bubble,
      kSiteBubbleMinRadius,
    );
  });

  testWidgets('while the Sites paint is still loading nothing is drawn, so no '
      'ring jumps', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: [
        ...ringOverrides(
          sites: [ringSite('a')],
          on: {'sites', 'seasons'},
          months: {'a': july},
        ),
        siteMapSitesProvider.overrideWithValue(const AsyncLoading()),
      ],
    );
    expect(ringMarks, findsNothing);
  });

  testWidgets('at the closest zoom a tap on a merged ring opens its card all '
      'the way round, and one on the bubble or its count spreads the sites', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      sitesLayer,
      overrides: ringOverrides(
        sites: [ringSite('a'), ringSite('b')],
        on: {'sites', 'seasons'},
        months: {'a': july, 'b': july},
      ),
      alsoDrawn: const [layer],
      zoom: kInsightsClusterMaxZoom,
    );
    final bubble = find.byWidgetPredicate(
      (w) => w is SiteBubble && w.siteCount == 2,
    );
    final centre = tester.getCenter(ringMarks);
    final radius = ringRadius(tester, ringMarks);
    final badge = tester.getRect(find.text('2'));
    // Every 15 degrees but where the count is drawn over the ring.
    for (var i = 0; i < 24; i++) {
      final at = centre + Offset.fromDirection(i * math.pi / 12, radius);
      if (badge.inflate(8).contains(at)) continue;
      container.read(selectedMapItemProvider.notifier).state = null;
      await tester.pump();
      await tester.tapAt(at);
      await settleMap(tester);
      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection.group(kSeasonsLayerId, const ['a', 'b']),
        reason: '${i * 15} degrees',
      );
      expect(bubble, findsOneWidget);
    }
    container.read(selectedMapItemProvider.notifier).state = null;
    await tester.pump();
    for (final at in [badge.center, centre]) {
      await tester.tapAt(at);
      await settleMap(tester);
      expect(container.read(selectedMapItemProvider), isNull);
      expect(find.byKey(const ValueKey('site_bubble_a')), findsOneWidget);
      // And back.
      await tester.tapAt(centre);
      await settleMap(tester);
      await settleMap(tester);
      expect(find.byKey(const ValueKey('site_bubble_a')), findsNothing);
    }
  });

  testWidgets('a tap on the ring opens the Seasons card and a tap on the '
      'bubble opens the site', (tester) async {
    final container = await pumpMapLayer(
      tester,
      // Drawn last in the harness, so the bubble answers first as on the
      // page.
      sitesLayer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {'sites', 'seasons'},
        months: {'a': july},
      ),
      alsoDrawn: const [layer],
    );
    final centre = tester.getCenter(ringMarks);
    final radius = ringRadius(tester, ringMarks);
    // All the way round, the diagonals included.
    for (var i = 0; i < 8; i++) {
      container.read(selectedMapItemProvider.notifier).state = null;
      await tester.tapAt(
        centre + Offset.fromDirection(i * math.pi / 4, radius),
      );
      await settleMap(tester);
      expect(
        container.read(selectedMapItemProvider),
        const InsightsMapSelection(kSeasonsLayerId, 'a'),
        reason: '${i * 45} degrees',
      );
    }
    await tester.tapAt(centre);
    await settleMap(tester);
    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kSitesLayerId, 'a'),
    );
  });

  testWidgets('a tap that drifts off the ring opens the card it was pressed '
      'on', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {'sites', 'seasons'},
        months: {'a': july},
      ),
    );
    final finger = await tester.startGesture(
      tester.getCenter(ringMarks) + Offset(ringRadius(tester, ringMarks), 0),
    );
    // Off the ring, and well within what still counts as a tap.
    await finger.moveBy(const Offset(7, 7));
    await finger.up();
    await settleMap(tester);
    expect(
      container.read(selectedMapItemProvider),
      const InsightsMapSelection(kSeasonsLayerId, 'a'),
    );
  });

  testWidgets("a tap in the empty corner of a ring's box reaches the map", (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {'sites', 'seasons'},
        months: {'a': july},
      ),
    );
    final box = tester.getRect(ringMarks);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kSeasonsLayerId, 'a');
    await tester.pump();
    await tester.tapAt(box.topLeft + const Offset(2, 2));
    await settleMap(tester);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('a tap on a merged ring zooms to its sites', (tester) async {
    LatLngBounds? framed;
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [
          ringSite('a'),
          ringSite('b', at: const LatLng(12.101, -68.28)),
        ],
        on: {'seasons'},
        months: {'a': july, 'b': july},
      ),
      onFrame: (bounds) => framed = bounds,
    );
    expect(ringMarks, findsOneWidget);
    await tester.tapAt(
      tester.getCenter(ringMarks) + Offset(ringRadius(tester, ringMarks), 0),
    );
    await settleMap(tester);
    expect(framed?.north, closeTo(12.101, 1e-6));
    expect(framed?.south, closeTo(12.1, 1e-6));
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('at the closest zoom a tap on a merged ring opens one card '
      'for its sites', (tester) async {
    LatLngBounds? framed;
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a'), ringSite('b')],
        on: {'seasons'},
        months: {'a': july, 'b': july},
      ),
      zoom: kInsightsClusterMaxZoom,
      onFrame: (bounds) => framed = bounds,
    );
    final at =
        tester.getCenter(ringMarks) + Offset(ringRadius(tester, ringMarks), 0);
    await tester.tapAt(at);
    await settleMap(tester);
    expect(
      container.read(selectedMapItemProvider),
      InsightsMapSelection.group(kSeasonsLayerId, const ['a', 'b']),
    );
    expect(find.text('2 sites'), findsOneWidget);
    // Nothing is spread: one mark still stands for both.
    expect(ringMarks, findsOneWidget);

    // The card under the map has moved it, so measure again.
    await tester.tapAt(tester.getRect(ringMarks).topLeft + const Offset(2, 2));
    await settleMap(tester);
    expect(container.read(selectedMapItemProvider), isNull);
    expect(framed, isNull);
  });

  testWidgets('a merged mark with nothing drawn leaves its taps to the map', (
    tester,
  ) async {
    LatLngBounds? framed;
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [
          ringSite('a'),
          ringSite('b', at: const LatLng(12.101, -68.28)),
        ],
        on: {'seasons'},
        months: const {},
      ),
      onFrame: (bounds) => framed = bounds,
    );
    expect(ringMarks, findsOneWidget);
    expect(partsOf(tester), isEmpty);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection('planned', 'x');
    await tester.pump();
    await tester.tapAt(tester.getCenter(ringMarks));
    await settleMap(tester);
    expect(framed, isNull);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('panning rebuilds no merged mark', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a'), ringSite('b')],
        on: {'seasons'},
        months: {'a': july, 'b': july},
      ),
    );
    final before = tester.widget(ringMarks);
    await moveMap(tester, zoom: 11, center: const LatLng(12.11, -68.27));
    expect(identical(tester.widget(ringMarks), before), isTrue);
  });

  testWidgets('a mark of a layer placed around the site keeps its tap', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      const PlannedLayer(),
      overrides: [
        ...ringOverrides(
          sites: [ringSite('a', dives: 200)],
          on: {'sites', 'seasons', 'planned'},
          months: {'a': july},
        ),
        mapPlannedSitesProvider.overrideWith(
          (ref) async => MapPlannedSites([
            MapPlannedSite(
              siteId: 'a',
              name: 'Site a',
              position: kRingHome,
              count: 2,
              next: DateTime.utc(2027, 3),
            ),
          ], 0),
        ),
      ],
      alsoDrawn: const [layer, sitesLayer],
    );
    await tester.tap(find.byType(MapMark).first);
    await settleMap(tester);
    expect(container.read(selectedMapItemProvider)?.layerId, 'planned');
  });

  testWidgets('the month ring stays upright on a rotated map', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {'seasons'},
        months: {'a': july},
      ),
    );
    List<Marker> markers() => tester
        .widget<MarkerClusterLayer>(find.byType(MarkerClusterLayer))
        .options
        .markers;
    SiteMarkPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is SiteMarkPainter,
                  ),
                )
                .painter!
            as SiteMarkPainter;
    final before = markers();
    expect(painter().rotation.value, 0);
    MapController.of(
      tester.element(find.byType(MobileLayerTransformer).first),
    ).rotate(90);
    await settleMap(tester);
    expect(painter().rotation.value, closeTo(math.pi / 2, 1e-9));
    expect(identical(markers(), before), isTrue);
  });

  testWidgets('the selected mark is outlined, and a group only as a group', (
    tester,
  ) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {'seasons'},
        months: {'a': july},
      ),
    );
    String? selected() =>
        (tester
                    .widget<CustomPaint>(
                      find.byWidgetPredicate(
                        (w) => w is CustomPaint && w.painter is SiteMarkPainter,
                      ),
                    )
                    .painter!
                as SiteMarkPainter)
            .selectedLayerId;
    expect(selected(), isNull);
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kSeasonsLayerId, 'a');
    await tester.pump();
    expect(selected(), kSeasonsLayerId);
    // The same site's card of another layer outlines nothing here.
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kSitesLayerId, 'a');
    await tester.pump();
    expect(selected(), isNull);
  });

  testWidgets('only the lowest of the four that is on draws', (tester) async {
    final container = await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [ringSite('a')],
        on: {'seasons'},
        months: {'a': july},
      ),
    );
    expect(find.byType(MarkerClusterLayer), findsOneWidget);
    // Seasons drawn while only a higher one of the four is on.
    container.read(enabledInsightsMapLayersProvider.notifier).state = {
      kWindLayerId,
    };
    await settleMap(tester);
    expect(find.byType(MarkerClusterLayer), findsNothing);
  });

  testWidgets('a mark is named to a screen reader by its layers and its '
      'site', (tester) async {
    final handle = tester.ensureSemantics();
    try {
      await pumpMapLayer(
        tester,
        layer,
        overrides: ringOverrides(
          sites: [ringSite('a')],
          on: {'seasons'},
          months: {'a': july},
        ),
      );
      expect(find.bySemanticsLabel('Seasons, Site a'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a screen reader can open the card of every layer at a mark', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      final container = await pumpMapLayer(
        tester,
        layer,
        overrides: ringOverrides(
          sites: [ringSite('a')],
          on: {'seasons', 'current'},
          months: {'a': july},
          currents: const MapArrows(
            diverId: null,
            bySite: {'a': MapArrowTally(none: 1)},
          ),
        ),
        alsoDrawn: const [CurrentLayer()],
      );
      final node = tester.getSemantics(
        find.bySemanticsLabel('Seasons, Current, Site a'),
      );
      for (final (title, id) in [
        ('Seasons', kSeasonsLayerId),
        ('Current', kCurrentLayerId),
      ]) {
        container.read(selectedMapItemProvider.notifier).state = null;
        node.owner!.performAction(
          node.id,
          SemanticsAction.customAction,
          CustomSemanticsAction.getIdentifier(
            CustomSemanticsAction(label: title),
          ),
        );
        await settleMap(tester);
        expect(
          container.read(selectedMapItemProvider),
          InsightsMapSelection(id, 'a'),
        );
      }
    } finally {
      handle.dispose();
    }
  });

  testWidgets('2,000 sites build and merge', (tester) async {
    await pumpMapLayer(
      tester,
      layer,
      overrides: ringOverrides(
        sites: [
          for (var i = 0; i < 2000; i++)
            ringSite(
              's$i',
              at: LatLng(-60 + (i % 120).toDouble(), -179 + (i % 358)),
            ),
        ],
        on: {'sites', 'seasons'},
        months: {for (var i = 0; i < 2000; i++) 's$i': july},
      ),
      alsoDrawn: const [sitesLayer],
      zoom: 3,
    );
    expect(ringMarks, findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
