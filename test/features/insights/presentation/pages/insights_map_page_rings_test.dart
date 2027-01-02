import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_panel.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_bubble.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/pages/insights_map_page.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';

import '../../../../helpers/fake_hosts.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';
import 'insights_map_page_fixtures.dart';

/// The layers drawn around a site, on the page that hosts them (issue
/// #6412).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    serveFakeHost('tile.openstreetmap.org');
  });
  tearDown(tearDownTestDatabase);

  const four = {...kSiteAnchoredLayerIds};

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<ProviderContainer> pumpPage(
    WidgetTester tester, {
    required Set<String> enabled,
    List<SiteMapAggregate>? sites,
    Size size = const Size(1400, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await mapPageOverrides(sites: sites),
          enabledInsightsMapLayersProvider.overrideWith((ref) => enabled),
        ],
        child: const Scaffold(body: InsightsMapPage(embedded: true)),
      ),
    );
    await settle(tester);
    return ProviderScope.containerOf(
      tester.element(find.byType(InsightsMapPage)),
    );
  }

  Finder marks() => find.byType(SiteAnchoredMark);

  testWidgets('with all four on, one mark carries every band and each band '
      'opens its own card', (tester) async {
    final container = await pumpPage(tester, enabled: {'sites', ...four});
    tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!
        .move(kMapHome, 12);
    await settle(tester);
    expect(marks(), findsOneWidget);
    final bands = tester.widget<SiteAnchoredMark>(marks()).bands;
    double middle(SiteBand band) => (band.inner + band.outer) / 2;
    final down = bands.arrowStart + kSiteArrowLength / 2;
    for (final (offset, id) in [
      (Offset(middle(bands.seasons!), 0), kSeasonsLayerId),
      (Offset(middle(bands.buddies!), 0), kBuddiesLayerId),
      (Offset(kSiteArrowLane, down), kCurrentLayerId),
      (Offset(-kSiteArrowLane, down), kWindLayerId),
    ]) {
      container.read(selectedMapItemProvider.notifier).state = null;
      await settle(tester);
      await tester.tapAt(tester.getCenter(marks()) + offset);
      await settle(tester);
      expect(
        container.read(selectedMapItemProvider),
        InsightsMapSelection(id, 'a'),
      );
      expect(find.byType(MapRecordCard), findsOneWidget, reason: id);
      expect(tester.takeException(), isNull, reason: id);
    }
  });

  testWidgets('tapping merged sites 500 m apart parts them, however many '
      'layers are on', (tester) async {
    for (final on in [
      {'sites', kSeasonsLayerId},
      {'sites', kSeasonsLayerId, kCurrentLayerId},
      {'sites', kCurrentLayerId},
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPage(
        tester,
        enabled: on,
        sites: [
          mapSite('a', kMapHome),
          mapSite('b', const LatLng(12.0845, -68.28)),
        ],
      );
      final controller = tester
          .widget<FlutterMap>(find.byType(FlutterMap))
          .mapController!;
      controller.move(kMapHome, 10);
      await settle(tester);
      expect(find.byType(SiteBubble), findsOneWidget, reason: '$on');
      await tester.tap(find.byType(SiteBubble));
      await settle(tester);
      await settle(tester);
      expect(find.byType(SiteBubble), findsNWidgets(2), reason: '$on');
    }
  });

  testWidgets('tapping sites merged across the date line stays there and '
      'parts them', (tester) async {
    await pumpPage(
      tester,
      enabled: {'sites', kSeasonsLayerId, kCurrentLayerId},
      sites: [
        mapSite('a', const LatLng(-17, 179.98)),
        mapSite('b', const LatLng(-17, -179.98)),
      ],
    );
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    controller.move(const LatLng(-17, 179.9), 10);
    await settle(tester);
    expect(find.byType(SiteBubble), findsOneWidget);
    await tester.tap(find.byType(SiteBubble));
    await settle(tester);
    await settle(tester);
    expect(controller.camera.zoom, greaterThan(10.9));
    expect(controller.camera.center.longitude.abs(), closeTo(180, 0.05));
    expect(controller.camera.center.latitude, closeTo(-17, 0.05));
    expect(find.byType(SiteBubble), findsNWidgets(2));
  });

  testWidgets('on a short map a tap on a tall merged mark still zooms in', (
    tester,
  ) async {
    // A landscape phone with the layers open. At zoom 10 these sit about 75
    // and 115 px from the first: one mark, taller than the room a fit has.
    await pumpPage(
      tester,
      enabled: {'sites', kSeasonsLayerId, kCurrentLayerId},
      size: const Size(800, 360),
      sites: [
        mapSite('a', kMapHome),
        mapSite('b', LatLng(kMapHome.latitude + 0.1005, kMapHome.longitude)),
        mapSite('c', LatLng(kMapHome.latitude + 0.154, kMapHome.longitude)),
      ],
    );
    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    final controller = tester
        .widget<FlutterMap>(find.byType(FlutterMap))
        .mapController!;
    // Centred a little south, which puts the sites clear of the panel.
    controller.move(kMapHome, 10);
    await settle(tester);
    expect(find.byType(SiteBubble), findsOneWidget);
    await tester.tap(find.byType(SiteBubble));
    await settle(tester);
    await settle(tester);
    expect(controller.camera.zoom, closeTo(11, 0.01));
    expect(find.byType(SiteBubble), findsAtLeastNWidgets(2));
  });

  testWidgets("switching the diver shows none of the previous diver's rings, "
      'legends or cards', (tester) async {
    // The fixtures are never re-read, as after a failed read: every raw
    // provider goes on holding the first diver's data.
    final container = await pumpPage(tester, enabled: {'sites', ...four});
    container.read(mapBuddyChoiceProvider.notifier).state = 'kim';
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kBuddiesLayerId, 'a');
    await settle(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);

    await container.read(currentDiverIdProvider.notifier).setCurrentDiver('b');
    await settle(tester);
    expect(find.byType(MapRecordCard), findsNothing);
    expect(container.read(mapBuddyChoiceProvider), isNull);
    expect(find.textContaining('Featherstonehaugh'), findsNothing);
    expect(find.text('January at the top, clockwise'), findsNothing);
    expect(
      find.descendant(
        of: marks(),
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is SiteMarkPainter,
        ),
      ),
      findsNothing,
    );
  });

  testWidgets("a ring's card closes when its layer is switched off", (
    tester,
  ) async {
    final container = await pumpPage(tester, enabled: {'sites', ...four});
    container.read(selectedMapItemProvider.notifier).state =
        const InsightsMapSelection(kSeasonsLayerId, 'a');
    await settle(tester);
    expect(find.byType(MapRecordCard), findsOneWidget);
    container.read(enabledInsightsMapLayersProvider.notifier).state = {
      'sites',
      kBuddiesLayerId,
      kCurrentLayerId,
      kWindLayerId,
    };
    await settle(tester);
    expect(find.byType(MapRecordCard), findsNothing);
    expect(container.read(selectedMapItemProvider), isNull);
  });

  testWidgets('on a phone the cards and the panel rows do not overflow', (
    tester,
  ) async {
    final container = await pumpPage(
      tester,
      enabled: {'sites', ...four},
      size: const Size(360, 780),
    );
    for (final id in kSiteAnchoredLayerIds) {
      container.read(selectedMapItemProvider.notifier).state =
          InsightsMapSelection(id, 'a');
      await settle(tester);
      final card = tester.getRect(find.byType(MapRecordCard));
      expect(card.left, greaterThanOrEqualTo(0), reason: id);
      expect(card.right, lessThanOrEqualTo(360), reason: id);
      expect(tester.takeException(), isNull, reason: id);
    }
    container.read(mapBuddyChoiceProvider.notifier).state = 'kim';
    await tester.tap(find.byTooltip('Show layers'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('insights_map_windNotes')),
      100,
      scrollable: find
          .descendant(
            of: find.byType(InsightsMapPanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.takeException(), isNull);
  });
}
