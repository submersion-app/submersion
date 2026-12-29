import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/voice_actions/presentation/services/open_last_dive.dart';

void main() {
  GoRouter buildRouter() {
    final router = GoRouter(
      initialLocation: '/edit',
      routes: [
        GoRoute(path: '/edit', builder: (_, _) => const TextField()),
        GoRoute(
          path: '/dives',
          builder: (_, _) => const Text('dive list'),
          routes: [
            GoRoute(
              path: ':diveId',
              builder: (_, state) =>
                  Text('dive ${state.pathParameters['diveId']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    return router;
  }

  Future<GoRouter> pumpApp(WidgetTester tester) async {
    final router = buildRouter();
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => Material(child: child),
      ),
    );
    return router;
  }

  final dive = Dive(id: 'd1', dateTime: DateTime.utc(2026));

  testWidgets('opens on top of what the diver was doing', (tester) async {
    final router = await pumpApp(tester);
    await tester.enterText(find.byType(TextField), 'half a note');

    await openLastDive(router: router, lastDive: () async => dive);
    await tester.pumpAndSettle();
    expect(find.text('dive d1'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('half a note'), findsOneWidget);
  });

  testWidgets('the same dive in front is not stacked again', (tester) async {
    final router = await pumpApp(tester);
    for (var i = 0; i < 2; i++) {
      await openLastDive(router: router, lastDive: () async => dive);
      await tester.pumpAndSettle();
    }
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  // A new diver may ask while their first dives download.
  testWidgets('with no dives the dive list opens on top as well, once', (
    tester,
  ) async {
    final router = await pumpApp(tester);
    await tester.enterText(find.byType(TextField), 'half a note');
    for (var i = 0; i < 2; i++) {
      await openLastDive(router: router, lastDive: () async => null);
      await tester.pumpAndSettle();
      expect(find.text('dive list'), findsOneWidget);
    }

    expect(router.canPop(), isTrue);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('half a note'), findsOneWidget);
  });
}
