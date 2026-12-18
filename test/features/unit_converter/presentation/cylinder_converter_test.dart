import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/cylinder_conversion.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/cylinder_converter.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// The card of the converter field whose label names [unit].
Finder _card(String unit) => find.widgetWithText(ConverterNumberField, unit);

/// The text field inside the card labelled [unit].
Finder _field(String unit) =>
    find.descendant(of: _card(unit), matching: find.byType(TextField));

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

  testWidgets('"80" at 3000 psi reads as the AL80 and says so', (tester) async {
    await _pump(tester);

    await tester.enterText(_field('cuft'), '80');
    await tester.pump();

    expect(_text(tester, 'L'), '11.1');
    expect(_text(tester, 'cuft'), '80');
    expect(find.text('Read as AL80, rated 77.4 cuft'), findsOneWidget);
    expect(find.text('Matches AL80'), findsNothing);
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'AL80'),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('a cuft figure no preset is called gives the ideal litres', (
    tester,
  ) async {
    await _pump(tester);

    await tester.enterText(_field('cuft'), '70');
    await tester.pump();

    expect(_text(tester, 'L'), '9.6');
    expect(find.textContaining('Read as'), findsNothing);
    expect(find.textContaining('Matches'), findsNothing);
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
          child: const SingleChildScrollView(child: CylinderConverter()),
        ),
      );
      await tester.pumpAndSettle();
      return settings;
    }

    testWidgets('settings that load late still pick the diver cylinder', (
      tester,
    ) async {
      final settings = await pumpLitres(tester);
      expect(_text(tester, 'L'), '12');

      await settings.setVolumeUnit(VolumeUnit.cubicFeet);
      await tester.pumpAndSettle();

      expect(_text(tester, 'L'), '11.1');
      expect(find.text('Matches AL80'), findsOneWidget);
    });

    testWidgets('once the diver has typed, late settings change nothing', (
      tester,
    ) async {
      final settings = await pumpLitres(tester);
      await tester.enterText(_field('L'), '9');
      await tester.pump();

      await settings.setVolumeUnit(VolumeUnit.cubicFeet);
      await tester.pumpAndSettle();

      expect(_text(tester, 'L'), '9');
    });

    testWidgets('an error stays while another field is edited', (tester) async {
      await _pump(tester);

      await tester.enterText(_field('L'), '-3');
      await tester.pump();
      await tester.enterText(_field('cuft'), 'x');
      await tester.pump();

      expect(find.text('Enter zero or more'), findsOneWidget);
      expect(find.text('Enter a number'), findsOneWidget);
    });

    testWidgets('a rewritten field shows the value in use, without error', (
      tester,
    ) async {
      await _pump(tester);

      await tester.enterText(_field('L'), '-3');
      await tester.pump();
      await tester.enterText(_field('bar'), '200');
      await tester.pump();

      expect(_text(tester, 'L'), '11.1');
      expect(find.text('Enter zero or more'), findsNothing);
    });
  });

  group('coverage', () {
    testWidgets('a lone separator is pending, not an error', (tester) async {
      await _pump(tester);

      await tester.enterText(_field('L'), 'x');
      await tester.pump();
      await tester.enterText(_field('L'), '.');
      await tester.pump();

      expect(find.text('Enter a number'), findsNothing);
    });

    testWidgets('a negative working pressure must be above zero', (
      tester,
    ) async {
      await _pump(tester);

      await tester.enterText(_field('bar'), '-5');
      await tester.pump();

      expect(find.text('Must be greater than 0'), findsOneWidget);
    });
  });

  testWidgets('water volume and rated capacity carry their names', (
    tester,
  ) async {
    await _pump(tester);

    expect(
      find.descendant(of: _card('L'), matching: find.text('Water volume')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _card('cuft'), matching: find.text('Rated capacity')),
      findsOneWidget,
    );
  });

  testWidgets('a side-by-side pair keeps one height when a label wraps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        const AppSettings(
          hasAcceptedPlanningDisclaimer: true,
          volumeUnit: VolumeUnit.cubicFeet,
        ),
      ),
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: overrides,
        child: const SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: CylinderConverter(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(_card('L')).height,
      tester.getSize(_card('cuft')).height,
    );
  });

  testWidgets('cards do not overflow at desktop (compact) density', (
    tester,
  ) async {
    // macOS, Windows and Linux default to compact density, under which a
    // text field reports itself 8 px shorter than it lays out: a pair sized
    // through IntrinsicHeight then overflowed every card.
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        const AppSettings(hasAcceptedPlanningDisclaimer: true),
      ),
    );
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: overrides,
        child: Builder(
          builder: (context) => Theme(
            data: Theme.of(
              context,
            ).copyWith(visualDensity: VisualDensity.compact),
            child: const SingleChildScrollView(child: CylinderConverter()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
