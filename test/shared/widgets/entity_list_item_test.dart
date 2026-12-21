import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/entity_list_item.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget item, {
    CardThemeData? cardTheme,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(cardTheme: cardTheme),
      home: Scaffold(body: item),
    ),
  );

  EdgeInsetsGeometry? marginOf(WidgetTester tester) => tester
      .widget<Container>(
        find
            .ancestor(of: find.byType(Card), matching: find.byType(Container))
            .first,
      )
      .margin;

  group('card layouts', () {
    testWidgets('detailed keeps the 16 by 4 card margin', (tester) async {
      await pump(tester, const EntityListItem(child: Text('row')));
      expect(
        marginOf(tester),
        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      );
    });

    testWidgets('compact keeps the 16 by 2 card margin', (tester) async {
      await pump(
        tester,
        const EntityListItem(
          layout: EntityListItemLayout.compact,
          child: Text('row'),
        ),
      );
      expect(
        marginOf(tester),
        const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      );
    });

    testWidgets('a given margin replaces the default', (tester) async {
      await pump(
        tester,
        const EntityListItem(margin: EdgeInsets.all(3), child: Text('row')),
      );
      expect(marginOf(tester), const EdgeInsets.all(3));
    });

    testWidgets('keeps the theme card colour unless given one', (tester) async {
      await pump(tester, const EntityListItem(child: Text('row')));
      expect(tester.widget<Card>(find.byType(Card)).color, isNull);

      await pump(
        tester,
        const EntityListItem(color: Colors.amber, child: Text('row')),
      );
      expect(tester.widget<Card>(find.byType(Card)).color, Colors.amber);
    });

    testWidgets('the ink follows the theme card shape', (tester) async {
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      );
      await pump(
        tester,
        const EntityListItem(child: Text('row')),
        cardTheme: CardThemeData(shape: shape),
      );
      expect(tester.widget<InkWell>(find.byType(InkWell)).customBorder, shape);
    });

    testWidgets('falls back to 12 px corners without a theme shape', (
      tester,
    ) async {
      await pump(tester, const EntityListItem(child: Text('row')));
      expect(
        tester.widget<InkWell>(find.byType(InkWell)).customBorder,
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      );
    });

    testWidgets('pads the content inside the ink', (tester) async {
      await pump(
        tester,
        const EntityListItem(padding: EdgeInsets.all(7), child: Text('row')),
      );
      final padding = tester.widget<Padding>(
        find
            .ancestor(of: find.text('row'), matching: find.byType(Padding))
            .first,
      );
      expect(padding.padding, const EdgeInsets.all(7));
      expect(
        find.ancestor(of: find.byType(Padding), matching: find.byType(InkWell)),
        findsWidgets,
      );
    });

    testWidgets('a child that owns its ink gets no InkWell', (tester) async {
      await pump(
        tester,
        EntityListItem(
          ownsInk: false,
          child: ListTile(title: const Text('row'), onTap: () {}),
        ),
      );
      expect(
        find.ancestor(
          of: find.byType(ListTile),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );
      expect(find.byType(Card), findsOneWidget);
    });

    testWidgets('wrapInk sits between the card and the ink', (tester) async {
      await pump(
        tester,
        EntityListItem(
          wrapInk: (ink) => ColoredBox(
            key: const ValueKey('stripe'),
            color: Colors.red,
            child: ink,
          ),
          child: const Text('row'),
        ),
      );
      final stripe = find.byKey(const ValueKey('stripe'));
      expect(
        find.descendant(of: find.byType(Card), matching: stripe),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stripe, matching: find.byType(InkWell)),
        findsOneWidget,
      );
    });
  });

  group('footer (#5869)', () {
    const footerKey = ValueKey('footer');

    testWidgets('sits inside the card, below the row and outside its ink', (
      tester,
    ) async {
      var taps = 0;
      await pump(
        tester,
        EntityListItem(
          onTap: () => taps++,
          footer: const SizedBox(key: footerKey, height: 40),
          child: const Text('row'),
        ),
      );
      final footer = find.byKey(footerKey);
      expect(
        find.descendant(of: find.byType(Card), matching: footer),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byType(InkWell), matching: footer),
        findsNothing,
      );
      expect(
        tester.getTopLeft(footer).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('row')).dy),
      );

      await tester.tap(footer);
      expect(taps, 0);
      await tester.tap(find.text('row'));
      expect(taps, 1);
    });

    testWidgets('the fill marks the row, not the whole card', (tester) async {
      await pump(
        tester,
        const EntityListItem(
          color: Colors.amber,
          footer: SizedBox(key: footerKey, height: 40),
          child: Text('row'),
        ),
      );
      expect(tester.widget<Card>(find.byType(Card)).color, isNull);
      final fill = tester.widget<Ink>(
        find.ancestor(of: find.byType(InkWell), matching: find.byType(Ink)),
      );
      expect((fill.decoration as BoxDecoration?)?.color, Colors.amber);
    });

    testWidgets('clips the card so the footer keeps its corners', (
      tester,
    ) async {
      await pump(
        tester,
        const EntityListItem(
          footer: SizedBox(key: footerKey, height: 40),
          child: Text('row'),
        ),
      );
      expect(
        tester.widget<Card>(find.byType(Card)).clipBehavior,
        Clip.antiAlias,
      );
    });

    testWidgets('the row ink is square, since the card clips its corners', (
      tester,
    ) async {
      // The row ends mid-card: rounded ink would curve in above the footer.
      await pump(
        tester,
        const EntityListItem(
          footer: SizedBox(key: footerKey, height: 40),
          child: Text('row'),
        ),
      );
      expect(tester.widget<InkWell>(find.byType(InkWell)).customBorder, isNull);
    });

    testWidgets('a row with no footer keeps its card as it was', (
      tester,
    ) async {
      await pump(
        tester,
        const EntityListItem(color: Colors.amber, child: Text('row')),
      );
      final card = tester.widget<Card>(find.byType(Card));
      expect(card.color, Colors.amber);
      expect(card.clipBehavior, isNull);
      expect(find.byType(Ink), findsNothing);
    });
  });

  group('dense layout', () {
    testWidgets('a flat row with a hairline divider and no card', (
      tester,
    ) async {
      await pump(
        tester,
        const EntityListItem(
          layout: EntityListItemLayout.dense,
          color: Colors.amber,
          child: Text('row'),
        ),
      );
      expect(find.byType(Card), findsNothing);
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.byType(InkWell),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = box.decoration as BoxDecoration;
      final scheme = Theme.of(tester.element(find.text('row'))).colorScheme;
      expect(decoration.color, Colors.amber);
      expect(
        (decoration.border! as Border).bottom,
        BorderSide(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
          width: 0.5,
        ),
      );
    });

    testWidgets('pads 16 by 10 by default', (tester) async {
      await pump(
        tester,
        const EntityListItem(
          layout: EntityListItemLayout.dense,
          child: Text('row'),
        ),
      );
      final padding = tester.widget<Padding>(
        find
            .ancestor(of: find.text('row'), matching: find.byType(Padding))
            .first,
      );
      expect(
        padding.padding,
        const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      );
    });
  });

  group('taps and semantics', () {
    testWidgets('forwards tap, double tap and long press', (tester) async {
      final calls = <String>[];
      await pump(
        tester,
        EntityListItem(
          onTap: () => calls.add('tap'),
          onLongPress: () => calls.add('long'),
          child: const SizedBox(width: 200, height: 60, child: Text('row')),
        ),
      );
      await tester.tap(find.text('row'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.longPress(find.text('row'));
      expect(calls, ['tap', 'long']);
    });

    testWidgets('a double tap reaches onDoubleTap', (tester) async {
      var doubleTaps = 0;
      await pump(
        tester,
        EntityListItem(
          onDoubleTap: () => doubleTaps++,
          child: const SizedBox(width: 200, height: 60),
        ),
      );
      await tester.tap(find.byType(EntityListItem));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.byType(EntityListItem));
      await tester.pumpAndSettle();
      expect(doubleTaps, 1);
    });

    testWidgets('one button node with the label and selected flag', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        EntityListItem(
          semanticsLabel: 'Ras Mohammed',
          selected: true,
          onTap: () {},
          child: const Text('row'),
        ),
      );
      expect(
        tester.getSemantics(find.byType(InkWell)),
        matchesSemantics(
          label: 'Ras Mohammed\nrow',
          isButton: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasFocusAction: true,
          isFocusable: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('a child that owns its ink reads as a labelled ListTile card', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      // The shape every ListTile list drew before the shared frame.
      await pump(
        tester,
        Semantics(
          label: 'Rescue Diver',
          child: Card(
            child: ListTile(title: const Text('row'), onTap: () {}),
          ),
        ),
      );
      final before = tester
          .getSemantics(find.bySemanticsLabel(RegExp('^Rescue Diver')))
          .getSemanticsData();

      await pump(
        tester,
        EntityListItem(
          ownsInk: false,
          semanticsLabel: 'Rescue Diver',
          child: ListTile(title: const Text('row'), onTap: () {}),
        ),
      );
      final after = tester
          .getSemantics(find.bySemanticsLabel(RegExp('^Rescue Diver')))
          .getSemanticsData();
      expect(after.label, before.label);
      expect(after.flagsCollection, before.flagsCollection);
      expect(after.actions, before.actions);
      handle.dispose();
    });

    testWidgets('addSemantics false declares no button of its own', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        const EntityListItem(
          addSemantics: false,
          semanticsLabel: 'ignored',
          child: Text('row'),
        ),
      );
      final node = tester.getSemantics(find.text('row'));
      expect(node.label, isNot(contains('ignored')));
      expect(node.flagsCollection.isButton, isFalse);
      handle.dispose();
    });
  });

  test('a child that owns the ink takes the gestures too', () {
    // The frame builds no InkWell for such a child, so a callback handed to
    // the frame would never fire.
    void open() {}
    expect(
      () =>
          EntityListItem(ownsInk: false, onTap: open, child: const Text('row')),
      throwsAssertionError,
    );
    expect(
      () => EntityListItem(
        ownsInk: false,
        onDoubleTap: open,
        child: const Text('row'),
      ),
      throwsAssertionError,
    );
    expect(
      () => EntityListItem(
        ownsInk: false,
        onLongPress: open,
        child: const Text('row'),
      ),
      throwsAssertionError,
    );
  });
}
