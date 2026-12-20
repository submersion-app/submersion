import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_list.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/selection/selection_controller.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Every tap target of a saved plans row follows the selection (issue
/// #5874): a series' dive lines and the link badges select instead of
/// opening anything once a selection gesture or a selection is in play.
void main() {
  final plans = [
    DivePlanSummary(
      id: 'a',
      name: 'Reef day',
      updatedAt: DateTime(2026, 10, 27),
      seriesId: 's1',
      seriesIndex: 0,
      linkedDiveId: 'd1',
      linkedDiveNumber: 12,
    ),
    DivePlanSummary(
      id: 'b',
      name: 'Reef day',
      updatedAt: DateTime(2026, 10, 27),
      seriesId: 's1',
      seriesIndex: 1,
    ),
    DivePlanSummary(
      id: 'p1',
      name: 'Solo',
      updatedAt: DateTime(2026, 10, 27),
      linkedDiveId: 'd2',
      linkedDiveNumber: 7,
    ),
  ];

  Finder line(String id) => find.byKey(ValueKey('savedSeriesDive_$id'));

  /// Pumps the list under a router whose other pages only name what they
  /// were opened for, so a navigation shows as their text.
  Future<SelectionController> pumpList(WidgetTester tester) async {
    final controller = SelectionController();
    addTearDown(controller.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: SavedPlansList(selection: controller),
            ),
          ),
        ),
        GoRoute(
          path: '/dives/:id',
          builder: (_, state) =>
              Scaffold(body: Text('log ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/planning/dive-planner/:id',
          builder: (_, state) =>
              Scaffold(body: Text('plan ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          currentDiverIdProvider.overrideWith(
            (ref) => MockCurrentDiverIdNotifier(),
          ),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          divePlanSummariesProvider.overrideWith((ref) async => plans),
          divesProvider.overrideWith((ref) async => <Dive>[]),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> tapWith(
    WidgetTester tester,
    LogicalKeyboardKey key,
    Finder target,
  ) async {
    await tester.sendKeyDownEvent(key);
    await tester.tap(target);
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  group('a series dive line', () {
    testWidgets('Ctrl-click starts a selection with its series', (
      tester,
    ) async {
      final controller = await pumpList(tester);

      await tapWith(tester, LogicalKeyboardKey.controlLeft, line('b'));

      expect(controller.value.checkedIds, {'a'});
      expect(find.text('plan b'), findsNothing);
    });

    testWidgets('Shift-click starts a selection with its series', (
      tester,
    ) async {
      final controller = await pumpList(tester);

      await tapWith(tester, LogicalKeyboardKey.shiftLeft, line('b'));

      expect(controller.value.checkedIds, {'a'});
      expect(find.text('plan b'), findsNothing);
    });

    testWidgets('Shift-click extends the selection to its series', (
      tester,
    ) async {
      final controller = await pumpList(tester);

      await tapWith(tester, LogicalKeyboardKey.controlLeft, find.text('Solo'));
      await tapWith(tester, LogicalKeyboardKey.shiftLeft, line('b'));

      expect(controller.value.checkedIds, {'p1', 'a'});
      expect(find.text('plan b'), findsNothing);
    });

    testWidgets('a plain tap still opens that dive', (tester) async {
      await pumpList(tester);

      await tester.tap(line('b'));
      await tester.pumpAndSettle();

      expect(find.text('plan b'), findsOneWidget);
    });
  });

  group('a link badge', () {
    testWidgets('while selecting toggles its row, not the log', (tester) async {
      final controller = await pumpList(tester);
      controller.enterExplicit();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dived as #7'));
      await tester.pumpAndSettle();
      expect(controller.value.checkedIds, {'p1'});
      expect(find.text('log d2'), findsNothing);

      // A dive line's badge stands for its series' row.
      await tester.tap(find.text('Dived as #12'));
      await tester.pumpAndSettle();
      expect(controller.value.checkedIds, {'p1', 'a'});
      expect(find.text('log d1'), findsNothing);
    });

    testWidgets('Ctrl-click starts a selection with its row', (tester) async {
      final controller = await pumpList(tester);

      await tapWith(
        tester,
        LogicalKeyboardKey.controlLeft,
        find.text('Dived as #7'),
      );

      expect(controller.value.checkedIds, {'p1'});
      expect(find.text('log d2'), findsNothing);
    });

    testWidgets('a plain tap still opens the dive in the log', (tester) async {
      await pumpList(tester);

      await tester.tap(find.text('Dived as #12'));
      await tester.pumpAndSettle();

      expect(find.text('log d1'), findsOneWidget);
    });
  });
}
