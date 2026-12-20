import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_row.dart';

/// A panel stand-in as tall as [height] says, which can change later.
class _Sized extends StatelessWidget {
  final ValueNotifier<double> height;
  final String label;

  const _Sized(this.label, this.height);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: height,
    builder: (context, h, _) => ColoredBox(
      color: Colors.teal,
      child: SizedBox(height: h, child: Text(label)),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  List<Widget> children, {
  List<int>? flexes,
  double maxHeight = 180,
  double width = 1212,
  double gap = 12,
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Directionality(
      textDirection: direction,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: HomePanelRow(
              flexes: flexes ?? [for (final _ in children) 1],
              gap: gap,
              maxHeight: maxHeight,
              children: children,
            ),
          ),
        ],
      ),
    ),
  );
}

double _height(WidgetTester tester, String label) => tester
    .getSize(
      find.ancestor(of: find.text(label), matching: find.byType(ColoredBox)),
    )
    .height;

void main() {
  testWidgets('a row of short panels closes up to the tallest (#5818)', (
    tester,
  ) async {
    await _pump(tester, [
      _Sized('a', ValueNotifier(60)),
      _Sized('b', ValueNotifier(100)),
    ]);
    expect(tester.getSize(find.byType(HomePanelRow)).height, 100);
    expect(_height(tester, 'a'), 100, reason: 'panels in a row line up');
    expect(_height(tester, 'b'), 100);
  });

  testWidgets('a panel that fills holds the row at its full height', (
    tester,
  ) async {
    await _pump(tester, [
      _Sized('a', ValueNotifier(60)),
      const SizedBox.expand(child: ColoredBox(color: Colors.red)),
    ]);
    expect(tester.getSize(find.byType(HomePanelRow)).height, 180);
    expect(_height(tester, 'a'), 180);
  });

  testWidgets('content taller than the row is held to its full height', (
    tester,
  ) async {
    await _pump(tester, [_Sized('a', ValueNotifier(400))]);
    expect(tester.getSize(find.byType(HomePanelRow)).height, 180);
  });

  testWidgets('widths follow the flexes after the gaps', (tester) async {
    await _pump(
      tester,
      [_Sized('a', ValueNotifier(60)), _Sized('b', ValueNotifier(60))],
      flexes: [4, 8],
    );
    final a = tester.getRect(find.text('a'));
    final b = tester.getRect(find.text('b'));
    expect(a.left, 0);
    expect(a.width, closeTo(400, 0.01));
    expect(b.left, closeTo(412, 0.01));
    expect(b.width, closeTo(800, 0.01));
  });

  testWidgets('right to left puts the first panel on the right', (
    tester,
  ) async {
    await _pump(
      tester,
      [_Sized('a', ValueNotifier(60)), _Sized('b', ValueNotifier(60))],
      flexes: [4, 8],
      direction: TextDirection.rtl,
    );
    final a = tester.getRect(find.text('a'));
    final b = tester.getRect(find.text('b'));
    expect(a.right, closeTo(1212, 0.01));
    expect(b.left, closeTo(0, 0.01));
  });

  group('a panel whose content changes re-measures the row', () {
    testWidgets('the shorter panel grows', (tester) async {
      final a = ValueNotifier<double>(100);
      final b = ValueNotifier<double>(40);
      await _pump(tester, [_Sized('a', a), _Sized('b', b)]);
      expect(tester.getSize(find.byType(HomePanelRow)).height, 100);
      b.value = 150;
      await tester.pump();
      expect(tester.getSize(find.byType(HomePanelRow)).height, 150);
      expect(_height(tester, 'a'), 150);
    });

    testWidgets('the tallest panel shrinks', (tester) async {
      final a = ValueNotifier<double>(120);
      final b = ValueNotifier<double>(40);
      await _pump(tester, [_Sized('a', a), _Sized('b', b)]);
      a.value = 70;
      await tester.pump();
      expect(tester.getSize(find.byType(HomePanelRow)).height, 70);
      expect(_height(tester, 'b'), 70);
    });

    testWidgets('a panel over the cap shrinks below it', (tester) async {
      // b is stretched to the full height here, exactly; the row must still
      // hear when a, the panel holding it there, shrinks.
      final a = ValueNotifier<double>(400);
      final b = ValueNotifier<double>(40);
      await _pump(tester, [_Sized('a', a), _Sized('b', b)]);
      expect(tester.getSize(find.byType(HomePanelRow)).height, 180);
      a.value = 50;
      await tester.pump();
      expect(tester.getSize(find.byType(HomePanelRow)).height, 50);
      expect(_height(tester, 'b'), 50);
    });

    testWidgets('a lone panel grows from short', (tester) async {
      final a = ValueNotifier<double>(30);
      await _pump(tester, [_Sized('a', a)]);
      a.value = 90;
      await tester.pump();
      expect(tester.getSize(find.byType(HomePanelRow)).height, 90);
    });
  });

  testWidgets('a rebuild with new settings lays the row out again', (
    tester,
  ) async {
    final children = [
      _Sized('a', ValueNotifier(300)),
      _Sized('b', ValueNotifier(300)),
    ];
    await _pump(tester, children);
    final row = tester.renderObject(find.byType(HomePanelRow));
    expect(_height(tester, 'a'), 180);

    await _pump(
      tester,
      children,
      flexes: const [1, 2],
      gap: 0,
      maxHeight: 50,
      direction: TextDirection.rtl,
    );
    expect(
      tester.renderObject(find.byType(HomePanelRow)),
      same(row),
      reason: 'the render object is updated, not replaced',
    );
    expect(tester.getSize(find.byType(HomePanelRow)).height, 50);
    expect(_height(tester, 'a'), 50);
    final a = tester.getRect(
      find.ancestor(of: find.text('a'), matching: find.byType(ColoredBox)),
    );
    expect(a.width, 404, reason: 'a third of the width with no gap');
    expect(a.left, 808, reason: 'the first panel sits on the right');
  });

  testWidgets('a tap reaches the panel it lands on', (tester) async {
    var tapped = '';
    await _pump(tester, [
      GestureDetector(
        onTap: () => tapped = 'a',
        child: _Sized('a', ValueNotifier(60)),
      ),
      GestureDetector(
        onTap: () => tapped = 'b',
        child: _Sized('b', ValueNotifier(60)),
      ),
    ]);
    await tester.tap(find.text('b'));
    expect(tapped, 'b');
  });
}
