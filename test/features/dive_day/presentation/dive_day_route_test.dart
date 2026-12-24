import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/core/router/dive_day_location.dart';

/// The route [path] and the routes it sits under, outermost first, or null.
List<RouteBase>? _chainTo(List<RouteBase> routes, String path) {
  for (final route in routes) {
    if (route is GoRoute && route.path == path) return [route];
    final inner = _chainTo(route.routes, path);
    if (inner != null) return [route, ...inner];
  }
  return null;
}

/// Where the Dive day page sits in the app's router (#6052).
void main() {
  test('Dive day is a page of the app shell', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final chain = _chainTo(
      container.read(appRouterProvider).configuration.routes,
      kDiveDayLocation,
    );

    expect(chain, isNotNull, reason: 'no route at $kDiveDayLocation');
    // Dive day opens a dive, the dive computers and the new-site page, all
    // of which live in the shell. Pushed from a page outside it, each would
    // need a second copy of the shell, and the Navigator refuses two pages
    // with one key: the app showed its red error screen.
    expect(
      chain!.whereType<ShellRoute>(),
      hasLength(1),
      reason: 'Dive day must sit inside the shell to push shell pages',
    );
    expect(
      (chain.last as GoRoute).parentNavigatorKey,
      isNull,
      reason: 'on the shell navigator, like the pages it opens',
    );
  });
}
