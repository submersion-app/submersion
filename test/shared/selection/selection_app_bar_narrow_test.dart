import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';

import '../../helpers/test_app.dart';

/// The bar on a phone-width screen (issue #5188): inline extras that do not
/// fit move into the overflow menu instead of sliding over the close button
/// and the title.
void main() {
  late SelectionController controller;

  setUp(() => controller = SelectionController());
  tearDown(() => controller.dispose());

  /// Seven extras, as many as the dive list offers.
  List<BulkAction> sevenActions() => [
    for (final (id, icon) in const [
      ('combine', Icons.merge_type),
      ('compare', Icons.view_in_ar),
      ('export', Icons.upload),
      ('edit', Icons.edit),
      ('range', Icons.date_range),
      ('trip', Icons.card_travel),
      ('rules', Icons.rule),
    ])
      BulkAction(
        id: id,
        icon: icon,
        label: 'Action $id',
        onInvoke: () => BulkActionOutcome.completed,
      ),
  ];

  Future<void> pumpBar(
    WidgetTester tester, {
    required double width,
    SelectionBarShell shell = SelectionBarShell.appBar,
    int maxInlineActions = 5,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);

    final bar = SelectionAppBar(
      controller: controller,
      selectableIds: const ['a', 'b', 'c'],
      actions: sevenActions(),
      shell: shell,
      onDelete: () => BulkActionOutcome.completed,
      maxInlineActions: maxInlineActions,
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: shell == SelectionBarShell.appBar
            ? Scaffold(appBar: bar, body: const SizedBox())
            : Scaffold(body: Column(children: [bar])),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Keys of every control rendered in the bar, left to right.
  List<Finder> barControls() => [
    find.byKey(const ValueKey('selection_exit')),
    find.byKey(const ValueKey('selection_select_all')),
    find.byKey(const ValueKey('selection_deselect_all')),
    for (final id in const [
      'combine',
      'compare',
      'export',
      'edit',
      'range',
      'trip',
      'rules',
    ])
      find.byKey(ValueKey('selection_action_$id')),
    find.byKey(const ValueKey('selection_overflow')),
  ];

  void expectNoOverlapAndOnScreen(WidgetTester tester, double width) {
    final rects = [
      for (final finder in barControls())
        if (tester.any(finder)) tester.getRect(finder),
    ];
    for (final rect in rects) {
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(width));
    }
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        expect(
          rects[i].overlaps(rects[j]),
          isFalse,
          reason: 'controls $i and $j overlap: ${rects[i]} / ${rects[j]}',
        );
      }
    }
  }

  for (final width in const [320.0, 360.0, 412.0]) {
    testWidgets('app bar at ${width.toInt()} dp keeps every control on screen '
        'and apart', (tester) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await pumpBar(tester, width: width);
      expectNoOverlapAndOnScreen(tester, width);
      expect(find.text('3 selected'), findsOneWidget);
    });
  }

  testWidgets('the close button ends selection mode on a phone', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 360);
    await tester.tap(find.byKey(const ValueKey('selection_exit')));
    await tester.pumpAndSettle();
    expect(controller.value.isActive, isFalse);
  });

  testWidgets('the title keeps room beside the controls on a phone', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 360);
    final title = tester.getRect(find.text('3 selected'));
    final exit = tester.getRect(find.byKey(const ValueKey('selection_exit')));
    final selectAll = tester.getRect(
      find.byKey(const ValueKey('selection_select_all')),
    );
    expect(title.width, greaterThan(0));
    expect(title.left, greaterThanOrEqualTo(exit.right));
    expect(title.right, lessThanOrEqualTo(selectAll.left));
  });

  testWidgets('extras squeezed out of the bar are offered in the overflow', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 360);
    final inlineIds = [
      for (final id in const ['combine', 'compare', 'export', 'edit', 'range'])
        if (tester.any(find.byKey(ValueKey('selection_action_$id')))) id,
    ];
    expect(inlineIds.length, lessThan(5));

    await tester.tap(find.byKey(const ValueKey('selection_overflow')));
    await tester.pumpAndSettle();
    for (final id in const [
      'combine',
      'compare',
      'export',
      'edit',
      'range',
      'trip',
      'rules',
    ]) {
      if (inlineIds.contains(id)) continue;
      expect(
        find.byKey(ValueKey('selection_menu_$id')),
        findsOneWidget,
        reason: '$id is neither inline nor in the overflow',
      );
    }
  });

  testWidgets('a wide window still shows up to maxInlineActions inline', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 1200);
    for (final id in const ['combine', 'compare', 'export', 'edit', 'range']) {
      expect(find.byKey(ValueKey('selection_action_$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('selection_action_trip')), findsNothing);
  });

  testWidgets('the pane shell fits a narrow pane without overflowing', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(
      tester,
      width: 300,
      shell: SelectionBarShell.pane,
      maxInlineActions: 3,
    );
    expect(tester.takeException(), isNull);
    expectNoOverlapAndOnScreen(tester, 300);
  });
}
