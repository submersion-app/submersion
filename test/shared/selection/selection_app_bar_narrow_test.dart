import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  const sevenIds = [
    'combine',
    'compare',
    'export',
    'edit',
    'range',
    'trip',
    'rules',
  ];

  /// Seven extras, as many as the dive list offers.
  List<BulkAction> sevenActions() => [
    for (final id in sevenIds)
      BulkAction(
        id: id,
        icon: Icons.star,
        label: 'Action $id',
        onInvoke: () => BulkActionOutcome.completed,
      ),
  ];

  Future<void> pumpBar(
    WidgetTester tester, {
    required double width,
    SelectionBarShell shell = SelectionBarShell.appBar,
    int maxInlineActions = 5,
    List<BulkAction>? actions,
    FutureOr<BulkActionOutcome> Function()? onDelete,
    bool withDelete = true,
    Locale locale = const Locale('en'),
    double textScale = 1,
    MaterialTapTargetSize? tapTargetSize,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);

    final bar = SelectionAppBar(
      controller: controller,
      selectableIds: const ['a', 'b', 'c'],
      actions: actions ?? sevenActions(),
      shell: shell,
      onDelete: withDelete
          ? onDelete ?? () => BulkActionOutcome.completed
          : null,
      maxInlineActions: maxInlineActions,
    );
    await tester.pumpWidget(
      testApp(
        locale: locale,
        child: Builder(
          builder: (context) {
            final theme = Theme.of(context);
            return Theme(
              data: tapTargetSize == null
                  ? theme
                  : theme.copyWith(materialTapTargetSize: tapTargetSize),
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(textScale)),
                child: shell == SelectionBarShell.appBar
                    ? Scaffold(appBar: bar, body: const SizedBox())
                    : Scaffold(body: Column(children: [bar])),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Every control rendered in the bar, left to right.
  List<Finder> barControls() => [
    find.byKey(const ValueKey('selection_exit')),
    find.byKey(const ValueKey('selection_select_all')),
    find.byKey(const ValueKey('selection_deselect_all')),
    for (final id in sevenIds) find.byKey(ValueKey('selection_action_$id')),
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

  bool titleTruncated(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

  /// The title renders whole, without an ellipsis.
  void expectTitleWhole(WidgetTester tester, String text) {
    expect(titleTruncated(tester, text), isFalse, reason: '"$text" truncated');
  }

  List<String> inlineIds(WidgetTester tester) => [
    for (final id in sevenIds)
      if (tester.any(find.byKey(ValueKey('selection_action_$id')))) id,
  ];

  for (final width in const [320.0, 360.0, 412.0]) {
    testWidgets('app bar at ${width.toInt()} dp keeps every control on screen '
        'and apart', (tester) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await pumpBar(tester, width: width);
      expectNoOverlapAndOnScreen(tester, width);
      // An extra never takes the title's room: the title is cut short only
      // when the baseline controls alone leave too little.
      if (titleTruncated(tester, '3 selected')) {
        expect(inlineIds(tester), isEmpty);
      }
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

  testWidgets('the title sits between the close button and the controls', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 360);
    final title = tester.getRect(find.text('3 selected'));
    final exit = tester.getRect(find.byKey(const ValueKey('selection_exit')));
    final selectAll = tester.getRect(
      find.byKey(const ValueKey('selection_select_all')),
    );
    expect(title.left, greaterThanOrEqualTo(exit.right));
    expect(title.right, lessThanOrEqualTo(selectAll.left));
  });

  // The test font draws every glyph a full em wide, so these widths are wider
  // than a phone's; what matters is that extras yield to a longer title.
  testWidgets('a longer translation keeps the whole count beside extras', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 700, locale: const Locale('de'));
    expectNoOverlapAndOnScreen(tester, 700);
    expect(inlineIds(tester), isNotEmpty);
    expectTitleWhole(tester, '3 ausgewählt');
  });

  testWidgets('a larger text scale keeps the whole count beside extras', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 700, textScale: 1.3);
    expectNoOverlapAndOnScreen(tester, 700);
    expect(inlineIds(tester), isNotEmpty);
    expectTitleWhole(tester, '3 selected');
  });

  testWidgets('extras squeezed out of the bar are offered in the overflow', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(tester, width: 360);
    final inline = inlineIds(tester);
    expect(inline.length, lessThan(5));

    await tester.tap(find.byKey(const ValueKey('selection_overflow')));
    await tester.pumpAndSettle();
    for (final id in sevenIds) {
      if (inline.contains(id)) continue;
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
    expect(inlineIds(tester), sevenIds.take(5));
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

  // At 370 dp the pane holds one extra beside 40 dp desktop controls but not
  // beside 48 dp touch ones.
  testWidgets('shrink-wrapped desktop targets keep an inline extra in a '
      'narrow pane', (tester) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(
      tester,
      width: 370,
      shell: SelectionBarShell.pane,
      maxInlineActions: 1,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    expect(inlineIds(tester), ['combine']);
    expectNoOverlapAndOnScreen(tester, 370);
  });

  testWidgets('padded touch targets move that extra to the overflow', (
    tester,
  ) async {
    controller.selectAll(const ['a', 'b', 'c']);
    await pumpBar(
      tester,
      width: 370,
      shell: SelectionBarShell.pane,
      maxInlineActions: 1,
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    expect(inlineIds(tester), isEmpty);
    expectNoOverlapAndOnScreen(tester, 370);
  });

  group('a surface without delete', () {
    List<BulkAction> twoActions() => [
      for (final id in const ['combine', 'compare'])
        BulkAction(
          id: id,
          icon: Icons.star,
          label: 'Action $id',
          onInvoke: () => BulkActionOutcome.completed,
        ),
    ];

    testWidgets('shows every extra inline and no overflow when they fit', (
      tester,
    ) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await pumpBar(
        tester,
        width: 600,
        actions: twoActions(),
        withDelete: false,
      );
      expect(inlineIds(tester), ['combine', 'compare']);
      expect(find.byKey(const ValueKey('selection_overflow')), findsNothing);
    });

    testWidgets('moves extras to an overflow when they do not fit', (
      tester,
    ) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await pumpBar(
        tester,
        width: 320,
        actions: twoActions(),
        withDelete: false,
      );
      expect(inlineIds(tester), isEmpty);
      expect(find.byKey(const ValueKey('selection_overflow')), findsOneWidget);
      expectNoOverlapAndOnScreen(tester, 320);
    });
  });

  group('a destructive extra in the overflow', () {
    List<BulkAction> mixedActions() => [
      BulkAction(
        id: 'unlink',
        icon: Icons.link_off,
        label: 'Unlink',
        isDestructive: true,
        onInvoke: () => BulkActionOutcome.completed,
      ),
      BulkAction(
        id: 'share',
        icon: Icons.share,
        label: 'Share',
        onInvoke: () => BulkActionOutcome.completed,
      ),
    ];

    Future<void> openMenu(WidgetTester tester) async {
      controller.selectAll(const ['a', 'b', 'c']);
      await pumpBar(
        tester,
        width: 320,
        actions: mixedActions(),
        withDelete: false,
      );
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
    }

    testWidgets('sorts after the benign entries, behind a divider', (
      tester,
    ) async {
      await openMenu(tester);
      final share = tester.getRect(
        find.byKey(const ValueKey('selection_menu_share')),
      );
      final unlink = tester.getRect(
        find.byKey(const ValueKey('selection_menu_unlink')),
      );
      expect(unlink.top, greaterThan(share.bottom));
      expect(find.byType(PopupMenuDivider), findsOneWidget);
    });

    testWidgets('renders in the error colour', (tester) async {
      await openMenu(tester);
      final context = tester.element(find.text('Unlink'));
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const ValueKey('selection_menu_unlink')),
          matching: find.byType(Icon),
        ),
      );
      expect(icon.color, Theme.of(context).colorScheme.error);
    });

    testWidgets('greys out when the selection does not allow it', (
      tester,
    ) async {
      controller.enterExplicit();
      await pumpBar(
        tester,
        width: 320,
        actions: mixedActions(),
        withDelete: false,
      );
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      final context = tester.element(find.text('Unlink'));
      final icon = tester.widget<Icon>(
        find.descendant(
          of: find.byKey(const ValueKey('selection_menu_unlink')),
          matching: find.byType(Icon),
        ),
      );
      expect(icon.color, Theme.of(context).disabledColor);
    });
  });
}
