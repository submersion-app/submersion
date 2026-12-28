import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_site_catalogue.dart';
import '../../../../helpers/fake_site_catalogue_browse.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../lake_map/presentation/lake_map_fixtures.dart';

/// A built-in record for the browser's tests: a wreck in the United
/// States unless told otherwise.
CatalogueSite browseRecord(
  String id,
  String name, {
  CatalogueKind kind = CatalogueKind.register,
  String? code = 'US',
  String? country = 'United States',
  String? region,
  String? locality,
  String? sea,
  double? maxDepth,
  List<String> typeIds = const [],
  GeoPoint? location,
}) => CatalogueSite(
  id: id,
  name: name,
  location: location,
  kind: kind,
  countryCode: code,
  country: country,
  region: region,
  locality: locality,
  bodyOfWater: sea,
  maxDepth: maxDepth,
  typeIds: typeIds,
  source: 'osm',
);

/// A catalogue whose regions and records wait at [gate] while one is set.
/// A real read takes longer than a frame, which a fake that answers at
/// once hides: the page is built with the read still under way.
class SlowSiteCatalogueBrowse extends FakeSiteCatalogueBrowse {
  SlowSiteCatalogueBrowse([super.sites]);

  Completer<void>? gate;

  @override
  Future<List<CatalogueRegionCount>> regions(
    CatalogueKind kind,
    String country,
  ) async {
    await gate?.future;
    return super.regions(kind, country);
  }

  @override
  Future<List<CatalogueBrowseRecord>> records(
    CatalogueBrowseScope scope, {
    String words = '',
  }) async {
    await gate?.future;
    return super.records(scope, words: words);
  }
}

/// A catalogue whose searches wait at [gate] while one is set.
class SlowSiteCatalogue extends FakeSiteCatalogue {
  SlowSiteCatalogue([super.sites]);

  Completer<void>? gate;

  @override
  Future<List<CatalogueSite>> search(
    String query, {
    GeoPoint? areaFirst,
    double areaRadiusMeters = 50000,
    int limit = 50,
    CatalogueKind? kind,
  }) async {
    await gate?.future;
    return super.search(
      query,
      areaFirst: areaFirst,
      areaRadiusMeters: areaRadiusMeters,
      limit: limit,
      kind: kind,
    );
  }
}

/// The browser as a test pumped it.
class BrowserHarness {
  BrowserHarness(this.router, this.browse, this.catalogue);

  final GoRouter router;
  final FakeSiteCatalogueBrowse browse;
  final FakeSiteCatalogue catalogue;
}

const kBrowserPhone = Size(390, 844);
const kBrowserDesktop = Size(1280, 800);

/// Pumps the browser, pushed over a start page as the app opens it, in a
/// router that also knows the pages its rows lead to.
Future<BrowserHarness> pumpBrowser(
  WidgetTester tester, {
  String location = kSiteCatalogueBrowserPath,
  List<CatalogueSite> records = const [],
  List<DiveSite> mine = const [],
  bool lakesUsable = false,
  // Whether the build has the lake map at all; by default as [lakesUsable].
  // True with [lakesUsable] false is a device that cannot draw it.
  bool? lakesOffered,
  // The lake pack on the device; none unless given.
  LakePackManifest? lakePack,
  // What the lake screens read, for a test that changes the pack while the
  // browser is open; [lakePack] itself when not given.
  Future<LakePackManifest?> Function()? lakeScreen,
  // The lake providers' overrides, for a test that needs the real ones to
  // run; the fixtures' own for [lakePack] when not given.
  List<Override>? lakeOverridesWith,
  bool importing = false,
  // The catalogue the browser reads, for a test that needs one of its own
  // (a read that takes its time); a fake holding [records] when not given.
  FakeSiteCatalogueBrowse? browseWith,
  // The same for what a search of the whole catalogue reads.
  FakeSiteCatalogue? catalogueWith,
  Size size = kBrowserPhone,
  Locale locale = const Locale('en'),
  AppSettings? settings,
  List<Override> overrides = const [],
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final browse = browseWith ?? FakeSiteCatalogueBrowse(records);
  final catalogue = catalogueWith ?? FakeSiteCatalogue(records);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('start page')),
      ),
      GoRoute(
        path: kSiteCatalogueBrowserPath,
        builder: (_, state) => SiteCatalogueBrowserPage(
          key: ValueKey(state.uri.toString()),
          address: SiteCatalogueAddress.fromUri(state.uri),
        ),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, state) => Scaffold(
              body: Text('built-in page ${state.pathParameters['id']}'),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/sites/lakes/:id',
        builder: (_, state) =>
            Scaffold(body: Text('lake map ${state.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/sites/:id',
        builder: (_, state) =>
            Scaffold(body: Text('own site ${state.pathParameters['id']}')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await getBaseOverrides(
          settingsNotifier: settings == null
              ? null
              : MockSettingsNotifier(settings),
          // The coverage this device already knows.
          lakePack: lakePack,
        ),
        siteCatalogueBrowseProvider.overrideWithValue(browse),
        siteCatalogueProvider.overrideWithValue(catalogue),
        siteCatalogueImportingProvider.overrideWith((ref) => importing),
        lakeMapUsableProvider.overrideWithValue(lakesUsable),
        lakeMapOfferedProvider.overrideWithValue(lakesOffered ?? lakesUsable),
        ...?lakeOverridesWith,
        if (lakeOverridesWith == null)
          ...lakeListOverrides(lakePack, screen: lakeScreen),
        sitesWithCountsProvider.overrideWith(
          (ref) async => [
            for (final site in mine)
              SiteWithDiveCount(site: site, diveCount: 0),
          ],
        ),
        ...overrides,
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  router.push(location);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // A spinner never settles: long enough for the page to come in.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return BrowserHarness(router, browse, catalogue);
}

/// The browser pages in the tree, the one on screen last.
List<SiteCatalogueBrowserPage> browserPages(WidgetTester tester) => tester
    .widgetList<SiteCatalogueBrowserPage>(
      find.byType(SiteCatalogueBrowserPage, skipOffstage: false),
    )
    .toList();

/// The address of the browser page on screen.
SiteCatalogueAddress shownAddress(WidgetTester tester) => tester
    .widget<SiteCatalogueBrowserPage>(find.byType(SiteCatalogueBrowserPage))
    .address;
