import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/cylinder_converter.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

Finder _field(String unit) => find.widgetWithText(TextField, unit);

String _text(WidgetTester tester, String unit) =>
    tester.widget<TextField>(_field(unit)).controller!.text;

Future<void> _pump(
  WidgetTester tester, {
  VolumeUnit volumeUnit = VolumeUnit.cubicFeet,
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = await getBaseOverrides(
    settingsNotifier: MockSettingsNotifier(
      AppSettings(hasAcceptedPlanningDisclaimer: true, volumeUnit: volumeUnit),
    ),
  );
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: overrides,
      child: const SingleChildScrollView(child: CylinderConverter()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a cuft diver opens on the AL80', (tester) async {
    await _pump(tester);

    expect(_text(tester, 'L'), '11.1');
    expect(_text(tester, 'bar'), '206.8');
    expect(_text(tester, 'psi'), '3000');
    expect(_text(tester, 'cuft'), '77.4');
    expect(find.text('Matches AL80'), findsOneWidget);
  });

  testWidgets('a litre diver opens on the Steel 12', (tester) async {
    await _pump(tester, volumeUnit: VolumeUnit.liters);

    expect(_text(tester, 'L'), '12');
    expect(_text(tester, 'bar'), '200');
    expect(find.text('Matches Steel 12L'), findsOneWidget);
  });

  testWidgets('a cuft figure that is not the rating gives the ideal litres', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('cuft'), '80');
    await tester.pump();

    expect(_text(tester, 'L'), '11');
    // 10.95 L is within the AL80's tolerance, but 80 cuft is not its rating.
    expect(find.text('Matches AL80'), findsNothing);
  });

  testWidgets('a working pressure edit after cuft keeps the cuft', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('cuft'), '80');
    await tester.pump();
    await tester.enterText(_field('psi'), '3442');
    await tester.pump();

    final bar = PressureUnit.psi.convert(3442, PressureUnit.bar);
    expect(_text(tester, 'cuft'), '80');
    expect(_text(tester, 'bar'), formatRoundedForInput(bar, 1));
    expect(
      _text(tester, 'L'),
      formatRoundedForInput(waterLitersFor(80, bar), 1),
    );
  });

  testWidgets('a working pressure edit after litres keeps the litres', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('L'), '12');
    await tester.pump();
    await tester.enterText(_field('bar'), '232');
    await tester.pump();

    expect(_text(tester, 'L'), '12');
    expect(_text(tester, 'psi'), '3365');
    expect(
      _text(tester, 'cuft'),
      formatRoundedForInput(ratedCuftFor(12, 232), 1),
    );
  });

  testWidgets('picking a preset fills every field', (tester) async {
    await _pump(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, 'HP100'));
    await tester.pumpAndSettle();

    expect(_text(tester, 'L'), '12.9');
    expect(_text(tester, 'bar'), '237.3');
    expect(_text(tester, 'psi'), '3442');
    expect(_text(tester, 'cuft'), '100');
    expect(find.text('Matches HP100'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'HP100'),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('a negative or unreadable entry errors and changes nothing', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('L'), '-3');
    await tester.pump();
    expect(find.text('Enter zero or more'), findsOneWidget);
    expect(_text(tester, 'cuft'), '77.4');

    await tester.enterText(_field('bar'), 'x');
    await tester.pump();
    expect(find.text('Enter a number'), findsOneWidget);
    expect(_text(tester, 'psi'), '3000');
  });

  testWidgets('a zero working pressure says why nothing converts', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('bar'), '0');
    await tester.pump();

    expect(find.text('Must be greater than 0'), findsOneWidget);
  });
}
