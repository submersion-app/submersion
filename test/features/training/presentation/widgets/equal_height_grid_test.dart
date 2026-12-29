import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/training/presentation/widgets/equal_height_grid.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(width, 844),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    ),
  );
}

Widget _cell(String key, String text) =>
    Card(key: ValueKey(key), child: Text(text));

void main() {
  testWidgets('cells in a row share the tallest one\'s height', (tester) async {
    await _pump(
      tester,
      EqualHeightGrid(
        children: [
          _cell('short', 'Rot'),
          _cell('long', 'Schwarz-weiss kariertes Wassersportgebiet ' * 3),
        ],
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    final short = tester.getRect(find.byKey(const ValueKey('short')));
    final tall = tester.getRect(find.byKey(const ValueKey('long')));
    expect(short.height, tall.height);
    expect(short.top, tall.top);
  });

  testWidgets('the grid puts two in a row on a phone, more on desktop', (
    tester,
  ) async {
    final cells = [for (var i = 0; i < 4; i++) _cell('t$i', 'Flag $i')];
    await _pump(tester, EqualHeightGrid(children: cells));
    Rect at(int i) => tester.getRect(find.byKey(ValueKey('t$i')));
    expect(at(1).top, at(0).top);
    expect(at(2).top, greaterThan(at(0).top));

    await _pump(tester, EqualHeightGrid(children: cells), width: 1280);
    expect(at(3).top, at(0).top);
  });
}
