import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/core/router/view_only_routes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/settings/presentation/widgets/settings_pane_navigator.dart';
import 'package:submersion/shared/widgets/view_only_page.dart';

import '../../helpers/global_test_defaults.dart';

/// Every full path the router declares, with `:params` kept. These are
/// URLs, not file paths.
Set<String> _routerPaths(List<RouteBase> routes, [String parent = '']) {
  final paths = <String>{};
  for (final route in routes) {
    if (route is GoRoute) {
      final full = route.path.startsWith('/')
          ? route.path
          : '$parent/${route.path}';
      paths
        ..add(full)
        ..addAll(_routerPaths(route.routes, full));
    } else if (route is ShellRouteBase) {
      paths.addAll(_routerPaths(route.routes, parent));
    }
  }
  return paths;
}

/// What a view-only browser may open (issue #4165).
void main() {
  setUp(() => ViewOnlyMode.instance.debugActive = true);
  tearDown(applyGlobalTestDefaults);

  group('the tables against the router', () {
    late Set<String> paths;

    setUp(() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      paths = _routerPaths(
        container.read(appRouterProvider).configuration.routes,
      );
    });

    test('every route is decided on: open, or sealed with what is under it', () {
      final undecided = [
        for (final path in paths)
          if (!viewOnlyOpenRoutes.contains(path) &&
              !viewOnlySealedRoutes.any(
                (sealed) => path == sealed || path.startsWith('$sealed/'),
              ))
            path,
      ];
      expect(
        undecided,
        isEmpty,
        reason:
            'Add each to viewOnlySealedRoutes when it can change the logbook, '
            'or to viewOnlyOpenRoutes when it only shows it.',
      );
    });

    test('no entry is in both, and none names a route that is gone', () {
      expect(viewOnlyOpenRoutes.intersection(viewOnlySealedRoutes), isEmpty);
      expect(viewOnlyOpenRoutes.difference(paths), isEmpty);
      expect(viewOnlySealedRoutes.difference(paths), isEmpty);
    });

    test('the page a sealed screen leads to is open', () {
      expect(viewOnlyOpenRoutes, contains(viewOnlyLocation));
    });
  });

  group('a location', () {
    for (final location in [
      '/dives/new',
      '/dives/abc?mode=edit',
      '/dives/abc/edit',
      '/dives/abc/edit-profile',
      '/dives?selected=abc&mode=edit',
      '/dives?mode=new',
      '/sites/merge',
      '/sites/catalogue-review',
      '/equipment/cylinder-configs/new',
      '/equipment/xyz/transmitter/t1',
      '/transfer/import-wizard',
      '/transfer?selected=import',
      '/transmitters/t1/edit',
      '/settings/backup',
      '/settings/change-log/settings',
      '/settings/diver-profile/medical',
      '/settings/shared-libraries/l1/members',
    ]) {
      test('$location is sealed', () {
        expect(viewOnlyRedirect(location), viewOnlyLocation);
      });
    }

    for (final location in [
      '/dashboard',
      '/dives',
      '/dives/abc',
      '/dives/news',
      '/dives?selected=abc',
      '/dives/compare-3d',
      '/sites/catalogue/x1',
      // The catalogue browser only shows the catalogue, and the old Import
      // page's address now leads to it.
      '/sites/catalogue',
      '/sites/catalogue?section=wrecks&country=US',
      '/sites/import?q=blue+hole',
      '/equipment/xyz/passport',
      '/transfer',
      '/transfer?selected=export',
      '/planning/dive-planner/p1',
      // The removed Deco Calculator's addresses, which redirect to the
      // planner (#6135).
      '/planning/deco-calculator',
      '/planning?tool=deco-calculator',
      '/shortcut/deco-calculator',
      '/insights/connections?mode=around&focus=x',
      '/settings',
      '/settings/language',
      '/settings/cloud-sync',
      '/settings/change-log/op1',
      '/settings/diver-profile',
      '/nowhere/at/all',
      '/dives/%E0%A4%A',
      viewOnlyLocation,
    ]) {
      test('$location opens', () {
        expect(viewOnlyRedirect(location), isNull);
      });
    }

    test('a pinned shortcut is sealed as the page it opens', () {
      expect(viewOnlySeals('/shortcut/import-wizard'), isTrue);
      expect(viewOnlySeals('/shortcut/no-such-shortcut'), isFalse);
    });

    test('nothing is sealed where the logbook can be changed', () {
      ViewOnlyMode.instance.debugActive = false;
      expect(viewOnlyRedirect('/dives/new'), isNull);
    });
  });

  test('the desktop settings pane follows the same table', () {
    Widget? pageFor(Uri location) => const Text('the page');
    expect(
      SettingsPaneNavigator.pageAt('/settings/backup', pageFor),
      isA<ViewOnlyPage>(),
    );
    expect(
      SettingsPaneNavigator.pageAt('/settings/language', pageFor),
      isA<Text>(),
    );
    ViewOnlyMode.instance.debugActive = false;
    expect(
      SettingsPaneNavigator.pageAt('/settings/backup', pageFor),
      isA<Text>(),
    );
  });
}
