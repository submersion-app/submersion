import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/drag_select_grid_view.dart';

import '../../support/haptics_recorder.dart';

void main() {
  Widget buildTestGrid({
    int itemCount = 12,
    List<int>? items,
    Set<int> initialSelection = const {},
    ValueChanged<Set<int>>? onSelectionChanged,
    ValueChanged<bool>? onSelectionModeChanged,
    bool startInSelectionMode = false,
    bool exitOnEmptySelection = true,
    ValueChanged<int?>? onItemPressHover,
    ValueChanged<int>? onItemTap,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: DragSelectGridView<int>(
          items: items ?? List.generate(itemCount, (i) => i),
          initialSelection: initialSelection,
          startInSelectionMode: startInSelectionMode,
          exitOnEmptySelection: exitOnEmptySelection,
          onItemPressHover: onItemPressHover,
          onItemTap: onItemTap,
          onSelectionChanged: onSelectionChanged ?? (_) {},
          onSelectionModeChanged: onSelectionModeChanged ?? (_) {},
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemBuilder: (context, item, isSelected) {
            return Container(
              key: ValueKey('item_$item'),
              color: isSelected ? Colors.blue : Colors.grey,
              child: Center(child: Text('$item')),
            );
          },
        ),
      ),
    );
  }

  group('DragSelectGridView', () {
    testWidgets('renders all items', (tester) async {
      await tester.pumpWidget(buildTestGrid(itemCount: 8));
      for (var i = 0; i < 8; i++) {
        expect(find.text('$i'), findsOneWidget);
      }
    });

    testWidgets('shows initial selection', (tester) async {
      await tester.pumpWidget(
        buildTestGrid(
          itemCount: 4,
          initialSelection: {0, 2},
          startInSelectionMode: true,
        ),
      );
      // Items 0 and 2 should be blue (selected), 1 and 3 grey
      final item0 = tester.widget<Container>(
        find.byKey(const ValueKey('item_0')),
      );
      expect(item0.color, Colors.blue);
      final item1 = tester.widget<Container>(
        find.byKey(const ValueKey('item_1')),
      );
      expect(item1.color, Colors.grey);
    });

    testWidgets('long press does not enter selection mode', (tester) async {
      bool? selectionModeChangedTo;
      Set<int> selection = {};
      await tester.pumpWidget(
        buildTestGrid(
          onSelectionModeChanged: (active) => selectionModeChangedTo = active,
          onSelectionChanged: (s) => selection = s,
        ),
      );

      await tester.longPress(find.text('0'));
      await tester.pumpAndSettle();

      expect(selectionModeChangedTo, isNull);
      expect(selection, isEmpty);
    });

    testWidgets('long press inside selection mode checks the anchor', (
      tester,
    ) async {
      Set<int> selection = {};
      await tester.pumpWidget(
        buildTestGrid(
          initialSelection: {1},
          startInSelectionMode: true,
          onSelectionChanged: (s) => selection = s,
        ),
      );

      await tester.longPress(find.text('3'));
      await tester.pumpAndSettle();

      // The drag anchor joins the selection rather than replacing it, so an
      // accidental hold cannot wipe out what the user already checked.
      expect(selection, containsAll(<int>[1, 3]));
    });

    testWidgets('tap toggles selection when in selection mode', (tester) async {
      Set<int> selection = {};
      await tester.pumpWidget(
        buildTestGrid(
          initialSelection: {0},
          startInSelectionMode: true,
          onSelectionChanged: (s) => selection = s,
        ),
      );

      // Tap item 2 to select it
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      expect(selection, contains(2));

      // Tap item 0 to deselect it
      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();
      expect(selection.contains(0), isFalse);
    });

    testWidgets('tap passes through when not in selection mode', (
      tester,
    ) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DragSelectGridView<int>(
              items: List.generate(4, (i) => i),
              initialSelection: const {},
              onSelectionChanged: (_) {},
              onSelectionModeChanged: (_) {},
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
              ),
              onItemTap: (index) => tapped = true,
              itemBuilder: (context, item, isSelected) {
                return Container(
                  key: ValueKey('item_$item'),
                  color: Colors.grey,
                  child: Center(child: Text('$item')),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('exits selection mode when selection becomes empty', (
      tester,
    ) async {
      bool selectionModeActive = true;
      await tester.pumpWidget(
        buildTestGrid(
          initialSelection: {0},
          startInSelectionMode: true,
          onSelectionModeChanged: (active) => selectionModeActive = active,
          onSelectionChanged: (_) {},
        ),
      );

      // Deselect the only selected item
      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();
      expect(selectionModeActive, isFalse);
    });

    testWidgets('stays in selection mode at empty when told not to exit', (
      tester,
    ) async {
      // Surfaces that hand mode ownership to a SelectionController need the
      // grid to stop deciding on its own: an explicitly entered mode has to
      // survive at zero checked, and the grid cannot know how it was entered.
      bool? reportedMode;
      Set<int> selection = {0};
      await tester.pumpWidget(
        buildTestGrid(
          initialSelection: {0},
          startInSelectionMode: true,
          exitOnEmptySelection: false,
          onSelectionModeChanged: (active) => reportedMode = active,
          onSelectionChanged: (s) => selection = s,
        ),
      );

      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();

      expect(selection, isEmpty, reason: 'the item must still be unchecked');
      expect(
        reportedMode,
        isNull,
        reason: 'the grid must not announce an exit it was told not to make',
      );

      // Still in selection mode, so a tap toggles rather than passing through.
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(selection, {1});
    });
  });

  // Issue #5217: outside selection mode a touch long press reports the item
  // under the finger, so a surface can mark it the way a mouse hover does.
  group('press hover', () {
    /// Holds past the long-press timeout so the press is accepted.
    Future<void> hold(WidgetTester tester) =>
        tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));

    Offset centerOf(WidgetTester tester, int item) =>
        tester.getCenter(find.byKey(ValueKey('item_$item')));

    testWidgets('a touch long press reports the item, sweeping reports each '
        'new item, lifting reports null', (tester) async {
      final reported = <int?>[];
      final tapped = <int>[];
      await tester.pumpWidget(
        buildTestGrid(onItemPressHover: reported.add, onItemTap: tapped.add),
      );

      final finger = await tester.startGesture(centerOf(tester, 1));
      await hold(tester);
      await finger.moveTo(centerOf(tester, 2));
      await tester.pump();
      await finger.moveTo(centerOf(tester, 6));
      await tester.pump();
      await finger.up();
      await tester.pump();

      expect(reported, [1, 2, 6, null]);
      expect(tapped, isEmpty, reason: 'a press must not open the item');
    });

    testWidgets('moving over a gap or off the grid reports nothing new', (
      tester,
    ) async {
      final reported = <int?>[];
      // One row of four, so the lower half of the window is off the grid.
      await tester.pumpWidget(
        buildTestGrid(itemCount: 4, onItemPressHover: reported.add),
      );
      final first = tester.getRect(find.byKey(const ValueKey('item_0')));
      final second = tester.getRect(find.byKey(const ValueKey('item_1')));

      final finger = await tester.startGesture(first.center);
      await hold(tester);
      await finger.moveTo(
        Offset((first.right + second.left) / 2, first.center.dy),
      );
      await tester.pump();
      await finger.moveTo(Offset(first.center.dx, first.bottom + 150));
      await tester.pump();
      expect(reported, [0], reason: 'the press stays on the last item');

      await finger.up();
      await tester.pump();
      expect(reported, [0, null]);
    });

    testWidgets('a cancelled pointer ends the press with null', (tester) async {
      final reported = <int?>[];
      await tester.pumpWidget(buildTestGrid(onItemPressHover: reported.add));

      final finger = await tester.startGesture(centerOf(tester, 3));
      await hold(tester);
      await finger.cancel();
      await tester.pump();

      expect(reported, [3, null]);
    });

    testWidgets('disposing the grid mid-press reports null after the frame', (
      tester,
    ) async {
      final reported = <int?>[];
      final phases = <SchedulerPhase>[];
      await tester.pumpWidget(
        buildTestGrid(
          onItemPressHover: (index) {
            reported.add(index);
            phases.add(SchedulerBinding.instance.schedulerPhase);
          },
        ),
      );

      final finger = await tester.startGesture(centerOf(tester, 0));
      await hold(tester);
      await tester.pumpWidget(const SizedBox());

      expect(reported, [0, null]);
      // A listener may write state, which the build and teardown phase
      // (persistentCallbacks) forbids.
      expect(phases.last, SchedulerPhase.postFrameCallbacks);
      await finger.up();
    });

    testWidgets('entering selection mode mid-press ends the press with null', (
      tester,
    ) async {
      final reported = <int?>[];
      await tester.pumpWidget(buildTestGrid(onItemPressHover: reported.add));

      final finger = await tester.startGesture(centerOf(tester, 1));
      await hold(tester);
      await tester.pumpWidget(
        buildTestGrid(
          startInSelectionMode: true,
          onItemPressHover: reported.add,
        ),
      );
      await tester.pump();

      expect(reported, [1, null]);
      await finger.up();
      await tester.pump();
      expect(reported, [1, null], reason: 'the lift ends nothing twice');
    });

    testWidgets('removing the pressed item mid-press ends the press with '
        'null', (tester) async {
      final reported = <int?>[];
      await tester.pumpWidget(
        buildTestGrid(itemCount: 4, onItemPressHover: reported.add),
      );

      final finger = await tester.startGesture(centerOf(tester, 3));
      await hold(tester);
      await tester.pumpWidget(
        buildTestGrid(itemCount: 3, onItemPressHover: reported.add),
      );
      await tester.pump();

      expect(reported, [3, null]);
      await finger.up();
    });

    testWidgets('removing an item before the pressed one reports the index '
        'again, for the item now under the finger', (tester) async {
      final reported = <int?>[];
      await tester.pumpWidget(
        buildTestGrid(items: [0, 1, 2], onItemPressHover: reported.add),
      );

      final finger = await tester.startGesture(centerOf(tester, 1));
      await hold(tester);
      // Item 0 leaves; index 1 now shows item 2, not the pressed item 1.
      await tester.pumpWidget(
        buildTestGrid(items: [1, 2], onItemPressHover: reported.add),
      );
      await tester.pump();
      expect(reported, [1, 1]);

      await finger.up();
      await tester.pump();
      expect(reported, [1, 1, null]);
    });

    testWidgets('a new value at the pressed index keeps the press and '
        'reports the index again', (tester) async {
      final reported = <int?>[];
      await tester.pumpWidget(
        buildTestGrid(items: [0, 1, 2], onItemPressHover: reported.add),
      );

      final finger = await tester.startGesture(centerOf(tester, 1));
      await hold(tester);
      await tester.pumpWidget(
        buildTestGrid(items: [0, 7, 2], onItemPressHover: reported.add),
      );
      await tester.pump();
      expect(reported, [1, 1], reason: 'no null: the finger never lifted');

      await finger.up();
      await tester.pump();
      expect(reported, [1, 1, null]);
    });

    testWidgets('a second finger neither ends nor takes over the press', (
      tester,
    ) async {
      final reported = <int?>[];
      await tester.pumpWidget(buildTestGrid(onItemPressHover: reported.add));

      final first = await tester.startGesture(centerOf(tester, 1), pointer: 1);
      await hold(tester);
      expect(reported, [1]);

      // A brush that drags at once: its long press is cancelled.
      final brush = await tester.startGesture(centerOf(tester, 6), pointer: 2);
      await brush.moveBy(const Offset(0, 40));
      await hold(tester);
      // A hold of its own on another item.
      final other = await tester.startGesture(centerOf(tester, 8), pointer: 3);
      await hold(tester);
      await other.up();
      await brush.up();
      await tester.pump();
      expect(reported, [1], reason: 'the first finger is still down');

      await first.moveTo(centerOf(tester, 2));
      await tester.pump();
      await first.up();
      await tester.pump();
      expect(reported, [1, 2, null]);
    });

    testWidgets('entering selection mode keeps every item mounted', (
      tester,
    ) async {
      await tester.pumpWidget(buildTestGrid(onItemPressHover: (_) {}));
      final before = tester.element(find.byKey(const ValueKey('item_0')));

      await tester.pumpWidget(
        buildTestGrid(startInSelectionMode: true, onItemPressHover: (_) {}),
      );

      expect(
        tester.element(find.byKey(const ValueKey('item_0'))),
        same(before),
        reason: 'a remount would reload every thumbnail',
      );
    });

    testWidgets('dropping the callback mid-press tells the old one null', (
      tester,
    ) async {
      final reported = <int?>[];
      await tester.pumpWidget(buildTestGrid(onItemPressHover: reported.add));

      final finger = await tester.startGesture(centerOf(tester, 2));
      await hold(tester);
      await tester.pumpWidget(buildTestGrid());
      await tester.pump();

      expect(reported, [2, null]);
      await finger.up();
    });

    testWidgets('a press adds no long-press action for a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(buildTestGrid(onItemPressHover: (_) {}));

      expect(
        tester.getSemantics(find.byKey(const ValueKey('item_0'))),
        isNot(isSemantics(hasLongPressAction: true)),
      );
      semantics.dispose();
    });

    testWidgets('a mouse hold still taps and reports no press', (tester) async {
      final reported = <int?>[];
      final tapped = <int>[];
      await tester.pumpWidget(
        buildTestGrid(onItemPressHover: reported.add, onItemTap: tapped.add),
      );

      final mouse = await tester.startGesture(
        centerOf(tester, 2),
        kind: PointerDeviceKind.mouse,
      );
      await hold(tester);
      await mouse.up();
      await tester.pump();

      expect(reported, isEmpty);
      expect(tapped, [2]);
    });

    testWidgets('a drag that starts on an item before the timeout reports '
        'nothing', (tester) async {
      final reported = <int?>[];
      await tester.pumpWidget(buildTestGrid(onItemPressHover: reported.add));

      final finger = await tester.startGesture(centerOf(tester, 0));
      await finger.moveBy(const Offset(0, 40));
      await hold(tester);
      await finger.up();
      await tester.pump();

      expect(reported, isEmpty);
    });

    testWidgets('selection mode keeps range-selecting and reports no press', (
      tester,
    ) async {
      final reported = <int?>[];
      Set<int> selection = {};
      await tester.pumpWidget(
        buildTestGrid(
          startInSelectionMode: true,
          onItemPressHover: reported.add,
          onSelectionChanged: (s) => selection = s,
        ),
      );

      final finger = await tester.startGesture(centerOf(tester, 0));
      await hold(tester);
      await finger.moveTo(centerOf(tester, 2));
      await tester.pump();
      await finger.up();
      await tester.pump();

      expect(reported, isEmpty);
      expect(selection, {0, 1, 2});
    });
  });

  group('haptics (issue #5715)', () {
    Offset centerOf(WidgetTester tester, int item) =>
        tester.getCenter(find.byKey(ValueKey('item_$item')));

    Widget scoped(Widget app, {required bool enabled}) =>
        HapticsScope(enabled: enabled, child: app);

    testWidgets('a range drag confirms its anchor and ticks as it grows', (
      tester,
    ) async {
      final recorded = recordHaptics();
      await tester.pumpWidget(
        scoped(buildTestGrid(startInSelectionMode: true), enabled: true),
      );

      final finger = await tester.startGesture(centerOf(tester, 0));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await finger.moveTo(centerOf(tester, 1));
      await tester.pump();
      await finger.moveTo(centerOf(tester, 2));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();

      expect(recorded, [Haptic.medium, Haptic.selection, Haptic.selection]);
    });

    testWidgets('a press sweep ticks on each new item', (tester) async {
      final recorded = recordHaptics();
      await tester.pumpWidget(
        scoped(buildTestGrid(onItemPressHover: (_) {}), enabled: true),
      );

      final finger = await tester.startGesture(centerOf(tester, 1));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await finger.moveTo(centerOf(tester, 2));
      await tester.pump();
      await finger.up();
      await tester.pump();

      expect(recorded, [Haptic.selection, Haptic.selection]);
    });

    testWidgets('the setting turned off keeps the grid silent', (tester) async {
      final recorded = recordHaptics();
      await tester.pumpWidget(
        scoped(buildTestGrid(startInSelectionMode: true), enabled: false),
      );

      final finger = await tester.startGesture(centerOf(tester, 0));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await finger.moveTo(centerOf(tester, 2));
      await tester.pump();
      await finger.up();
      await tester.pumpAndSettle();

      expect(recorded, isEmpty);
    });
  });
}
