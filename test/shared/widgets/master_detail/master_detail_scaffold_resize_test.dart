import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/master_pane_width_provider.dart';

/// Builds a [MasterDetailScaffold] at desktop width with a single item. With
/// [prefs] the list width is stored there, as in the app; a new [key] builds
/// it from scratch, as a restart does.
Widget _app({SharedPreferences? prefs, Key? key}) {
  final router = GoRouter(
    initialLocation: '/test',
    routes: [
      GoRoute(
        path: '/test',
        builder: (context, state) => MasterDetailScaffold(
          sectionId: 'test',
          masterBuilder: (context, onSelect, selectedId) =>
              const Text('Master'),
          detailBuilder: (_, id) => Text('Detail $id'),
          summaryBuilder: (_) => const Text('Summary'),
        ),
      ),
    ],
  );

  return ProviderScope(
    key: key,
    overrides: [
      if (prefs != null)
        masterPaneWidthProvider.overrideWith(
          (ref) => MasterPaneWidthNotifier(prefs),
        ),
    ],
    child: MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
}

/// Builds an app with two routes, each a [MasterDetailScaffold] for a
/// different section, sharing one [GoRouter] so navigation between them can
/// be driven from the test.
(Widget, GoRouter) _twoSectionApp() {
  final router = GoRouter(
    initialLocation: '/a',
    routes: [
      GoRoute(
        path: '/a',
        builder: (context, state) => MasterDetailScaffold(
          sectionId: 'a',
          masterBuilder: (context, onSelect, selectedId) =>
              const Text('Master A'),
          detailBuilder: (_, id) => Text('Detail $id'),
          summaryBuilder: (_) => const Text('Summary A'),
        ),
      ),
      GoRoute(
        path: '/b',
        builder: (context, state) => MasterDetailScaffold(
          sectionId: 'b',
          masterBuilder: (context, onSelect, selectedId) =>
              const Text('Master B'),
          detailBuilder: (_, id) => Text('Detail $id'),
          summaryBuilder: (_) => const Text('Summary B'),
        ),
      ),
    ],
  );

  final app = ProviderScope(
    child: MaterialApp.router(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: router,
    ),
  );
  return (app, router);
}

double _masterPaneWidth(WidgetTester tester) {
  return tester
      .widget<SizedBox>(find.byKey(const Key('master-detail-master-pane')))
      .width!;
}

/// Sets a real 1200x800 desktop viewport (not just a MediaQuery override) so
/// the master pane's LayoutBuilder sees the width this test expects.
void _setDesktopViewport(WidgetTester tester, {double width = 1200}) {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('MasterDetailScaffold resize', () {
    testWidgets('dragging the divider right widens the master pane', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      final initialWidth = _masterPaneWidth(tester);

      await tester.drag(
        find.byKey(const Key('master-detail-resize-handle')),
        const Offset(80, 0),
      );
      await tester.pumpAndSettle();

      // tester.drag() can split the movement into several update events with
      // touch-slop compensation that isn't pixel-exact, so allow a small
      // tolerance rather than asserting the delta precisely.
      expect(_masterPaneWidth(tester), closeTo(initialWidth + 80, 5));
    });

    testWidgets('dragging the divider left narrows the master pane', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      final initialWidth = _masterPaneWidth(tester);

      await tester.drag(
        find.byKey(const Key('master-detail-resize-handle')),
        const Offset(-80, 0),
      );
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), closeTo(initialWidth - 80, 5));
    });

    testWidgets('drag past the minimum clamps the master pane width', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const Key('master-detail-resize-handle')),
        const Offset(-1000, 0),
      );
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), 280);
    });

    testWidgets('drag past the maximum clamps the master pane width', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const Key('master-detail-resize-handle')),
        const Offset(1000, 0),
      );
      await tester.pumpAndSettle();

      // Window is 1200 wide; max is min(700, 1200 - 400) = 700.
      expect(_masterPaneWidth(tester), 700);
    });

    testWidgets(
      'resized width carries over when navigating to another section',
      (tester) async {
        _setDesktopViewport(tester);
        final (app, router) = _twoSectionApp();
        await tester.pumpWidget(app);
        await tester.pumpAndSettle();

        await tester.drag(
          find.byKey(const Key('master-detail-resize-handle')),
          const Offset(80, 0),
        );
        await tester.pumpAndSettle();
        final resizedWidth = _masterPaneWidth(tester);
        expect(resizedWidth, isNot(kMasterPaneWidth));

        router.go('/b');
        await tester.pumpAndSettle();

        expect(find.text('Summary B'), findsOneWidget);
        expect(_masterPaneWidth(tester), resizedWidth);
      },
    );
  });

  group('MasterDetailScaffold remembered width', () {
    final handle = find.byKey(const Key('master-detail-resize-handle'));

    Future<SharedPreferences> storedWidth(double? width) {
      SharedPreferences.setMockInitialValues({kMasterPaneWidthKey: ?width});
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      return SharedPreferences.getInstance();
    }

    testWidgets('a dragged width is there after a restart', (tester) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(null);
      await tester.pumpWidget(_app(prefs: prefs, key: UniqueKey()));
      await tester.pumpAndSettle();

      await tester.drag(handle, const Offset(120, 0));
      await tester.pumpAndSettle();
      final dragged = _masterPaneWidth(tester);
      expect(dragged, greaterThan(kMasterPaneWidth));

      await tester.pumpWidget(_app(prefs: prefs, key: UniqueKey()));
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), dragged);
    });

    testWidgets('is stored when the drag ends, not while it moves', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(null);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(_masterPaneWidth(tester), greaterThan(kMasterPaneWidth));
      expect(prefs.get(kMasterPaneWidthKey), isNull);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(prefs.get(kMasterPaneWidthKey), _masterPaneWidth(tester));
    });

    testWidgets('survives a window too small for it', (tester) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(700);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 700);

      tester.view.physicalSize = const Size(1100, 800);
      await tester.pumpAndSettle();
      // 1100 less the detail pane's 400 and the divider's 8.
      expect(_masterPaneWidth(tester), 692);

      // Pulling at a divider that is already as far as it goes.
      await tester.drag(handle, const Offset(60, 0));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 692);

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 700);
      expect(prefs.get(kMasterPaneWidthKey), 700);
    });

    testWidgets('a drag in a small window starts from the width shown', (
      tester,
    ) async {
      _setDesktopViewport(tester, width: 1100);
      final prefs = await storedWidth(700);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 692);

      await tester.drag(handle, const Offset(-80, 0));
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), closeTo(612, 5));
      expect(prefs.get(kMasterPaneWidthKey), _masterPaneWidth(tester));
    });

    testWidgets('a wobble while pulling at the limit keeps the wanted width', (
      tester,
    ) async {
      _setDesktopViewport(tester, width: 1100);
      final prefs = await storedWidth(700);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 692);

      final gesture = await tester.startGesture(
        tester.getCenter(handle),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(-1, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), 692);
      expect(prefs.get(kMasterPaneWidthKey), 700);
    });

    testWidgets('a drag back to where it began keeps the wanted width', (
      tester,
    ) async {
      _setDesktopViewport(tester, width: 1100);
      final prefs = await storedWidth(700);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(handle),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(_masterPaneWidth(tester), 662);
      await gesture.moveBy(const Offset(30, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), 692);
      expect(prefs.get(kMasterPaneWidthKey), 700);
    });

    testWidgets('a width is stored when the divider goes away mid-drag', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(null);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(60, 0));
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(_masterPaneWidth(tester), 560);

      // Too narrow for a split view, so the divider is gone.
      tester.view.physicalSize = const Size(1000, 800);
      await tester.pumpAndSettle();
      expect(handle, findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(prefs.get(kMasterPaneWidthKey), 560);
    });

    testWidgets('a double click with an unsteady mouse puts the default back', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(600);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      for (var click = 0; click < 2; click++) {
        final gesture = await tester.startGesture(
          tester.getCenter(handle),
          kind: PointerDeviceKind.mouse,
        );
        await gesture.moveBy(const Offset(3, 0));
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 100));
        if (click == 0) expect(_masterPaneWidth(tester), 600);
      }
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), kMasterPaneWidth);
      expect(prefs.containsKey(kMasterPaneWidthKey), isFalse);
    });

    testWidgets('a mouse drag loses none of its distance', (tester) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(500);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(handle),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(1, 0));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), 520);
      expect(prefs.get(kMasterPaneWidthKey), 520);
    });

    testWidgets('a window that shrinks mid-drag keeps the wanted width', (
      tester,
    ) async {
      _setDesktopViewport(tester, width: 1400);
      final prefs = await storedWidth(700);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 700);

      final gesture = await tester.startGesture(
        tester.getCenter(handle),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(10, 0));
      tester.view.physicalSize = const Size(1100, 800);
      await tester.pumpAndSettle();
      await gesture.moveBy(const Offset(10, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      // Pulled to the right only, so the list never got narrower by hand.
      expect(_masterPaneWidth(tester), 692);
      expect(prefs.get(kMasterPaneWidthKey), 700);
    });

    testWidgets('scrolling on a trackpad over the divider leaves the width', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(500);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final center = tester.getCenter(handle);
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await gesture.panZoomStart(center);
      for (var i = 1; i <= 10; i++) {
        // Down a list, with the slight drift of a hand.
        await gesture.panZoomUpdate(center, pan: Offset(i * 0.6, i * -20));
      }
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), 500);
      expect(prefs.get(kMasterPaneWidthKey), 500);
    });

    testWidgets('a mouse sliding down the divider leaves the width', (
      tester,
    ) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(500);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(handle),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0.3, 20));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), 500);
    });

    testWidgets('a double click puts the default back', (tester) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(600);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 600);

      await tester.tap(handle);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(handle);
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), kMasterPaneWidth);
      expect(prefs.containsKey(kMasterPaneWidthKey), isFalse);
    });

    testWidgets('a screen reader can move the divider', (tester) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(500);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();

      final divider = find.semantics.byLabel('Resize master pane');
      tester.semantics.scrollRight(scrollable: divider);
      await tester.pumpAndSettle();
      final widened = _masterPaneWidth(tester);
      expect(widened, greaterThan(500));
      expect(prefs.get(kMasterPaneWidthKey), widened);

      tester.semantics.scrollLeft(scrollable: divider);
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), closeTo(500, 0.001));
    });

    testWidgets('a screen reader can put the default back', (tester) async {
      _setDesktopViewport(tester);
      final prefs = await storedWidth(600);
      await tester.pumpWidget(_app(prefs: prefs));
      await tester.pumpAndSettle();
      expect(_masterPaneWidth(tester), 600);

      tester.semantics.customAction(
        find.semantics.byLabel('Resize master pane'),
        const CustomSemanticsAction(label: 'Reset list width'),
      );
      await tester.pumpAndSettle();

      expect(_masterPaneWidth(tester), kMasterPaneWidth);
      expect(prefs.containsKey(kMasterPaneWidthKey), isFalse);
    });
  });
}
