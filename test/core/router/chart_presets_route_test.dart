import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/app_router.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/pages/chart_preset_editor_page.dart';
import 'package:submersion/features/settings/presentation/pages/chart_presets_page.dart';

/// Finds a [GoRoute] by name in a route tree recursively.
GoRoute? _named(List<RouteBase> routes, String name) {
  for (final route in routes) {
    if (route is GoRoute && route.name == name) return route;
    final found = _named(route.routes, name);
    if (found != null) return found;
  }
  return null;
}

/// The Chart presets pages (issue #5504) are routes under /settings, and
/// the page they replaced redirects to the list.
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

  Future<BuildContext> aContext(WidgetTester tester) async {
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
    return context;
  }

  GoRouterState stateAt(
    String location, {
    Map<String, String> params = const {},
  }) => GoRouterState(
    router.configuration,
    uri: Uri.parse(location),
    matchedLocation: location,
    fullPath: location,
    pathParameters: params,
    pageKey: ValueKey(location),
  );

  test('the list location resolves to the list route', () {
    final matches = router.configuration.findMatch(
      Uri.parse('/settings/chart-presets'),
    );

    expect(matches.last.route.name, 'chartPresets');
  });

  testWidgets('the list route builds the Chart presets page', (tester) async {
    final context = await aContext(tester);

    final page = _named(router.configuration.routes, 'chartPresets')!.builder!(
      context,
      stateAt('/settings/chart-presets'),
    );

    expect(page, isA<ChartPresetsPage>());
  });

  testWidgets('a preset location builds its editor', (tester) async {
    final context = await aContext(tester);
    final route = router.configuration
        .findMatch(Uri.parse('/settings/chart-presets/abc'))
        .last
        .route;

    final page = route.builder!(
      context,
      stateAt('/settings/chart-presets/abc', params: {'presetId': 'abc'}),
    );

    expect(route.name, 'chartPresetEditor');
    expect(page, isA<ChartPresetEditorPage>());
    expect((page as ChartPresetEditorPage).presetId, 'abc');
  });

  testWidgets('the Default Visible Metrics location redirects to the list', (
    tester,
  ) async {
    final context = await aContext(tester);
    final old = router.configuration
        .findMatch(Uri.parse('/settings/default-metrics'))
        .last
        .route;

    expect(old.redirect, isNotNull);
    expect(
      await old.redirect!(context, stateAt('/settings/default-metrics')),
      '/settings/chart-presets',
    );
  });
}
