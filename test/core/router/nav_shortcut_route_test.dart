import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/nav_shortcut_pages.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/mock_providers.dart';

Future<GoRouter> _pump(WidgetTester tester, String initial) async {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      ShellRoute(
        builder: (context, state, child) => child,
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (context, state) => const Text('Dashboard'),
          ),
          navShortcutRoute(
            pages: {
              'probe': (query) => Scaffold(
                appBar: AppBar(title: Text('Probe ${query['q'] ?? ''}')),
              ),
              'dive-planner': (query) => Text('Planner ${query['q'] ?? ''}'),
            },
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  // The Dive Planner is a planning page, which the route wraps in the
  // Planning disclaimer gate; the gate reads the diver's settings.
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(
      const AppSettings(hasAcceptedPlanningDisclaimer: true),
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('a shortcut opens as a one-page stack', (tester) async {
    final router = await _pump(tester, '/shortcut/probe');
    expect(find.text('Probe '), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(router.canPop(), isFalse);
  });

  testWidgets('the page receives the alias query', (tester) async {
    await _pump(tester, '/shortcut/probe?q=x');
    expect(find.text('Probe x'), findsOneWidget);
  });

  testWidgets('an unknown shortcut redirects to the dashboard', (tester) async {
    await _pump(tester, '/shortcut/nope');
    expect(find.text('Dashboard'), findsOneWidget);
  });

  // The Deco Calculator was retired in favour of the Dive Planner (#6135).
  testWidgets('a retired shortcut opens its replacement', (tester) async {
    final router = await _pump(tester, '/shortcut/deco-calculator');
    expect(find.text('Planner '), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/shortcut/dive-planner',
    );
  });

  testWidgets('a retired shortcut keeps its query on the way', (tester) async {
    await _pump(tester, '/shortcut/deco-calculator?q=x');
    expect(find.text('Planner x'), findsOneWidget);
  });
}
