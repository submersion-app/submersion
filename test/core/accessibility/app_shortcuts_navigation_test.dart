import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/accessibility/app_shortcuts.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_search_providers.dart';
import 'package:submersion/features/global_search/presentation/providers/global_search_providers.dart';

/// The shortcuts that open a sub-page must push rather than go, so the
/// Android system back button can pop them instead of closing the app (#647).
///
/// Tests default to TargetPlatform.android, so platformShortcut() builds
/// Control-based activators here.
void main() {
  late ProviderContainer container;

  Widget host(String label) => Builder(
    builder: (context) {
      container = ProviderScope.containerOf(context);
      return CallbackShortcuts(
        bindings: AppShortcuts.globalBindings(context),
        child: Focus(autofocus: true, child: Text(label)),
      );
    },
  );

  Future<GoRouter> pumpShortcutHost(
    WidgetTester tester, {
    String initialLocation = '/dives',
  }) async {
    // The bindings keep the container they were built under, process-wide.
    addTearDown(AppShortcuts.debugReset);
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: '/dives',
          builder: (context, state) => host('Dive list'),
          routes: [
            GoRoute(path: 'new', builder: (_, _) => const Text('New dive')),
          ],
        ),
        GoRoute(path: '/sites', builder: (_, _) => host('Sites')),
        GoRoute(path: '/search', builder: (_, _) => host('Global search')),
      ],
    );
    addTearDown(router.dispose);

    // The app shell always sits under a ProviderScope; the bindings read
    // the Explore platform gate from it.
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> pressControl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(key);
    await tester.sendKeyUpEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  String locationOf(GoRouter router) =>
      router.routerDelegate.currentConfiguration.uri.toString();

  group('AppShortcuts navigation', () {
    testWidgets('new-dive shortcut pushes a poppable sub-page', (tester) async {
      final router = await pumpShortcutHost(tester);

      await pressControl(tester, LogicalKeyboardKey.keyN);

      expect(find.text('New dive'), findsOneWidget);
      // Pushed, not replaced: the list is still underneath to pop back to.
      // This is the property that keeps system back from closing the app.
      expect(router.routerDelegate.canPop(), isTrue);
    });

    testWidgets('global search shortcut pushes over the current page', (
      tester,
    ) async {
      final router = await pumpShortcutHost(tester, initialLocation: '/sites');

      await pressControl(tester, LogicalKeyboardKey.keyF);

      expect(find.text('Global search'), findsOneWidget);
      expect(router.routerDelegate.canPop(), isTrue);
      // Left for the page to take on arrival, so it focuses its field even
      // where it does not autofocus (#4813).
      expect(container.read(globalSearchFocusPendingProvider), isTrue);
    });

    // The customary find key is pressed with the caret in a search field
    // as often as not; the field must not swallow it (#5230).
    testWidgets(
      'the global search shortcut works from a focused text field',
      (tester) async {
        addTearDown(AppShortcuts.debugReset);
        final router = GoRouter(
          initialLocation: '/sites',
          routes: [
            GoRoute(
              path: '/sites',
              builder: (context, state) => CallbackShortcuts(
                bindings: AppShortcuts.globalBindings(context),
                child: const Material(child: TextField(autofocus: true)),
              ),
            ),
            GoRoute(path: '/search', builder: (_, _) => const Text('Search')),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(child: MaterialApp.router(routerConfig: router)),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .focusNode
              .hasFocus,
          isTrue,
        );

        // Cmd on macOS, whose text fields carry their own key map; Ctrl
        // elsewhere.
        final modifier = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(modifier);
        await tester.pumpAndSettle();

        expect(find.text('Search'), findsOneWidget);
        expect(router.routerDelegate.canPop(), isTrue);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.macOS,
      }),
    );

    testWidgets('on the search page the global shortcut asks for the field', (
      tester,
    ) async {
      final router = await pumpShortcutHost(tester, initialLocation: '/search');

      await pressControl(tester, LogicalKeyboardKey.keyF);

      expect(router.routerDelegate.canPop(), isFalse);
      expect(container.read(globalSearchFocusPendingProvider), isTrue);
    });

    testWidgets('search shortcut opens and focuses the dive search row', (
      tester,
    ) async {
      final router = await pumpShortcutHost(tester);
      await pressControl(tester, LogicalKeyboardKey.digit2);
      expect(locationOf(router), '/sites');

      await pressControl(tester, LogicalKeyboardKey.keyK);

      expect(locationOf(router), '/dives');
      expect(container.read(diveSearchBarOpenProvider), isTrue);
      expect(container.read(diveSearchFocusPendingProvider), isTrue);
    });

    // Code review: the phone map view is /dives?view=map and has no search
    // row, so the shortcut returns to the list instead of doing nothing.
    testWidgets('from the phone map view the search shortcut shows the list', (
      tester,
    ) async {
      final router = await pumpShortcutHost(
        tester,
        initialLocation: '/dives?view=map',
      );
      await pressControl(tester, LogicalKeyboardKey.keyK);
      expect(locationOf(router), '/dives');
      expect(container.read(diveSearchFocusPendingProvider), isTrue);
    });

    testWidgets('on the dive list the search shortcut does not navigate', (
      tester,
    ) async {
      final router = await pumpShortcutHost(tester);
      await pressControl(tester, LogicalKeyboardKey.keyK);
      expect(locationOf(router), '/dives');
      expect(router.routerDelegate.canPop(), isFalse);
      expect(container.read(diveSearchBarOpenProvider), isTrue);
    });

    testWidgets('on a dive list pushed over another page the search '
        'shortcut stays on it', (tester) async {
      // A site's "View all dives" pushes the list over the site (#3292). The
      // router's reported location is still the site's, but the list is on
      // top; a go('/dives') would erase it and the way back.
      final router = await pumpShortcutHost(tester, initialLocation: '/sites');
      router.push('/dives');
      await tester.pumpAndSettle();

      await pressControl(tester, LogicalKeyboardKey.keyK);

      expect(router.routerDelegate.canPop(), isTrue);
      expect(find.text('Dive list'), findsOneWidget);
      expect(container.read(diveSearchBarOpenProvider), isTrue);
    });

    // Cmd/Ctrl+K from global search switches to Dives like from any
    // other section (#5230).
    testWidgets('on the search page the dive search shortcut switches to '
        'Dives', (tester) async {
      final router = await pumpShortcutHost(tester, initialLocation: '/search');

      await pressControl(tester, LogicalKeyboardKey.keyK);

      expect(locationOf(router), '/dives');
      expect(container.read(diveSearchBarOpenProvider), isTrue);
      expect(container.read(diveSearchFocusPendingProvider), isTrue);
    });

    testWidgets('tab shortcuts still replace rather than stack', (
      tester,
    ) async {
      final router = await pumpShortcutHost(tester);

      await pressControl(tester, LogicalKeyboardKey.digit2);

      expect(locationOf(router), '/sites');
      // go() for tab switches is deliberate: tabs must not stack up.
      expect(router.routerDelegate.canPop(), isFalse);
    });
  });
}
