import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/cylinder_block.dart';

import '../../../../helpers/l10n_test_helpers.dart';

const _figure = Key('figure');
const _detail = Key('detail');
const _trailing = Key('trailing');
const _block = Key('block');

Future<void> _pump(
  WidgetTester tester, {
  required double width,
  double textScale = 1,
  double? figureWidth,
}) async {
  await tester.pumpWidget(
    // The gas pill names air in the app's language (#5764), so the block
    // needs the app's localizations.
    localizedMaterialApp(
      locale: const Locale('en'),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: CylinderBlock(
                key: _block,
                figure: const SizedBox(key: _figure, width: 100, height: 120),
                figureWidth: figureWidth,
                icon: Icons.circle,
                title: 'Diluent',
                subtitle: const [Text('Diluent role')],
                gasMix: const GasMix(o2: 21),
                gasLabel: 'Gas Air',
                // Takes all the width it is given, so its rect shows the
                // room the details get.
                details: const [
                  SizedBox(key: _detail, width: double.infinity, height: 10),
                ],
                trailing: const SizedBox(key: _trailing, width: 96, height: 48),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('on a wide card', () {
    testWidgets('the details sit beside the figure', (tester) async {
      await _pump(tester, width: 700);

      expect(
        tester.getTopLeft(find.byKey(_detail)).dx,
        greaterThan(tester.getTopRight(find.byKey(_figure)).dx),
      );
    });

    testWidgets('the menu is on the title line, not beside the details', (
      tester,
    ) async {
      await _pump(tester, width: 700);

      // The details run to the block's edge: the menu takes no width there.
      expect(
        tester.getTopRight(find.byKey(_detail)).dx,
        tester.getTopRight(find.byKey(_block)).dx,
      );
      // The menu ends the title line.
      expect(
        tester.getTopRight(find.byKey(_trailing)).dx,
        tester.getTopRight(find.byKey(_block)).dx,
      );
      expect(
        tester.getBottomLeft(find.byKey(_trailing)).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Diluent role')).dy),
      );
    });
  });

  group('on a narrow card', () {
    testWidgets('the details run under the figure at the full width', (
      tester,
    ) async {
      await _pump(tester, width: 320);

      final detail = tester.getRect(find.byKey(_detail));
      final block = tester.getRect(find.byKey(_block));
      expect(
        detail.top,
        greaterThanOrEqualTo(tester.getBottomLeft(find.byKey(_figure)).dy),
      );
      expect(detail.left, block.left);
      expect(detail.right, block.right);
    });

    testWidgets('the menu sits under the title, beside the figure', (
      tester,
    ) async {
      await _pump(tester, width: 320);

      final figure = tester.getRect(find.byKey(_figure));
      final trailing = tester.getRect(find.byKey(_trailing));
      // In the room beside the tall figure, so the title keeps the whole
      // column rather than sharing it with the controls.
      expect(trailing.left, greaterThan(figure.right));
      expect(
        trailing.top,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.text('Diluent role')).dy,
        ),
      );
      expect(
        tester.getTopLeft(find.text('Diluent')).dx,
        greaterThan(figure.right),
      );
    });

    testWidgets('a large text size stacks the details on a wider card too', (
      tester,
    ) async {
      await _pump(tester, width: 700, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byKey(_detail)).dx,
        tester.getTopLeft(find.byKey(_block)).dx,
      );
    });
  });

  // Every row of the card takes the widest figure's width, so the details
  // start at one x on every row (issue #5805).
  group('with a shared figure width', () {
    testWidgets('the details start after the shared width', (tester) async {
      await _pump(tester, width: 700, figureWidth: 150);

      final block = tester.getTopLeft(find.byKey(_block)).dx;
      expect(tester.getTopLeft(find.byKey(_detail)).dx, block + 150 + 12);
    });

    testWidgets('a smaller figure keeps its own size', (tester) async {
      await _pump(tester, width: 700, figureWidth: 150);

      expect(tester.getSize(find.byKey(_figure)).width, 100);
      expect(
        tester.getTopLeft(find.byKey(_figure)).dx,
        tester.getTopLeft(find.byKey(_block)).dx,
      );
    });

    testWidgets('the shared width is held to the figure\'s share', (
      tester,
    ) async {
      await _pump(tester, width: 700, figureWidth: 500);

      final block = tester.getTopLeft(find.byKey(_block)).dx;
      expect(
        tester.getTopLeft(find.byKey(_detail)).dx,
        block + 700 * 0.45 + 12,
      );
    });

    testWidgets('a narrow card puts the title after the shared width', (
      tester,
    ) async {
      await _pump(tester, width: 320, figureWidth: 130);

      final block = tester.getTopLeft(find.byKey(_block)).dx;
      expect(tester.getTopLeft(find.byIcon(Icons.circle)).dx, block + 130 + 12);
    });

    testWidgets('right to left keeps the column at the start', (tester) async {
      await tester.pumpWidget(
        localizedMaterialApp(
          locale: const Locale('en'),
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 700,
                  child: CylinderBlock(
                    key: _block,
                    figure: SizedBox(key: _figure, width: 100, height: 120),
                    figureWidth: 150,
                    icon: Icons.circle,
                    title: 'Diluent',
                    gasMix: GasMix(o2: 21),
                    gasLabel: 'Gas Air',
                    details: [
                      SizedBox(
                        key: _detail,
                        width: double.infinity,
                        height: 10,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final block = tester.getTopRight(find.byKey(_block)).dx;
      expect(tester.getTopRight(find.byKey(_figure)).dx, block);
      expect(tester.getTopRight(find.byKey(_detail)).dx, block - 150 - 12);
    });
  });
}
