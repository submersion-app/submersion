import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/record_list_chevron.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/tracks/presentation/widgets/track_list_card.dart';
import 'package:submersion/shared/widgets/record_list_card.dart';

/// A track entry looks and reacts like a dive entry (#4101): the shared
/// card, its highlight fill, and the dive card's text colours.
void main() {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0077B6),
    brightness: Brightness.dark,
  );

  Future<RecordCardColors?> pump(
    WidgetTester tester, {
    required bool highlighted,
    bool picked = false,
    VoidCallback? onTap,
  }) async {
    RecordCardColors? received;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(colorScheme: scheme),
        home: Scaffold(
          body: TrackListCard(
            highlighted: highlighted,
            onTap: onTap ?? () {},
            builder: (colors) {
              received = colors;
              return ListTile(
                selected: picked,
                leading: const Icon(Icons.route),
                title: Text(
                  'Wreck dive',
                  style: TextStyle(color: colors.primaryText),
                ),
                subtitle: const Text('r1.csv'),
              );
            },
          ),
        ),
      ),
    );
    return received;
  }

  Color? textColor(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).text.style?.color;

  Color? cardColor(WidgetTester tester) =>
      tester.widget<Material>(find.byKey(TrackListCard.surfaceKey)).color;

  testWidgets('at rest the entry is a flat row with a chevron', (tester) async {
    final colors = await pump(tester, highlighted: false);
    final expected = RecordCardColors.forFill(scheme, null);

    // A flat row with a divider, like every entity list (#5542).
    expect(find.byType(Card), findsNothing);
    expect(find.byType(RecordListChevron), findsOneWidget);
    expect(cardColor(tester), Colors.transparent);
    expect(textColor(tester, 'Wreck dive'), expected.primaryText);
    expect(textColor(tester, 'r1.csv'), expected.secondaryText);
    expect(colors?.accent, expected.accent);
  });

  testWidgets('a highlighted entry takes the dive list selection fill', (
    tester,
  ) async {
    final colors = await pump(tester, highlighted: true);
    final fill = recordCardSelectionFill(scheme);
    final expected = RecordCardColors.forFill(scheme, fill);

    expect(cardColor(tester), fill);
    expect(textColor(tester, 'Wreck dive'), expected.primaryText);
    expect(colors?.accent, expected.accent);
  });

  testWidgets('a live pick shows as the fill alone, as on a dive entry', (
    tester,
  ) async {
    await pump(tester, highlighted: true, picked: true);
    final expected = RecordCardColors.forFill(
      scheme,
      recordCardSelectionFill(scheme),
    );

    expect(textColor(tester, 'Wreck dive'), expected.primaryText);
    expect(textColor(tester, 'r1.csv'), expected.secondaryText);
    expect(
      IconTheme.of(tester.element(find.byIcon(Icons.route))).color,
      expected.secondaryText,
    );
  });

  testWidgets('the tile inside takes the shared row padding', (tester) async {
    await pump(tester, highlighted: false);
    final tile = tester.getRect(find.byType(ListTile));
    final leading = tester.getRect(find.byIcon(Icons.route));
    expect(leading.left - tile.left, Spacing.s16);
  });

  testWidgets('the card takes the tap, not the tile inside it', (tester) async {
    var taps = 0;
    await pump(tester, highlighted: false, onTap: () => taps++);

    await tester.tap(find.text('Wreck dive'));
    await tester.pumpAndSettle();

    expect(taps, 1);
    expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
  });

  testWidgets('a mouse over the tile inside gets the click cursor', (
    tester,
  ) async {
    await pump(tester, highlighted: false);

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      pointer: 1,
    );
    addTearDown(gesture.removePointer);
    await gesture.addPointer(location: tester.getCenter(find.text('r1.csv')));
    await tester.pump();

    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.click,
    );
  });

  group('selected state for assistive technology', () {
    Future<SemanticsNode> cardSemantics(
      WidgetTester tester, {
      required bool highlighted,
      required bool picked,
    }) async {
      await pump(tester, highlighted: highlighted, picked: picked);
      // The card's own InkWell: the tile inside has no tap of its own.
      return tester.getSemantics(
        find.descendant(
          of: find.byType(TrackListCard),
          matching: find.byWidgetPredicate(
            (w) => w is InkWell && w.onTap != null,
          ),
        ),
      );
    }

    testWidgets('the live pick is announced as a selected button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final node = await cardSemantics(tester, highlighted: true, picked: true);
      expect(
        node,
        isSemantics(isButton: true, isSelected: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('the entry merely last opened is filled but not selected', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final node = await cardSemantics(
        tester,
        highlighted: true,
        picked: false,
      );
      expect(
        node,
        isSemantics(isButton: true, isSelected: false, hasTapAction: true),
      );
      handle.dispose();
    });
  });
}
