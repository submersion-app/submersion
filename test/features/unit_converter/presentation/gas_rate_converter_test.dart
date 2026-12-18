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
    // On the rounding boundary: the tank factor gives 25 x 77.4 / 3000 = 0.645
    // exactly, and the app's constants (28.3168 L per cuft, 206.843 bar) put
    // it a hair below, at 0.64499.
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

  group('review fixes', () {
    testWidgets('a cylinder tap clears an error the new numbers replace', (
      tester,
    ) async {
      await _pump(tester);

      await tester.enterText(_field('L/min'), '20');
      await tester.pump();
      await tester.enterText(_field('bar/min'), 'abc');
      await tester.pump();
      expect(find.text('Enter a number'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'HP100'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a number'), findsNothing);
    });

    testWidgets('bar/min converts to psi/min with no usable cylinder', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('L'), '');
      await tester.pump();
      await tester.enterText(_field('bar/min'), '2');
      await tester.pump();

      expect(_text(tester, 'psi/min'), '29');
      expect(_text(tester, 'L/min'), '');
    });

    testWidgets('custom working pressure marks the diver unit', (tester) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _field('psi'), matching: find.text('Your unit')),
        findsOneWidget,
      );
    });

    testWidgets('a zero custom pressure says why nothing converts', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('bar'), '0');
      await tester.pump();

      expect(find.text('Must be greater than 0'), findsOneWidget);
    });

    testWidgets('each rate names its own quantity for screen readers', (
      tester,
    ) async {
      await _pump(tester);

      expect(
        find.bySemanticsLabel(
          RegExp(r'^RMV \(volume per minute\), Liters per minute'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'^SAC \(pressure per minute\), PSI per minute'),
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('tapping Custom again keeps the custom cylinder', (tester) async {
    await _pump(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('L'), '7');
    await tester.pump();
    await tester.enterText(_field('bar'), '232');
    await tester.pump();
    await tester.enterText(_field('L/min'), '20');
    await tester.pump();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
    await tester.pumpAndSettle();

    expect(_text(tester, 'L'), '7');
    expect(_text(tester, 'bar'), '232');
    expect(_text(tester, 'bar/min'), '2.86');
  });

  group('Copilot review', () {
    Future<MockSettingsNotifier> pumpLitres(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final settings = MockSettingsNotifier(
        const AppSettings(hasAcceptedPlanningDisclaimer: true),
      );
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: await getBaseOverrides(settingsNotifier: settings),
          child: const SingleChildScrollView(child: GasRateConverter()),
        ),
      );
      await tester.pumpAndSettle();
      return settings;
    }

    testWidgets('settings that load late still pick the diver cylinder', (
      tester,
    ) async {
      final settings = await pumpLitres(tester);

      await settings.setVolumeUnit(VolumeUnit.cubicFeet);
      await tester.pumpAndSettle();

      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'AL80'),
      );
      expect(chip.selected, isTrue);
    });

    testWidgets('an invalid custom volume keeps its error', (tester) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('L'), 'abc');
      await tester.pump();
      await tester.enterText(_field('bar'), '232');
      await tester.pump();

      expect(find.text('Enter a number'), findsOneWidget);
    });

    testWidgets('an invalid custom volume does not bridge the pairs', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('L'), 'abc');
      await tester.pump();
      await tester.enterText(_field('L/min'), '20');
      await tester.pump();

      expect(_text(tester, 'cuft/min'), '0.71');
      expect(_text(tester, 'bar/min'), '');
    });
  });

  group('coverage', () {
    testWidgets('a lone separator in a rate is pending, not an error', (
      tester,
    ) async {
      await _pump(tester);

      await tester.enterText(_field('L/min'), 'abc');
      await tester.pump();
      await tester.enterText(_field('L/min'), '.');
      await tester.pump();

      expect(find.text('Enter a number'), findsNothing);
    });

    testWidgets('a custom working pressure typed in psi converts', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('psi'), '3442');
      await tester.pump();
      expect(_text(tester, 'bar'), '237.3');

      await tester.enterText(_field('psi'), '');
      await tester.pump();
      expect(_text(tester, 'bar'), '');
    });
  });

  group('second review fixes', () {
    String? errorOf(WidgetTester tester, String unit) =>
        tester.widget<TextField>(_field(unit)).decoration!.errorText;

    testWidgets('a rewritten custom pressure drops its old error', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('psi'), 'abc');
      await tester.pump();
      await tester.enterText(_field('bar'), '232');
      await tester.pump();

      expect(_text(tester, 'psi'), '3365');
      expect(errorOf(tester, 'psi'), isNull);

      await tester.enterText(_field('L/min'), '20');
      await tester.pump();
      expect(_text(tester, 'bar/min'), isNot(''));
    });

    testWidgets('a cylinder change keeps the error of a rate still shown', (
      tester,
    ) async {
      await _pump(tester);

      await tester.enterText(_field('L/min'), '20');
      await tester.pump();
      await tester.enterText(_field('L/min'), '20x');
      await tester.pump();

      await tester.tap(find.widgetWithText(ChoiceChip, 'HP100'));
      await tester.pumpAndSettle();
      expect(errorOf(tester, 'L/min'), 'Enter a number');

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      expect(errorOf(tester, 'L/min'), 'Enter a number');
    });

    testWidgets('an unusable custom cylinder clears the pressure rates', (
      tester,
    ) async {
      await _pump(tester);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Custom'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('L/min'), '20');
      await tester.pump();
      expect(_text(tester, 'bar/min'), isNot(''));

      await tester.enterText(_field('bar'), '0');
      await tester.pump();

      expect(_text(tester, 'bar/min'), '');
      expect(_text(tester, 'psi/min'), '');
    });
  });
}
