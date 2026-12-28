import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_page.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/lake_map/presentation/pages/lake_map_page.dart';

/// Finds a [GoRoute] by name in a route tree recursively.
GoRoute? _named(List<RouteBase> routes, String name) {
  for (final route in routes) {
    if (route is GoRoute && route.name == name) return route;
    final found = _named(route.routes, name);
    if (found != null) return found;
  }
  return null;
}

void main() {
  late ProviderContainer container;
  late GoRouter router;

  setUp(() {
    container = ProviderContainer(
      overrides: [hasAnyDiversProvider.overrideWith((ref) async => true)],
    );
    router = container.read(appRouterProvider);
  });

  tearDown(() => container.dispose());

  GoRouterState stateAt(String location, {required String fullPath}) =>
      GoRouterState(
        router.configuration,
        uri: Uri.parse(location),
        matchedLocation: Uri.parse(location).path,
        fullPath: fullPath,
        pathParameters: const {},
        pageKey: ValueKey(location),
      );

  Future<BuildContext> aContext(WidgetTester tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return captured;
  }

  /// The named routes [location] matches, outermost first.
  List<String?> namesOf(String location) {
    final names = <String?>[];
    void visit(List<RouteMatchBase> matches) {
      for (final match in matches) {
        if (match.route case GoRoute(:final name?)) names.add(name);
        if (match is ShellRouteMatch) visit(match.matches);
      }
    }

    visit(router.configuration.findMatch(Uri.parse(location)).matches);
    return names;
  }

  test('the browser is matched before a site id, which "catalogue" would '
      'otherwise be read as', () {
    expect(namesOf('/sites/catalogue').last, 'siteCatalogue');
    expect(
      namesOf('/sites/catalogue?section=wrecks&country=US').last,
      'siteCatalogue',
    );
  });

  test('a built-in record\'s page sits on the browser', () {
    expect(namesOf('/sites/catalogue/osm_node_1'), [
      'sites',
      'siteCatalogue',
      'catalogueSite',
    ]);
  });

  testWidgets('the browser opens on what its address names', (tester) async {
    final context = await aContext(tester);
    const location = '/sites/catalogue?section=wrecks&country=US&q=reef';

    final page =
        _named(router.configuration.routes, 'siteCatalogue')!.builder!(
              context,
              stateAt(location, fullPath: '/sites/catalogue'),
            )
            as SiteCatalogueBrowserPage;

    expect(
      page.address,
      const SiteCatalogueAddress(
        section: CatalogueSection.wrecks,
        country: 'US',
        words: 'reef',
      ),
    );
  });

  testWidgets('the old Import page address opens the browser on its search', (
    tester,
  ) async {
    final context = await aContext(tester);
    final route = _named(router.configuration.routes, 'importSite')!;
    // As the Sites search row used to write it.
    final handedOver = Uri(
      path: '/sites/import',
      queryParameters: {'q': 'blue hole'},
    ).toString();

    expect(
      route.redirect!(context, stateAt(handedOver, fullPath: '/sites/import')),
      '/sites/catalogue?q=blue+hole',
    );
    expect(
      route.redirect!(
        context,
        stateAt('/sites/import', fullPath: '/sites/import'),
      ),
      '/sites/catalogue',
    );
  });

  testWidgets('the old lake list address opens the browser\'s lakes', (
    tester,
  ) async {
    final context = await aContext(tester);
    final route = _named(router.configuration.routes, 'lakeList')!;

    expect(
      route.redirect!(
        context,
        stateAt('/sites/lakes', fullPath: '/sites/lakes'),
      ),
      '/sites/catalogue?section=lakes',
    );
  });

  test('a lake\'s own map is not under the lake list address, whose '
      'redirect would otherwise send it to the browser too', () {
    expect(namesOf('/sites/lakes/ch-rotsee'), ['sites', 'lakeMap']);
    expect(
      router.configuration
          .findMatch(Uri.parse('/sites/lakes/ch-rotsee'))
          .pathParameters['waterId'],
      'ch-rotsee',
    );
  });

  testWidgets('a lake\'s address builds its map, focused on the site the '
      'address names', (tester) async {
    final context = await aContext(tester);
    final route = _named(router.configuration.routes, 'lakeMap')!;
    const location = '/sites/lakes/ch-rotsee?site=s1';
    final state = GoRouterState(
      router.configuration,
      uri: Uri.parse(location),
      matchedLocation: '/sites/lakes/ch-rotsee',
      fullPath: '/sites/lakes/:waterId',
      pathParameters: const {'waterId': 'ch-rotsee'},
      pageKey: const ValueKey(location),
    );

    // A build with the lake map: no redirect away from it.
    expect(route.redirect!(context, state), isNull);
    final page = route.builder!(context, state) as LakeMapPage;
    expect(page.waterId, 'ch-rotsee');
    expect(page.focusSiteId, 's1');
  });

  test('the lake list address and a lake\'s map come before a site id', () {
    final sites = _named(router.configuration.routes, 'sites')!;
    final children = [
      for (final route in sites.routes.whereType<GoRoute>()) route.name,
    ];
    final siteDetail = children.indexOf('siteDetail');

    for (final name in ['siteCatalogue', 'importSite', 'lakeList', 'lakeMap']) {
      expect(children.indexOf(name), isNonNegative, reason: name);
      expect(children.indexOf(name), lessThan(siteDetail), reason: name);
    }
  });
}
