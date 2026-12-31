import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/pages/visibility_scales_page.dart';

/// Finds a [GoRoute] by name in a route tree recursively.
GoRoute? _named(List<RouteBase> routes, String name) {
  for (final route in routes) {
    if (route is GoRoute && route.name == name) return route;
    final found = _named(route.routes, name);
    if (found != null) return found;
  }
  return null;
}

/// The Visibility scales page (issue #5212) is a route under /settings.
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

  test('its location resolves to the page', () {
    final matches = router.configuration.findMatch(
      Uri.parse(kVisibilityScalesRoute),
    );
    expect(matches.last.route.name, 'visibilityScales');
  });

  testWidgets('the route builds the Visibility scales page', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final page =
        _named(router.configuration.routes, 'visibilityScales')!.builder!(
          context,
          GoRouterState(
            router.configuration,
            uri: Uri.parse(kVisibilityScalesRoute),
            matchedLocation: kVisibilityScalesRoute,
            fullPath: kVisibilityScalesRoute,
            pathParameters: const {},
            pageKey: const ValueKey(kVisibilityScalesRoute),
          ),
        );
    expect(page, isA<VisibilityScalesPage>());
  });
}
