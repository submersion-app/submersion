import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_scaffold.dart';
import 'package:submersion/shared/widgets/master_detail/master_detail_summary_scope.dart';
import 'package:submersion/shared/widgets/master_detail/remembered_selection.dart';
import 'package:submersion/shared/widgets/section_title_toggle.dart';

/// Issue #5330: on a wide window, once a record is open in the details pane,
/// the list's own section name takes the diver back to the section's summary.
/// A plain title is tapped; a section switch's name already showing is tapped
/// again.

/// The list pane: a plain title, or a two-name switch over [controller].
Widget _master(
  void Function(String?) onItemSelected, {
  TabController? controller,
  bool expandedTitle = false,
}) {
  return Column(
    children: [
      if (expandedTitle)
        // As the plain-title lists lay out their pane bar.
        const Row(
          key: Key('title-row'),
          children: [
            Expanded(
              child: FeatureAppBarTitle(featureId: 'items', title: 'Items'),
            ),
            Icon(Icons.search),
          ],
        )
      else if (controller == null)
        const FeatureAppBarTitle(featureId: 'items', title: 'Items')
      else
        SectionTitleToggle(
          controller: controller,
          featureId: 'items',
          labels: const ['Items', 'Others'],
        ),
      TextButton(
        onPressed: () => onItemSelected('a'),
        child: const Text('Pick a'),
      ),
    ],
  );
}

Future<(GoRouter, ProviderContainer)> _pump(
  WidgetTester tester, {
  required String initialLocation,
  double width = 1200,
  TabController? controller,
  bool expandedTitle = false,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final container = ProviderContainer();
  addTearDown(container.dispose);

  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/items',
        builder: (context, state) => MasterDetailScaffold(
          sectionId: 'items',
          masterBuilder: (_, onItemSelected, _) => _master(
            onItemSelected,
            controller: controller,
            expandedTitle: expandedTitle,
          ),
          detailBuilder: (_, id) => Text('DETAIL $id'),
          summaryBuilder: (_) => const Text('SUMMARY'),
          createBuilder: (_, _, _) => const Text('CREATE'),
        ),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, state) =>
                Scaffold(body: Text('PAGE ${state.pathParameters['id']}')),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (router, container);
}

String _location(GoRouter router) =>
    router.routeInformationProvider.value.uri.toString();

void main() {
  group('a plain section title (#5330)', () {
    testWidgets('returns an open record to the summary', (tester) async {
      final (router, container) = await _pump(
        tester,
        initialLocation: '/items?selected=a',
      );
      expect(find.text('DETAIL a'), findsOneWidget);

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();

      expect(_location(router), '/items');
      expect(find.text('SUMMARY'), findsOneWidget);
      // The pane the diver emptied stays empty when the list is come back to
      // (#3301).
      expect(container.read(closedPaneRecordProvider), {'items': 'a'});
    });

    testWidgets('returns a create form to the summary', (tester) async {
      final (router, _) = await _pump(
        tester,
        initialLocation: '/items?mode=new',
      );
      expect(find.text('CREATE'), findsOneWidget);

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();

      expect(_location(router), '/items');
      expect(find.text('SUMMARY'), findsOneWidget);
    });

    testWidgets('is a button only while the pane shows something else', (
      tester,
    ) async {
      await _pump(tester, initialLocation: '/items');
      expect(find.text('SUMMARY'), findsOneWidget);
      expect(find.bySemanticsLabel('Items'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Items')),
        isNot(matchesSemantics(isButton: true)),
      );

      await tester.tap(find.text('Pick a'));
      await tester.pumpAndSettle();
      final semantics = tester.getSemantics(find.text('Items'));
      expect(semantics.flagsCollection.isButton, isTrue);
      expect(semantics.hint, 'Back to the summary');
    });

    testWidgets('blank header space beside the title is not the button', (
      tester,
    ) async {
      final (router, _) = await _pump(
        tester,
        initialLocation: '/items?selected=a',
        expandedTitle: true,
      );
      final row = tester.getRect(find.byKey(const Key('title-row')));
      await tester.tapAt(Offset(row.right - 20, row.center.dy));
      await tester.pumpAndSettle();
      expect(_location(router), '/items?selected=a');

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      expect(_location(router), '/items');
    });

    testWidgets('does nothing on a phone', (tester) async {
      await _pump(tester, initialLocation: '/items', width: 400);

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      expect(find.text('Pick a'), findsOneWidget);
    });

    testWidgets('is plain text outside a master-detail list', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ProviderScope(
            child: FeatureAppBarTitle(featureId: 'items', title: 'Items'),
          ),
        ),
      );
      expect(find.byType(MasterDetailSummaryLink), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MasterDetailSummaryLink),
          matching: find.byType(GestureDetector),
        ),
        findsNothing,
      );
    });
  });

  group('a section switch (#5330)', () {
    testWidgets('the name already showing returns to the summary', (
      tester,
    ) async {
      final controller = TabController(length: 2, vsync: const TestVSync());
      addTearDown(controller.dispose);
      final (router, _) = await _pump(
        tester,
        initialLocation: '/items?selected=a',
        controller: controller,
      );
      expect(find.text('DETAIL a'), findsOneWidget);

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();

      expect(_location(router), '/items');
      expect(find.text('SUMMARY'), findsOneWidget);
      expect(controller.index, 0);
    });

    testWidgets('the other name switches and leaves the pane alone', (
      tester,
    ) async {
      final controller = TabController(length: 2, vsync: const TestVSync());
      addTearDown(controller.dispose);
      final (router, _) = await _pump(
        tester,
        initialLocation: '/items?selected=a',
        controller: controller,
      );

      await tester.tap(find.text('Others'));
      await tester.pumpAndSettle();

      expect(controller.index, 1);
      expect(_location(router), '/items?selected=a');

      // A tap on the name the switch just moved to is a tap on the name
      // showing, so it now goes to the summary.
      await tester.tap(find.text('Others'));
      await tester.pumpAndSettle();
      expect(_location(router), '/items');
    });

    testWidgets('the name showing does nothing on a phone', (tester) async {
      final controller = TabController(length: 2, vsync: const TestVSync());
      addTearDown(controller.dispose);
      final (router, _) = await _pump(
        tester,
        initialLocation: '/items',
        width: 400,
        controller: controller,
      );

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      expect(controller.index, 0);
      expect(_location(router), '/items');
      expect(find.text('Pick a'), findsOneWidget);
    });

    testWidgets('a programmatic switch is not read as a later re-tap', (
      tester,
    ) async {
      final controller = TabController(length: 2, vsync: const TestVSync());
      addTearDown(controller.dispose);
      final (router, _) = await _pump(
        tester,
        initialLocation: '/items?selected=a',
        controller: controller,
      );

      controller.index = 1;
      await tester.pumpAndSettle();
      expect(_location(router), '/items?selected=a');

      await tester.tap(find.text('Items'));
      await tester.pumpAndSettle();
      expect(controller.index, 0);
      expect(_location(router), '/items?selected=a');
    });
  });
}
