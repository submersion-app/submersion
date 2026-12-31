import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/router/pushed_back_button.dart';

/// A page pushed into a section with its own shell, as the trim calculator
/// is from a dive's Check trim link: the shell's Navigator holds that page
/// alone, so AppBar finds nothing to go back to on its own.
void main() {
  // Set by a test to make the tool refuse to be left, as the planner does
  // with an unsaved series.
  void Function(bool didPop)? guard;

  Widget tool(BuildContext context) => PopScope(
    canPop: guard == null,
    onPopInvokedWithResult: (didPop, _) => guard?.call(didPop),
    child: Scaffold(
      appBar: AppBar(
        leading: pushedBackButton(context),
        title: const Text('TOOL'),
      ),
    ),
  );

  Future<GoRouter> pump(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/dives',
      routes: [
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            ShellRoute(
              pageBuilder: (context, state, child) =>
                  NoTransitionPage(key: state.pageKey, child: child),
              routes: [
                GoRoute(
                  path: '/planning',
                  builder: (_, _) => const Text('HUB'),
                  routes: [
                    GoRoute(
                      path: 'tool',
                      builder: (context, _) => tool(context),
                    ),
                  ],
                ),
              ],
            ),
            GoRoute(
              path: '/dives',
              builder: (_, _) => const Text('LIST'),
              routes: [
                GoRoute(
                  path: ':id',
                  builder: (context, _) => TextButton(
                    onPressed: () => context.push('/planning/tool'),
                    child: const Text('CHECK'),
                  ),
                ),
              ],
            ),
            // A page alone, as a nav shortcut opens a tool.
            GoRoute(path: '/shortcut', builder: (context, _) => tool(context)),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('pushed from a dive into its own shell, Back returns to the '
      'dive', (tester) async {
    final router = await pump(tester);
    router.push('/dives/d1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHECK'));
    await tester.pumpAndSettle();
    expect(find.text('TOOL'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.text('CHECK'), findsOneWidget);
    expect(find.text('TOOL'), findsNothing);
  });

  testWidgets('a page that refuses to be left is asked, not popped', (
    tester,
  ) async {
    final asked = <bool>[];
    guard = (didPop) => asked.add(didPop);
    addTearDown(() => guard = null);
    final router = await pump(tester);
    router.push('/dives/d1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHECK'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(asked, [false]);
    expect(find.text('TOOL'), findsOneWidget);
  });

  testWidgets('goBack leaves a pushed page for the page it came from', (
    tester,
  ) async {
    final router = await pump(tester);
    router.push('/dives/d1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('CHECK'));
    await tester.pumpAndSettle();
    final page = tester.element(find.text('TOOL'));
    expect(canGoBack(page), isTrue);

    goBack(page);
    await tester.pumpAndSettle();

    expect(find.text('CHECK'), findsOneWidget);
  });

  testWidgets('opened from the hub, AppBar keeps its own single arrow', (
    tester,
  ) async {
    final router = await pump(tester);
    router.go('/planning');
    await tester.pumpAndSettle();
    router.push('/planning/tool');
    await tester.pumpAndSettle();

    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('HUB'), findsOneWidget);
  });

  testWidgets('a page with nothing under it shows no arrow', (tester) async {
    final router = await pump(tester);
    router.go('/shortcut');
    await tester.pumpAndSettle();

    expect(find.text('TOOL'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(canGoBack(tester.element(find.text('TOOL'))), isFalse);
  });

  testWidgets('outside a router it leaves the arrow to AppBar', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: tool)));

    expect(find.byType(BackButton), findsNothing);
  });
}
