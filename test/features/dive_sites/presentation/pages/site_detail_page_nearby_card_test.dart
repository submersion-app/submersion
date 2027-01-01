import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/site_detail_sections.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_nearby.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_detail_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/catalogue_site_page_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/catalogue_page/catalogue_nearby_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

/// Issue #5159: a site added from the built-in catalogue keeps the Nearby
/// list its built-in page showed, as a card of the diver's own site page.
void main() {
  const site = DiveSite(
    id: 'rubislaw',
    name: 'Rubislaw',
    location: GeoPoint(57.14, -2.14),
    catalogueId: 'ukho-rubislaw',
  );

  const own = DiveSite(
    id: 'stonehaven',
    name: 'Stonehaven Harbour',
    location: GeoPoint(57.16, -2.14),
  );

  const wreck = CatalogueSite(
    id: 'ukho-gracie',
    name: 'HMS Gracie',
    location: GeoPoint(57.15, -2.14),
    source: 'ukho',
    kind: CatalogueKind.register,
  );

  const somethingNear = CatalogueNearby(
    yours: [NearbyOwnSite(site: own, diveCount: 4, meters: 3100)],
    builtIn: [NearbyRecord(record: wreck, meters: 1600)],
  );

  /// Only the Nearby card, and Notes to show the page is up: the other
  /// cards a site with coordinates shows look up tides, reef and terrain.
  final onlyNearby = [
    for (final s in SiteDetailSectionConfig.defaultSections)
      s.copyWith(
        visible:
            s.id == SiteDetailSectionId.nearby ||
            s.id == SiteDetailSectionId.notes,
      ),
  ];

  late List<String> pushed;
  late int nearbyReads;

  /// When set, the next read waits on it: a reload in flight.
  Completer<CatalogueNearby>? pendingNearby;

  setUp(() {
    pushed = [];
    nearbyReads = 0;
    pendingNearby = null;
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    CatalogueNearby nearby = somethingNear,
    List<SiteDetailSectionConfig>? sections,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 2000);
    addTearDown(tester.view.reset);

    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        AppSettings(siteDetailSections: sections ?? onlyNearby),
      ),
    );
    Widget pushedPage(GoRouterState state) {
      pushed.add(state.uri.path);
      return const Scaffold(body: Text('pushed'));
    }

    final router = GoRouter(
      initialLocation: '/sites/${site.id}',
      routes: [
        GoRoute(
          path: '/sites/catalogue/:id',
          builder: (context, state) => pushedPage(state),
        ),
        GoRoute(
          path: '/sites/:id',
          builder: (context, state) => state.pathParameters['id'] == site.id
              ? const SiteDetailPage(siteId: 'rubislaw')
              : pushedPage(state),
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          siteProvider(site.id).overrideWith((ref) async => site),
          siteLogbookDiveCountProvider(site.id).overrideWith((ref) async => 0),
          siteNearbyProvider(site.id).overrideWith((ref) async {
            nearbyReads++;
            return pendingNearby?.future ?? nearby;
          }),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('lists the diver\'s sites and the built-in sites near it', (
    tester,
  ) async {
    await pumpPage(tester);

    expect(find.byType(CatalogueNearbyCard), findsOneWidget);
    expect(find.text('Nearby'), findsOneWidget);
    expect(find.text('Your sites'), findsOneWidget);
    expect(find.text('Stonehaven Harbour · 4 dives'), findsOneWidget);
    expect(find.text('Built-in sites'), findsOneWidget);
    expect(find.text('HMS Gracie'), findsOneWidget);
  });

  testWidgets('a built-in row opens that site\'s built-in page', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.tap(find.text('HMS Gracie'));
    await tester.pumpAndSettle();

    expect(pushed, ['/sites/catalogue/ukho-gracie']);
  });

  testWidgets('one of the diver\'s rows opens their own site page', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.tap(find.text('Stonehaven Harbour · 4 dives'));
    await tester.pumpAndSettle();

    expect(pushed, ['/sites/stonehaven']);
  });

  testWidgets('with nothing near, the card is not on the page', (tester) async {
    await pumpPage(tester, nearby: CatalogueNearby.empty);

    expect(find.text('Notes'), findsOneWidget);
    expect(find.byType(CatalogueNearbyCard), findsNothing);
    expect(find.text('Nearby'), findsNothing);
  });

  testWidgets('a diver who hid the card neither sees it nor reads it', (
    tester,
  ) async {
    await pumpPage(
      tester,
      sections: [
        for (final s in onlyNearby)
          s.id == SiteDetailSectionId.nearby ? s.copyWith(visible: false) : s,
      ],
    );

    expect(find.text('Notes'), findsOneWidget);
    expect(find.byType(CatalogueNearbyCard), findsNothing);
    expect(nearbyReads, 0);
  });

  // A new position for the site, or any change to the diver's sites,
  // reads again; the card keeps its rows meanwhile, so the cards below it
  // do not jump.
  testWidgets('stays up while it reads again', (tester) async {
    await pumpPage(tester);
    expect(find.text('HMS Gracie'), findsOneWidget);

    pendingNearby = Completer<CatalogueNearby>();
    ProviderScope.containerOf(
      tester.element(find.byType(SiteDetailPage)),
    ).invalidate(siteNearbyProvider(site.id));
    await tester.pump();
    expect(find.text('HMS Gracie'), findsOneWidget);

    pendingNearby!.complete(CatalogueNearby.empty);
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueNearbyCard), findsNothing);
  });
}
