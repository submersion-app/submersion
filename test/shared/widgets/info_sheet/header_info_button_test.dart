import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../helpers/test_app.dart';

InfoContent _content(BuildContext context) =>
    const InfoContent(title: 'Results', summary: 'What the tiles show.');

void main() {
  testWidgets('HeaderInfoButton takes the height it is given', (tester) async {
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: HeaderInfoButton(title: 'Results', content: _content),
        ),
      ),
    );

    final size = tester.getSize(find.byType(HeaderInfoButton));
    expect(size, const Size(48, 24));
  });

  testWidgets('HeaderInfoButton opens the sheet from its centre', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: HeaderInfoButton(title: 'Results', content: _content),
        ),
      ),
    );

    await tester.tap(find.byType(HeaderInfoButton));
    await tester.pumpAndSettle();
    expect(find.text('What the tiles show.'), findsOneWidget);
  });

  // The icon sits flush with the slot's end, so a header's icon lines up with
  // the card's content edge instead of floating 15 px inside it (#5242).
  testWidgets('HeaderInfoButton draws its icon flush with the slot end', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: HeaderInfoButton(title: 'Results', content: _content),
        ),
      ),
    );

    final slot = tester.getRect(find.byType(HeaderInfoButton));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(icon.right, moreOrLessEquals(slot.right));
    expect(icon.center.dy, moreOrLessEquals(slot.center.dy));
  });

  testWidgets('HeaderInfoButton keeps the icon at the end of a narrow slot', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: HeaderInfoButton(
            title: 'Results',
            content: _content,
            width: 29,
            height: 40,
          ),
        ),
      ),
    );

    final slot = tester.getRect(find.byType(HeaderInfoButton));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(slot.size, const Size(29, 40));
    expect(icon.right, moreOrLessEquals(slot.right));
  });

  testWidgets('HeaderInfoButton mirrors its icon to the slot start in Arabic', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('ar'),
        child: const Center(
          child: HeaderInfoButton(title: 'Results', content: _content),
        ),
      ),
    );

    final slot = tester.getRect(find.byType(HeaderInfoButton));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(icon.left, moreOrLessEquals(slot.left));
  });

  testWidgets('HeaderInfoButton opens the sheet from its icon', (tester) async {
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: HeaderInfoButton(title: 'Results', content: _content),
        ),
      ),
    );

    await tester.tapAt(tester.getCenter(find.byIcon(Icons.info_outline)));
    await tester.pumpAndSettle();
    expect(find.text('What the tiles show.'), findsOneWidget);
  });

  // The button sits at the slot's end; a tap at the slot's start still opens
  // the sheet instead of reaching the row behind it.
  testWidgets('HeaderInfoButton answers a tap anywhere in its slot', (
    tester,
  ) async {
    var rowTaps = 0;
    await tester.pumpWidget(
      testApp(
        child: Center(
          child: GestureDetector(
            onTap: () => rowTaps++,
            child: const HeaderInfoButton(title: 'Results', content: _content),
          ),
        ),
      ),
    );

    final slot = tester.getRect(find.byType(HeaderInfoButton));
    await tester.tapAt(slot.centerLeft + const Offset(2, 0));
    await tester.pumpAndSettle();
    expect(find.text('What the tiles show.'), findsOneWidget);
    expect(rowTaps, 0);
  });

  // A control after the icon: the slot keeps the gap, and a tap in it opens
  // the sheet rather than reaching the row behind (the header's toggle).
  testWidgets('HeaderInfoButton keeps an end gap that answers taps', (
    tester,
  ) async {
    var rowTaps = 0;
    await tester.pumpWidget(
      testApp(
        child: Center(
          child: GestureDetector(
            onTap: () => rowTaps++,
            child: const HeaderInfoButton(
              title: 'Results',
              content: _content,
              endGap: 16,
            ),
          ),
        ),
      ),
    );

    final slot = tester.getRect(find.byType(HeaderInfoButton));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(slot.width, 64);
    expect(icon.right, moreOrLessEquals(slot.right - 16));

    await tester.tapAt(Offset(icon.right + 8, icon.center.dy));
    await tester.pumpAndSettle();
    expect(find.text('What the tiles show.'), findsOneWidget);
    expect(rowTaps, 0);
  });

  testWidgets('a centred HeaderInfoButton keeps its icon mid-slot', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: HeaderInfoButton(
            title: 'Results',
            content: _content,
            width: 40,
            height: 40,
            centred: true,
          ),
        ),
      ),
    );

    final slot = tester.getRect(find.byType(HeaderInfoButton));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(icon.center.dx, moreOrLessEquals(slot.center.dx));
  });

  test('endAlignedWidth ends the icon where a centred one left off', () {
    // An 18 px icon centred in a 40 px box ends 11 px before the box's end.
    expect(HeaderInfoButton.endAlignedWidth(40), 29);
    expect(HeaderInfoButton.endAlignedWidth(48), 33);
  });

  testWidgets('InfoCorner without info adds nothing', (tester) async {
    const tiles = SizedBox(key: Key('tiles'), width: 300, height: 120);
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: InfoCorner(title: 'Results', child: tiles),
        ),
      ),
    );

    expect(find.byType(InfoButton), findsNothing);
    expect(tester.getSize(find.byType(InfoCorner)), const Size(300, 120));
  });

  testWidgets('InfoCorner puts the icon in the top-right corner', (
    tester,
  ) async {
    const tiles = SizedBox(key: Key('tiles'), width: 300, height: 120);
    await tester.pumpWidget(
      testApp(
        child: const Center(
          child: InfoCorner(title: 'Results', info: _content, child: tiles),
        ),
      ),
    );

    final grid = tester.getRect(find.byKey(const Key('tiles')));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(tester.getSize(find.byType(InfoCorner)), const Size(300, 120));
    expect(icon.right, lessThanOrEqualTo(grid.right));
    expect(grid.right - icon.right, lessThan(24));
    expect(icon.top - grid.top, lessThan(16));
  });

  testWidgets('InfoCorner mirrors to the top-left in Arabic', (tester) async {
    const tiles = SizedBox(key: Key('tiles'), width: 300, height: 120);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('ar'),
        child: const Center(
          child: InfoCorner(title: 'Results', info: _content, child: tiles),
        ),
      ),
    );

    final grid = tester.getRect(find.byKey(const Key('tiles')));
    final icon = tester.getRect(find.byIcon(Icons.info_outline));
    expect(icon.left - grid.left, lessThan(24));
  });
}
