import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/deco_calculator/presentation/widgets/gas_mix_selector.dart';

import '../../../../helpers/glyph_contrast.dart';
import '../../../../helpers/test_app.dart';

void main() {
  // The custom mix toggle sits before its label, where a chevron reads as
  // the section's state: right while folded, down once open, as the dive
  // list's group headers draw it (#2061).
  testWidgets('custom mix toggle points right while folded and down once '
      'open (#2061)', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: const SingleChildScrollView(child: GasMixSelector()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    expect(
      find.byIcon(Icons.expand_more),
      findsNothing,
      reason: 'a down chevron made the folded section look already open',
    );

    await tester.tap(find.text('Custom Mix (Trimix)'));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.expand_more), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    expect(find.byIcon(Icons.expand_less), findsNothing);
  });

  // The nitrogen share was fixed grey, about 2:1 on the summary's
  // surfaceContainerHighest fill in light themes.
  testWidgets('the nitrogen share reads on the mix summary', (tester) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: const SingleChildScrollView(child: GasMixSelector()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom Mix (Trimix)'));
    await tester.pumpAndSettle();

    expect(
      glyphOnFillContrast(tester, find.text('N₂')),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('CCR mode shows the fixed setpoint and diluent controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: const SingleChildScrollView(child: GasMixSelector()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('CCR'));
    await tester.pumpAndSettle();

    expect(find.text('Diluent'), findsOneWidget);
    expect(find.text('CCR 1.30 bar'), findsOneWidget);
    expect(find.text('Setpoint (bar)'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(3));
    expect(tester.widget<Slider>(find.byType(Slider).first).divisions, 11);
    expect(find.text('1.30 bar'), findsOneWidget);

    final setpointSlider = tester.getRect(find.byType(Slider).first);
    await tester.tapAt(
      Offset(
        setpointSlider.left + setpointSlider.width * (0.7 / 1.1),
        setpointSlider.center.dy,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('CCR 1.20 bar'), findsOneWidget);
    expect(find.text('1.20 bar'), findsOneWidget);

    await tester.drag(find.byType(Slider).at(1), const Offset(80, 0));
    await tester.drag(find.byType(Slider).at(2), const Offset(80, 0));
    await tester.pumpAndSettle();
  });
}
