import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/insights/domain/map/map_arrow_records.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_mark.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_arrow_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import 'site_totals_override.dart';

/// Fixtures for the layers drawn around a site (issue #6412).

const kRingHome = LatLng(12.1, -68.28);

SiteMapAggregate ringSite(
  String id, {
  LatLng at = kRingHome,
  int dives = 4,
  String? name,
}) => SiteMapAggregate(
  siteId: id,
  name: name ?? 'Site $id',
  latitude: at.latitude,
  longitude: at.longitude,
  values: SiteMapValues(diveCount: dives, runtimeSeconds: 600),
);

/// Twelve counts from [byMonth], 1 for January.
List<int> ringMonths(Map<int, int> byMonth) => [
  for (var m = 1; m <= 12; m++) byMonth[m] ?? 0,
];

/// The sites on the map and the layers that are on.
List<Object> ringOverrides({
  required List<SiteMapAggregate> sites,
  required Set<String> on,
  Map<String, List<int>>? months,
  MapBuddies? buddies,
  MapArrows? currents,
  MapArrows? winds,
}) => [
  siteTotalsOverride((ref) async => sites),
  enabledInsightsMapLayersProvider.overrideWith((ref) => on),
  if (months != null)
    mapSeasonsProvider.overrideWith(
      (ref) async => MapSeasons(diverId: null, bySite: months),
    ),
  if (buddies != null) mapBuddiesProvider.overrideWith((ref) async => buddies),
  if (currents != null)
    mapCurrentsProvider.overrideWith((ref) async => currents),
  if (winds != null) mapWindsProvider.overrideWith((ref) async => winds),
];

Finder get ringMarks => find.byType(SiteAnchoredMark);

/// What the mark [of] the site (or the only mark) paints, inside to
/// outside.
List<SiteMarkPart> partsOf(WidgetTester tester, [Finder? of]) {
  final paint = find.descendant(
    of: of ?? ringMarks,
    matching: find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SiteMarkPainter,
    ),
  );
  if (paint.evaluate().isEmpty) return const [];
  return (tester.widget<CustomPaint>(paint).painter! as SiteMarkPainter).parts;
}

/// The mark of the site [id].
Finder ringMarkOf(String id) => find.byWidgetPredicate(
  (w) =>
      w is SiteAnchoredMark && w.siteIds.length == 1 && w.siteIds.single == id,
);

/// Pumps [layer]'s card for [selection] in a router that has the pages its
/// buttons open; or [body], for a layer whose buttons are not on a card.
Future<void> pumpRoutedCard(
  WidgetTester tester,
  InsightsMapLayer layer,
  InsightsMapSelection selection, {
  List<Object> overrides = const [],
  WidgetBuilder? body,
}) async {
  tester.view.physicalSize = const Size(900, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: body?.call(context) ?? layer.buildCardFor(context, selection),
        ),
      ),
      GoRoute(path: '/dives', builder: (_, _) => const Text('dive list')),
      GoRoute(
        path: '/sites/:siteId',
        builder: (_, state) =>
            Text('page of ${state.pathParameters['siteId']}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    testAppRouter(
      router: router,
      locale: const Locale('en'),
      overrides: [...await getBaseOverrides(), ...overrides],
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Taps "View dives" on [layer]'s card for [selection], over the real
/// repository, and returns the dives the list was opened on.
Future<List<String>?> openedFromCard(
  WidgetTester tester,
  InsightsMapLayer layer,
  InsightsMapSelection selection, {
  List<Object> overrides = const [],
  WidgetBuilder? body,
}) async {
  await pumpRoutedCard(
    tester,
    layer,
    selection,
    overrides: overrides,
    body: body,
  );
  final container = ProviderScope.containerOf(
    tester.element(find.text('View dives')),
  );
  await tester.tap(find.text('View dives'));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.text('dive list'), findsOneWidget);
  return container.read(diveFilterProvider).diveIds;
}
