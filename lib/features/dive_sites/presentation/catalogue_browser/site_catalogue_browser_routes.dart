import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_page.dart';
import 'package:submersion/features/dive_sites/presentation/pages/catalogue_site_page.dart';

/// The glyph of every entry that opens the site catalogue browser.
const IconData kSiteCatalogueIcon = Icons.menu_book_outlined;

/// The site catalogue browser's routes, children of `/sites`. They go
/// before its `:siteId` catch-all, which would otherwise read "catalogue",
/// "import" and "lakes" as a site's id.
///
/// The two redirects keep old addresses working: the Import page and the
/// list of lakes both became part of the browser (issue #6219).
List<RouteBase> siteCatalogueBrowserRoutes() => [
  GoRoute(
    path: 'catalogue',
    name: 'siteCatalogue',
    builder: (context, state) => SiteCatalogueBrowserPage(
      // Keyed by what it shows, so a level pushed over another, or put in
      // its place, starts with its own state.
      key: ValueKey(state.uri.toString()),
      address: SiteCatalogueAddress.fromUri(state.uri),
    ),
    routes: [
      // A built-in catalogue record's own page.
      GoRoute(
        path: ':catalogueId',
        name: 'catalogueSite',
        builder: (context, state) => CatalogueSitePage(
          catalogueId: state.pathParameters['catalogueId']!,
        ),
      ),
    ],
  ),
  GoRoute(
    path: 'import',
    name: 'importSite',
    redirect: (context, state) => SiteCatalogueAddress(
      words: state.uri.queryParameters['q'] ?? '',
    ).location,
  ),
  // No child routes: a redirect here would run for them too, and a lake's
  // own map (`lakes/:waterId`) must not be sent to the browser.
  GoRoute(
    path: 'lakes',
    name: 'lakeList',
    redirect: (context, state) =>
        const SiteCatalogueAddress(section: CatalogueSection.lakes).location,
  ),
];
