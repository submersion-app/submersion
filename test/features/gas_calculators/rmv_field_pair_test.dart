import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/gas_calculators/presentation/widgets/rmv/rmv_field_pair.dart';

void main() {
  Future<bool> sideBySide(
    WidgetTester tester, {
    required double width,
    TextScaler scaler = TextScaler.noScaling,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: scaler),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const RmvFieldPair(
                first: SizedBox(height: 50, key: Key('first')),
                second: SizedBox(height: 50, key: Key('second')),
              ),
            ),
          ),
        ),
      ),
    );
    return tester.getTopLeft(find.byKey(const Key('first'))).dy ==
        tester.getTopLeft(find.byKey(const Key('second'))).dy;
  }

  testWidgets('sits side by side when there is room', (tester) async {
    expect(await sideBySide(tester, width: 400), isTrue);
    expect(await sideBySide(tester, width: 360), isFalse);
  });

  testWidgets('stacks at large text', (tester) async {
    for (final scaler in [
      const TextScaler.linear(2),
      const _NonlinearScaler(),
    ]) {
      expect(await sideBySide(tester, width: 400, scaler: scaler), isFalse);
      expect(await sideBySide(tester, width: 800, scaler: scaler), isTrue);
    }
  });
}

/// Android 14's large-text curve in miniature: 2x at body sizes, fading to
/// 1x by 100, so a layout width scaled like a font barely moves.
class _NonlinearScaler extends TextScaler {
  const _NonlinearScaler();

  @override
  double scale(double fontSize) =>
      fontSize >= 100 ? fontSize : fontSize * (2 - fontSize / 100);

  @override
  double get textScaleFactor => 2;
}
