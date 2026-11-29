import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/selection/selection_bar_budget.dart';

void main() {
  group('SelectionBarBudget.inlineCount', () {
    // 100 dp reserved, 50 dp per control: select all and deselect all take
    // 100 dp, the overflow button another 50.
    const budget = SelectionBarBudget(controlWidth: 50, reservedWidth: 100);

    int count(
      double width, {
      int maxInline = 5,
      int actionCount = 7,
      bool hasDelete = true,
    }) => budget.inlineCount(
      width: width,
      maxInline: maxInline,
      actionCount: actionCount,
      hasDelete: hasDelete,
    );

    test('never exceeds maxInline or the number of actions', () {
      expect(count(10000), 5);
      expect(count(10000, actionCount: 2), 2);
      expect(count(10000, maxInline: 0), 0);
    });

    test('an unbounded width keeps the surface wish', () {
      expect(count(double.infinity), 5);
    });

    test('fills the room left after the fixed parts and the overflow', () {
      // 100 reserved + 3 controls = 250; 150 left = three extras.
      expect(count(400), 3);
      expect(count(449), 3);
      expect(count(450), 4);
    });

    test('returns zero when the fixed parts already fill the bar', () {
      expect(count(250), 0);
      expect(count(120), 0);
    });

    test('without delete, skips the overflow slot when everything fits', () {
      // Two extras: 100 + 2 * 50 + 2 * 50 = 300 without an overflow button.
      expect(count(300, actionCount: 2, hasDelete: false), 2);
      // One dp short: an overflow appears, and with it room for one extra.
      expect(count(299, actionCount: 2, hasDelete: false), 0);
      expect(count(350, actionCount: 2, hasDelete: false), 2);
    });

    test('without delete, budgets the overflow once an extra spills', () {
      // maxInline below the action count: the overflow renders anyway.
      expect(count(300, maxInline: 2, actionCount: 3, hasDelete: false), 1);
    });
  });

  group('SelectionBarBudget.controlWidthOf', () {
    test('a padded tap target is the minimum interactive size', () {
      final theme = ThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );
      expect(
        SelectionBarBudget.controlWidthOf(theme),
        kMinInteractiveDimension,
      );
    });

    test('a shrink-wrapped tap target is the bare button', () {
      final theme = ThemeData(
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
      expect(SelectionBarBudget.controlWidthOf(theme), 40);
    });
  });

  testWidgets('the app bar budget follows the AppBarTheme', (tester) async {
    late SelectionBarBudget plain;
    late SelectionBarBudget themed;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            plain = SelectionBarBudget.appBar(context, '3 selected');
            return Theme(
              data: Theme.of(context).copyWith(
                appBarTheme: const AppBarTheme(
                  leadingWidth: 72,
                  titleSpacing: 24,
                  actionsPadding: EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
              child: Builder(
                builder: (context) {
                  themed = SelectionBarBudget.appBar(context, '3 selected');
                  return const SizedBox();
                },
              ),
            );
          },
        ),
      ),
    );
    // leading +16, spacing +2 * 8, padding +16.
    expect(themed.reservedWidth - plain.reservedWidth, 48);
  });
}
