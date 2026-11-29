import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';

import '../../helpers/test_app.dart';

void main() {
  late SelectionController controller;

  setUp(() => controller = SelectionController());
  tearDown(() => controller.dispose());

  Widget host({
    SelectionBarShell shell = SelectionBarShell.appBar,
    List<BulkAction> actions = const [],
    FutureOr<BulkActionOutcome> Function()? onDelete,
    int maxInlineActions = 3,
    List<String> selectableIds = const ['a', 'b', 'c'],
    Future<List<String>> Function()? loadAllIds,
    bool hasUnloadedRows = false,
  }) {
    final bar = SelectionAppBar(
      controller: controller,
      selectableIds: selectableIds,
      loadAllIds: loadAllIds,
      hasUnloadedRows: hasUnloadedRows,
      actions: actions,
      shell: shell,
      onDelete: onDelete ?? () => BulkActionOutcome.completed,
      maxInlineActions: maxInlineActions,
    );
    return testApp(
      // Pinned: these assertions read English UI strings, and the app ships
      // 11 locales, so platform-locale resolution would make them
      // environment-dependent.
      locale: const Locale('en'),
      child: shell == SelectionBarShell.appBar
          ? Scaffold(appBar: bar, body: const SizedBox())
          : Column(children: [bar]),
    );
  }

  group('SelectionAppBar', () {
    testWidgets('shows the selected count', (tester) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('the count follows the controller', (tester) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      controller.toggle('b');
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
    });

    testWidgets('exit control clears the selection', (tester) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_exit')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isFalse);
    });

    testWidgets('select all checks every selectable id', (tester) async {
      controller.enterExplicit();
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      expect(controller.value.checkedIds, {'a', 'b', 'c'});
    });

    testWidgets('select all is disabled once everything is checked', (
      tester,
    ) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_select_all')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('select all on a paged surface checks every loaded id', (
      tester,
    ) async {
      controller.enterExplicit();
      await tester.pumpWidget(
        host(
          selectableIds: const ['a', 'b'],
          loadAllIds: () async => const ['a', 'b', 'c', 'd'],
          hasUnloadedRows: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_select_all')));
      await tester.pumpAndSettle();
      expect(controller.value.checkedIds, {'a', 'b', 'c', 'd'});
    });

    testWidgets('select all stays on while rows past the page are unloaded', (
      tester,
    ) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(host(hasUnloadedRows: true));
      await tester.pumpAndSettle();
      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_select_all')),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('deselect all is disabled at zero checked', (tester) async {
      controller.enterExplicit();
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_deselect_all')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('delete is never an inline control', (tester) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      // Delete sits behind the overflow so it cannot be hit by accident while
      // reaching for a neighbouring control.
      expect(find.byKey(const ValueKey('selection_delete')), findsNothing);
      expect(find.byIcon(Icons.delete_outline), findsNothing);
    });

    testWidgets('a delete-only surface still gets an overflow menu', (
      tester,
    ) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('selection_overflow')), findsOneWidget);
    });

    testWidgets('delete is disabled at zero checked', (tester) async {
      controller.enterExplicit();
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();

      final item = tester.widget<PopupMenuItem<String>>(
        find.byKey(const ValueKey('selection_delete')),
      );
      expect(item.enabled, isFalse);
    });

    testWidgets('delete invokes onDelete when chosen from the overflow', (
      tester,
    ) async {
      var deleted = false;
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          onDelete: () {
            deleted = true;
            return BulkActionOutcome.completed;
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_delete')));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
    });

    testWidgets('an action id colliding with the delete sentinel asserts', (
      tester,
    ) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          actions: [
            BulkAction(
              id: '__selection_delete__',
              icon: Icons.merge_type,
              label: 'Collides',
              onInvoke: () => BulkActionOutcome.completed,
            ),
          ],
        ),
      );

      // Silently routing this action's menu entry to onDelete would fire the
      // wrong handler, and a destructive one. It must fail loudly instead.
      expect(tester.takeException(), isAssertionError);
    });

    testWidgets('delete sorts last, below the surface extras', (tester) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          maxInlineActions: 0,
          actions: [
            BulkAction(
              id: 'merge',
              icon: Icons.merge_type,
              label: 'Merge',
              onInvoke: () => BulkActionOutcome.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();

      // A divider keeps the destructive entry visually apart from the extras.
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      final mergeY = tester
          .getCenter(find.byKey(const ValueKey('selection_menu_merge')))
          .dy;
      final deleteY = tester
          .getCenter(find.byKey(const ValueKey('selection_delete')))
          .dy;
      expect(deleteY, greaterThan(mergeY));
    });

    testWidgets(
      'omits the overflow entirely when there is nothing to put in it',
      (tester) async {
        controller.enterImplicit('a');
        await tester.pumpWidget(
          testApp(
            locale: const Locale('en'),
            child: Scaffold(
              appBar: SelectionAppBar(
                controller: controller,
                selectableIds: const ['a', 'b', 'c'],
                actions: const [],
                shell: SelectionBarShell.appBar,
                onDelete: null,
              ),
              body: const SizedBox(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Omitted, not disabled: a surface with no true delete and no extras has
        // nothing to overflow, so the menu button itself must not render.
        expect(find.byKey(const ValueKey('selection_delete')), findsNothing);
        expect(find.byKey(const ValueKey('selection_overflow')), findsNothing);
        // The rest of the baseline still renders.
        expect(
          find.byKey(const ValueKey('selection_select_all')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('selection_deselect_all')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('selection_exit')), findsOneWidget);
      },
    );

    testWidgets('an extra below its minCount renders disabled', (tester) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          actions: [
            BulkAction(
              id: 'merge',
              icon: Icons.merge_type,
              label: 'Merge',
              minCount: 2,
              onInvoke: () => BulkActionOutcome.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_action_merge')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('an enabled extra invokes its callback', (tester) async {
      var invoked = false;
      controller.enterImplicit('a');
      controller.toggle('b');
      await tester.pumpWidget(
        host(
          actions: [
            BulkAction(
              id: 'merge',
              icon: Icons.merge_type,
              label: 'Merge',
              minCount: 2,
              onInvoke: () {
                invoked = true;
                return BulkActionOutcome.completed;
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();
      expect(invoked, isTrue);
    });

    testWidgets('an alwaysEnabled extra stays enabled at zero checked', (
      tester,
    ) async {
      controller.enterExplicit();
      await tester.pumpWidget(
        host(
          actions: [
            BulkAction(
              id: 'date_range',
              icon: Icons.date_range,
              label: 'By date range',
              alwaysEnabled: true,
              onInvoke: () => BulkActionOutcome.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final button = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_action_date_range')),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('extras beyond maxInlineActions move to the overflow', (
      tester,
    ) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          maxInlineActions: 1,
          actions: [
            BulkAction(
              id: 'one',
              icon: Icons.merge_type,
              label: 'One',
              onInvoke: () => BulkActionOutcome.completed,
            ),
            BulkAction(
              id: 'two',
              icon: Icons.ios_share,
              label: 'Two',
              onInvoke: () => BulkActionOutcome.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('selection_action_one')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('selection_action_two')), findsNothing);
      expect(find.byKey(const ValueKey('selection_overflow')), findsOneWidget);
    });

    testWidgets('an overflowed extra invokes its callback when chosen', (
      tester,
    ) async {
      var invoked = false;
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          maxInlineActions: 0,
          actions: [
            BulkAction(
              id: 'two',
              icon: Icons.ios_share,
              label: 'Two',
              onInvoke: () {
                invoked = true;
                return BulkActionOutcome.completed;
              },
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(invoked, isTrue);
    });

    testWidgets('the pane shell renders the same actions without an AppBar', (
      tester,
    ) async {
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(
          shell: SelectionBarShell.pane,
          actions: [
            BulkAction(
              id: 'merge',
              icon: Icons.merge_type,
              label: 'Merge',
              onInvoke: () => BulkActionOutcome.completed,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(
        find.byKey(const ValueKey('selection_action_merge')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('selection_exit')), findsOneWidget);

      // The pane shell hides delete behind the overflow too, so neither shell
      // offers a one-tap destructive control.
      expect(find.byKey(const ValueKey('selection_delete')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('selection_delete')), findsOneWidget);
    });
  });

  group('SelectionAppBar action outcomes', () {
    /// Puts the bar in an explicitly entered mode with one item checked, so
    /// nothing but the dispatch under test can end the mode: an explicit mode
    /// survives at zero checked, and one checked item enables every action.
    void enterWithOneChecked() {
      controller.enterExplicit();
      controller.toggle('a');
    }

    BulkAction merge(
      BulkActionOutcome outcome, {
      bool exitsSelectionOnComplete = true,
    }) => BulkAction(
      id: 'merge',
      icon: Icons.merge_type,
      label: 'Merge',
      exitsSelectionOnComplete: exitsSelectionOnComplete,
      onInvoke: () async => outcome,
    );

    testWidgets('a completed action leaves selection mode', (tester) async {
      enterWithOneChecked();
      await tester.pumpWidget(
        host(actions: [merge(BulkActionOutcome.completed)]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isFalse);
    });

    testWidgets('a cancelled action keeps the selection', (tester) async {
      enterWithOneChecked();
      await tester.pumpWidget(
        host(actions: [merge(BulkActionOutcome.cancelled)]),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();

      // Backing out of a dialog did nothing, so the selection the diver built
      // must still be there to act on.
      expect(controller.value.isActive, isTrue);
      expect(controller.value.checkedIds, {'a'});
    });

    testWidgets('a failed action keeps the selection for a retry', (
      tester,
    ) async {
      enterWithOneChecked();
      await tester.pumpWidget(host(actions: [merge(BulkActionOutcome.failed)]));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isTrue);
      expect(controller.value.checkedIds, {'a'});
    });

    testWidgets('an action that builds the selection does not end the mode', (
      tester,
    ) async {
      enterWithOneChecked();
      await tester.pumpWidget(
        host(
          actions: [
            merge(BulkActionOutcome.completed, exitsSelectionOnComplete: false),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isTrue);
    });

    testWidgets('a handler that throws keeps the selection', (tester) async {
      // A throw is not a reported outcome, so the contract has to hold
      // anyway: nothing completed, so the mode must survive and the diver
      // keeps the rows they picked. The error itself belongs to the log, not
      // to the zone, or it lands on whichever test happens to be running when
      // it surfaces.
      enterWithOneChecked();
      await tester.pumpWidget(
        host(
          actions: [
            BulkAction(
              id: 'merge',
              icon: Icons.merge_type,
              label: 'Merge',
              onInvoke: () async => throw StateError('merge blew up'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_action_merge')));
      await tester.pumpAndSettle();

      expect(controller.value.isActive, isTrue);
      expect(controller.value.checkedIds, {'a'});
      expect(
        tester.takeException(),
        isNull,
        reason: 'the failure is logged against the bar, not left to the zone',
      );
    });

    testWidgets('an overflow entry exits on the same rule as an inline icon', (
      tester,
    ) async {
      enterWithOneChecked();
      await tester.pumpWidget(
        host(
          maxInlineActions: 0,
          actions: [merge(BulkActionOutcome.completed)],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_menu_merge')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isFalse);
    });

    testWidgets('a completed delete leaves selection mode', (tester) async {
      enterWithOneChecked();
      await tester.pumpWidget(
        host(onDelete: () async => BulkActionOutcome.completed),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_delete')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isFalse);
    });

    testWidgets('a cancelled delete keeps the selection', (tester) async {
      enterWithOneChecked();
      await tester.pumpWidget(
        host(onDelete: () async => BulkActionOutcome.cancelled),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('selection_delete')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isTrue);
      expect(controller.value.checkedIds, {'a'});
    });
  });

  group('SelectionAppBar while rows are loading', () {
    void startLoading() => controller.pruneToSettled(
      const AsyncLoading<List<String>>(),
      (rows) => rows,
    );

    BulkAction extra({bool alwaysEnabled = false, VoidCallback? onRun}) =>
        BulkAction(
          id: alwaysEnabled ? 'by_date' : 'export',
          icon: Icons.ios_share,
          label: alwaysEnabled ? 'By date' : 'Export',
          alwaysEnabled: alwaysEnabled,
          onInvoke: () {
            onRun?.call();
            return BulkActionOutcome.completed;
          },
        );

    testWidgets('select all, extras and delete are disabled', (tester) async {
      controller.selectAll(const ['a']);
      startLoading();
      await tester.pumpWidget(
        host(actions: [extra(), extra(alwaysEnabled: true)]),
      );
      await tester.pumpAndSettle();

      IconButton button(String key) =>
          tester.widget<IconButton>(find.byKey(ValueKey(key)));
      expect(button('selection_select_all').onPressed, isNull);
      expect(button('selection_action_export').onPressed, isNull);
      expect(button('selection_action_by_date').onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      final delete = tester.widget<PopupMenuItem<String>>(
        find.byKey(const ValueKey('selection_delete')),
      );
      expect(delete.enabled, isFalse);
    });

    testWidgets('close and deselect all stay live', (tester) async {
      controller.selectAll(const ['a']);
      startLoading();
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('selection_deselect_all')));
      await tester.pumpAndSettle();
      expect(controller.value.checkedIds, isEmpty);
      await tester.tap(find.byKey(const ValueKey('selection_exit')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isFalse);
    });

    testWidgets('controls come back once the rows settle', (tester) async {
      controller.selectAll(const ['a']);
      startLoading();
      await tester.pumpWidget(host(actions: [extra()]));
      await tester.pumpAndSettle();

      controller.pruneToSettled(const AsyncData(['a', 'b']), (rows) => rows);
      await tester.pumpAndSettle();
      final selectAll = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_select_all')),
      );
      expect(selectAll.onPressed, isNotNull);
      final export = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_action_export')),
      );
      expect(export.onPressed, isNotNull);
    });

    testWidgets('a control painted before the rows unsettled runs nothing', (
      tester,
    ) async {
      var ran = 0;
      controller.selectAll(const ['a']);
      await tester.pumpWidget(host(actions: [extra(onRun: () => ran++)]));
      await tester.pumpAndSettle();
      final export = tester.widget<IconButton>(
        find.byKey(const ValueKey('selection_action_export')),
      );

      // The flag flips in a post-frame callback; a tap can land before the
      // bar repaints, so the handler from the settled frame must check too.
      startLoading();
      export.onPressed!();
      await tester.pumpAndSettle();
      expect(ran, 0);
      expect(controller.value.isActive, isTrue);
    });
  });

  // Issue #5188: on a phone the dive list asked for five inline extras, which
  // with the baseline controls and the overflow button is wider than the
  // screen, so the actions were laid over the close button and the title.
  group('SelectionAppBar on a narrow screen', () {
    List<BulkAction> fiveExtras() => [
      for (final id in const ['one', 'two', 'three', 'four', 'five'])
        BulkAction(
          id: id,
          icon: Icons.label_outline,
          label: 'Action $id',
          onInvoke: () => BulkActionOutcome.completed,
        ),
    ];

    void setWidth(WidgetTester tester, double width) {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }

    Rect rectOf(WidgetTester tester, Key key) =>
        tester.getRect(find.byKey(key));

    /// Every extra is reachable: inline, or as an entry in the overflow menu.
    Future<void> expectEveryExtraReachable(WidgetTester tester) async {
      final inline = [
        for (final id in const ['one', 'two', 'three', 'four', 'five'])
          if (find
              .byKey(ValueKey('selection_action_$id'))
              .evaluate()
              .isNotEmpty)
            id,
      ];
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      for (final id in const ['one', 'two', 'three', 'four', 'five']) {
        if (inline.contains(id)) continue;
        expect(
          find.byKey(ValueKey('selection_menu_$id')),
          findsOneWidget,
          reason: '$id is neither inline nor in the overflow menu',
        );
      }
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
    }

    for (final shell in SelectionBarShell.values) {
      testWidgets('${shell.name}: the controls fit beside the close button '
          'and the title at 360 dp', (tester) async {
        setWidth(tester, 360);
        controller.selectAll(const ['a', 'b', 'c']);
        await tester.pumpWidget(
          host(shell: shell, maxInlineActions: 5, actions: fiveExtras()),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final exit = rectOf(tester, const ValueKey('selection_exit'));
        final selectAll = rectOf(
          tester,
          const ValueKey('selection_select_all'),
        );
        final overflow = rectOf(tester, const ValueKey('selection_overflow'));
        final title = tester.getRect(find.text('3 selected'));

        expect(selectAll.left, greaterThanOrEqualTo(exit.right));
        expect(overflow.right, lessThanOrEqualTo(360));
        expect(title.left, greaterThanOrEqualTo(exit.right));
        expect(title.right, lessThanOrEqualTo(selectAll.left));
        expect(title.width, greaterThan(0));

        await expectEveryExtraReachable(tester);
      });

      testWidgets('${shell.name}: the close button ends selection with every '
          'row checked at 360 dp', (tester) async {
        setWidth(tester, 360);
        controller.selectAll(const ['a', 'b', 'c']);
        await tester.pumpWidget(
          host(shell: shell, maxInlineActions: 5, actions: fiveExtras()),
        );
        await tester.pumpAndSettle();

        // tap() hits whatever is painted on top, so an action laid over the
        // close button would swallow this tap.
        await tester.tap(find.byKey(const ValueKey('selection_exit')));
        await tester.pumpAndSettle();
        expect(controller.value.isActive, isFalse);
      });
    }

    testWidgets('the app bar leaves room for the side insets of a cutout', (
      tester,
    ) async {
      // A landscape phone whose cutout takes 150 dp on each side: the toolbar
      // inside the AppBar's SafeArea is 300 dp narrower than the bar.
      setWidth(tester, 660);
      tester.view.padding = const FakeViewPadding(left: 150, right: 150);
      addTearDown(tester.view.resetPadding);
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(host(maxInlineActions: 5, actions: fiveExtras()));
      await tester.pumpAndSettle();

      final exit = rectOf(tester, const ValueKey('selection_exit'));
      final selectAll = rectOf(tester, const ValueKey('selection_select_all'));
      final overflow = rectOf(tester, const ValueKey('selection_overflow'));
      expect(selectAll.left, greaterThanOrEqualTo(exit.right));
      expect(overflow.right, lessThanOrEqualTo(660 - 150));
      await tester.tap(find.byKey(const ValueKey('selection_exit')));
      await tester.pumpAndSettle();
      expect(controller.value.isActive, isFalse);
    });

    for (final shell in SelectionBarShell.values) {
      testWidgets('${shell.name}: the title is cut only when no extra is '
          'inline', (tester) async {
        // The rect alone says nothing in the pane, where the title fills its
        // Expanded slot, so compare the text's own width with its slot.
        controller.selectAll(const ['a', 'b', 'c']);
        for (final width in const <double>[280, 320, 360, 412, 480, 600, 800]) {
          setWidth(tester, width);
          await tester.pumpWidget(
            host(shell: shell, maxInlineActions: 5, actions: fiveExtras()),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'at $width dp');

          final anyInline = find
              .byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith(
                      'selection_action_',
                    ),
              )
              .evaluate()
              .isNotEmpty;
          if (!anyInline) continue;
          final title = find.text('3 selected');
          expect(
            tester
                .renderObject<RenderParagraph>(title)
                .getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(tester.getRect(title).width),
            reason: 'an extra is inline at $width dp while the title is cut',
          );
        }
      });
    }

    testWidgets('a large text size is measured at the app bar title clamp', (
      tester,
    ) async {
      // AppBar draws its title at no more than 1.34x. Measured at the full
      // 2x, '3 selected' would claim room the toolbar never gives it and
      // push extras that fit into the menu.
      setWidth(tester, 800);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(host(maxInlineActions: 5, actions: fiveExtras()));
      await tester.pumpAndSettle();
      for (final id in const ['one', 'two', 'three', 'four', 'five']) {
        expect(find.byKey(ValueKey('selection_action_$id')), findsOneWidget);
      }
      final exit = rectOf(tester, const ValueKey('selection_exit'));
      final selectAll = rectOf(tester, const ValueKey('selection_select_all'));
      expect(selectAll.left, greaterThanOrEqualTo(exit.right));
      expect(
        tester.getRect(find.text('3 selected')).right,
        lessThanOrEqualTo(selectAll.left),
      );
    });

    testWidgets('select all on a paged list keeps the inline split', (
      tester,
    ) async {
      // The loaded page holds 3 rows; Select all reaches 15,000. Measured
      // for the page alone, the title would grow by two digits after it and
      // push inline extras into the menu (Copilot on #5202).
      setWidth(tester, 700);
      controller.enterImplicit('a');
      await tester.pumpWidget(
        host(maxInlineActions: 5, actions: fiveExtras(), hasUnloadedRows: true),
      );
      await tester.pumpAndSettle();
      int inlineCount() => [
        for (final id in const ['one', 'two', 'three', 'four', 'five'])
          if (find
              .byKey(ValueKey('selection_action_$id'))
              .evaluate()
              .isNotEmpty)
            id,
      ].length;
      final before = inlineCount();

      controller.selectAll([for (var i = 0; i < 15000; i++) 'id$i']);
      await tester.pumpAndSettle();
      expect(find.text('15000 selected'), findsOneWidget);
      expect(inlineCount(), before);
    });

    testWidgets('a wide screen still shows every requested extra inline', (
      tester,
    ) async {
      setWidth(tester, 1200);
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(host(maxInlineActions: 5, actions: fiveExtras()));
      await tester.pumpAndSettle();
      for (final id in const ['one', 'two', 'three', 'four', 'five']) {
        expect(find.byKey(ValueKey('selection_action_$id')), findsOneWidget);
      }
    });

    testWidgets('maxInlineActions stays the upper bound on a wide screen', (
      tester,
    ) async {
      setWidth(tester, 1200);
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(host(maxInlineActions: 2, actions: fiveExtras()));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('selection_action_two')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('selection_action_three')),
        findsNothing,
      );
    });

    testWidgets('a very narrow pane keeps the baseline controls and the menu '
        'on screen', (tester) async {
      setWidth(tester, 240);
      controller.selectAll(const ['a', 'b', 'c']);
      await tester.pumpWidget(
        host(
          shell: SelectionBarShell.pane,
          maxInlineActions: 5,
          actions: fiveExtras(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        rectOf(tester, const ValueKey('selection_overflow')).right,
        lessThanOrEqualTo(240),
      );
      // Squeezed, the count shrinks on one line rather than wrapping.
      final title = tester.renderObject<RenderParagraph>(
        find.text('3 selected'),
      );
      expect(title.size.height, title.getMinIntrinsicHeight(double.infinity));
      await expectEveryExtraReachable(tester);
    });
  });
}
