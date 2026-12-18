import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/gas_rate_converter.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

Finder _field(String unit) => find.widgetWithText(TextField, unit);

String _text(WidgetTester tester, String unit) =>
    tester.widget<TextField>(_field(unit)).controller!.text;

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(
      const AppSettings(
        hasAcceptedPlanningDisclaimer: true,
        volumeUnit: VolumeUnit.cubicFeet,
        pressureUnit: PressureUnit.psi,
      ),
    ),
  );
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: overrides,
      child: const SingleChildScrollView(child: GasRateConverter()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('25 psi/min on an AL80 in every unit', (tester) async {
    await _pump(tester);

    await tester.enterText(_field('psi/min'), '25');
    await tester.pump();

    expect(_text(tester, 'bar/min'), '1.72');
    expect(_text(tester, 'L/min'), '18.3');
    // 0.64499 exactly: 77.4 cuft x 1.72368 bar/min / 206.843 bar.
    expect(_text(tester, 'cuft/min'), '0.64');
  });

  testWidgets('another cylinder keeps the typed rate', (tester) async {
    await _pump(tester);

    await tester.enterText(_field('psi/min'), '25');
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Steel 12L'));
    await tester.pumpAndSettle();

    expect(_text(tester, 'psi/min'), '25');
    expect(_text(tester, 'L/min'), '20.7');
  });

  testWidgets('a custom cylinder converts through its own size', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('L'), '7');
    await tester.pump();
    await tester.enterText(_field('bar'), '232');
    await tester.pump();
    await tester.enterText(_field('L/min'), '20');
    await tester.pump();

    expect(_text(tester, 'bar/min'), '2.86');
    expect(_text(tester, 'psi'), '3365');
  });

  testWidgets('clearing the typed rate clears the others', (tester) async {
    await _pump(tester);

    await tester.enterText(_field('psi/min'), '25');
    await tester.pump();
    await tester.enterText(_field('psi/min'), '');
    await tester.pump();

    for (final unit in ['bar/min', 'L/min', 'cuft/min']) {
      expect(_text(tester, unit), '', reason: unit);
    }
  });

  testWidgets('volume rates convert without any cylinder maths', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('cuft/min'), '0.6');
    await tester.pump();

    expect(_text(tester, 'L/min'), '17');
  });

  testWidgets('a negative rate shows an error and changes nothing', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('L/min'), '18');
    await tester.pump();
    await tester.enterText(_field('L/min'), '-1');
    await tester.pump();

    expect(find.text('Enter zero or more'), findsOneWidget);
    expect(_text(tester, 'cuft/min'), '0.64');
  });
}
