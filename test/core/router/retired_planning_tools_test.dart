import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/router/retired_planning_tools.dart';

/// A router shaped like the app's Planning subtree: the hub carries the
/// redirect for a removed tool's selection and the removed tool's own page is
/// a redirect-only child.
Future<GoRouter> _pumpPlanningRouter(
  WidgetTester tester,
  String initial,
) async {
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/planning',
        redirect: (context, state) => retiredPlanningToolRedirect(state.uri),
        builder: (_, state) =>
            Text('hub ${state.uri.queryParameters['tool'] ?? ''}'),
        routes: [
          GoRoute(
            path: 'dive-planner',
            builder: (_, _) => const Text('planner'),
          ),
          for (final retired in kRetiredPlanningToolLocations.entries)
            GoRoute(path: retired.key, redirect: (_, _) => retired.value),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  return router;
}

/// Where the addresses of removed Planning tools go (issue #6135).
void main() {
  test('the hub address of a retired tool goes to the planner', () {
    expect(
      retiredPlanningToolRedirect(Uri.parse('/planning?tool=deco-calculator')),
      '/planning/dive-planner',
    );
    expect(
      retiredPlanningToolRedirect(
        Uri.parse('/planning?tool=deco-calculator&x=1'),
      ),
      '/planning/dive-planner',
    );
  });

  test('a tool that still exists is left alone', () {
    expect(
      retiredPlanningToolRedirect(Uri.parse('/planning?tool=no-fly')),
      isNull,
    );
    expect(retiredPlanningToolRedirect(Uri.parse('/planning')), isNull);
  });

  test('a child route is never redirected, so there is no loop', () {
    expect(
      retiredPlanningToolRedirect(
        Uri.parse('/planning/dive-planner?tool=deco-calculator'),
      ),
      isNull,
    );
  });

  test('every retired tool goes somewhere other than itself', () {
    for (final entry in kRetiredPlanningToolLocations.entries) {
      expect(entry.value, isNot(contains(entry.key)));
      expect(retiredPlanningToolRedirect(Uri.parse(entry.value)), isNull);
    }
  });

  // The unit tests above hand the redirect a URI. These drive go_router, which
  // decides what URI a parent route's redirect sees for a child location.
  group('through a router', () {
    String location(GoRouter router) =>
        router.routerDelegate.currentConfiguration.uri.toString();

    testWidgets('the hub with a retired tool selected opens the planner', (
      tester,
    ) async {
      final router = await _pumpPlanningRouter(
        tester,
        '/planning?tool=deco-calculator',
      );
      expect(find.text('planner'), findsOneWidget);
      expect(location(router), '/planning/dive-planner');
    });

    testWidgets("a retired tool's own page opens the planner", (tester) async {
      final router = await _pumpPlanningRouter(
        tester,
        '/planning/deco-calculator',
      );
      expect(find.text('planner'), findsOneWidget);
      expect(location(router), '/planning/dive-planner');
    });

    testWidgets('the planner with a stray tool query stays put', (
      tester,
    ) async {
      final router = await _pumpPlanningRouter(
        tester,
        '/planning/dive-planner?tool=deco-calculator',
      );
      expect(find.text('planner'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(location(router), '/planning/dive-planner?tool=deco-calculator');
    });

    testWidgets('a tool that still exists stays selected in the hub', (
      tester,
    ) async {
      await _pumpPlanningRouter(tester, '/planning?tool=no-fly');
      expect(find.text('hub no-fly'), findsOneWidget);
    });

    testWidgets('going to a retired address later redirects too', (
      tester,
    ) async {
      final router = await _pumpPlanningRouter(tester, '/planning');
      expect(find.text('hub '), findsOneWidget);

      router.go('/planning?tool=deco-calculator');
      await tester.pumpAndSettle();
      expect(find.text('planner'), findsOneWidget);
      expect(location(router), '/planning/dive-planner');
    });
  });
}
