import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/gas_rate_converter.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_number_field.dart';

import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';

/// The card of the converter field whose label names [unit].
Finder _card(String unit) => find.widgetWithText(ConverterNumberField, unit);

/// The text field inside the card labelled [unit].
Finder _field(String unit) =>
    find.descendant(of: _card(unit), matching: find.byType(TextField));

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

/// Picks [name] from the cylinder sheet the "Change" button opens.
Future<void> _pickCylinder(WidgetTester tester, String name) async {
  await tester.tap(find.widgetWithText(TextButton, 'Change'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ChoiceChip, name));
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
    await _pickCylinder(tester, 'Steel 12L');
    await tester.pumpAndSettle();

    expect(_text(tester, 'psi/min'), '25');
    expect(_text(tester, 'L/min'), '20.7');
  });

  testWidgets('a custom cylinder converts through its own size', (
    tester,
  ) async {
    await _pump(tester);

    await _pickCylinder(tester, 'Custom');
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

      await _pickCylinder(tester, 'HP100');
      await tester.pumpAndSettle();
      expect(find.text('Enter a number'), findsNothing);
    });

    testWidgets('bar/min converts to psi/min with no usable cylinder', (
      tester,
    ) async {
      await _pump(tester);

      await _pickCylinder(tester, 'Custom');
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

      await _pickCylinder(tester, 'Custom');
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: _card('psi'), matching: find.text('Your unit')),
        findsOneWidget,
      );
    });

    testWidgets('a zero custom pressure says why nothing converts', (
      tester,
    ) async {
      await _pump(tester);

      await _pickCylinder(tester, 'Custom');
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
          RegExp(
            r'^RMV \(volume per minute at the surface\), Liters per minute',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'^SAC \(pressure per minute at the surface\), PSI per minute',
          ),
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('tapping Custom again keeps the custom cylinder', (tester) async {
    await _pump(tester);

    await _pickCylinder(tester, 'Custom');
    await tester.pumpAndSettle();
    await tester.enterText(_field('L'), '7');
    await tester.pump();
    await tester.enterText(_field('bar'), '232');
    await tester.pump();
    await tester.enterText(_field('L/min'), '20');
    await tester.pump();
    await _pickCylinder(tester, 'Custom');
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

      expect(find.text('Measured on AL80'), findsOneWidget);
    });

    testWidgets('an invalid custom volume keeps its error', (tester) async {
      await _pump(tester);

      await _pickCylinder(tester, 'Custom');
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

      await _pickCylinder(tester, 'Custom');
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

      await _pickCylinder(tester, 'Custom');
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

      await _pickCylinder(tester, 'Custom');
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

      await _pickCylinder(tester, 'HP100');
      await tester.pumpAndSettle();
      expect(errorOf(tester, 'L/min'), 'Enter a number');

      await _pickCylinder(tester, 'Custom');
      await tester.pumpAndSettle();
      expect(errorOf(tester, 'L/min'), 'Enter a number');
    });

    testWidgets('an unusable custom cylinder clears the pressure rates', (
      tester,
    ) async {
      await _pump(tester);

      await _pickCylinder(tester, 'Custom');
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

  testWidgets('rate cards do not overflow at desktop (compact) density', (
    tester,
  ) async {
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
            child: const SingleChildScrollView(child: GasRateConverter()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _pickCylinder(tester, 'Custom');

    expect(tester.takeException(), isNull);
  });

  group('third review fixes', () {
    for (final unit in ['L', 'bar', 'psi']) {
      testWidgets('a half-typed custom $unit bridges nothing', (tester) async {
        await _pump(tester);

        await _pickCylinder(tester, 'Custom');
        await tester.enterText(_field('L/min'), '20');
        await tester.pump();
        expect(_text(tester, 'bar/min'), isNot(''));

        await tester.enterText(_field(unit), '.');
        await tester.pump();

        // Not an error yet, but not a number either: the old figure it
        // replaced must not keep converting.
        expect(find.text('Enter a number'), findsNothing);
        expect(_text(tester, 'bar/min'), '');
        expect(_text(tester, 'psi/min'), '');

        await tester.enterText(_field(unit), '');
        await tester.pump();
        await tester.enterText(_field(unit), switch (unit) {
          'L' => '11.1',
          'bar' => '207',
          _ => '3000',
        });
        await tester.pump();
        expect(_text(tester, 'bar/min'), isNot(''));
      });
    }
  });

  group('cylinder sheet', () {
    testWidgets('the row names the cylinder in use', (tester) async {
      await _pump(tester);

      expect(find.text('Measured on AL80'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('picking from the sheet closes it and converts', (
      tester,
    ) async {
      await _pump(tester);
      await tester.enterText(_field('psi/min'), '25');
      await tester.pump();
      final before = _text(tester, 'L/min');

      await _pickCylinder(tester, 'HP100');

      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Measured on HP100'), findsOneWidget);
      expect(_text(tester, 'L/min'), isNot(before));
    });

    testWidgets('closing the sheet changes nothing', (tester) async {
      await _pump(tester);
      await tester.enterText(_field('psi/min'), '25');
      await tester.pump();
      final before = _text(tester, 'L/min');

      await tester.tap(find.widgetWithText(TextButton, 'Change'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Measured on AL80'), findsOneWidget);
      expect(_text(tester, 'L/min'), before);
    });

    testWidgets('Custom from the sheet shows the custom fields', (
      tester,
    ) async {
      await _pump(tester);

      await _pickCylinder(tester, 'Custom');

      expect(find.text('Measured on Custom'), findsOneWidget);
      expect(_field('L'), findsOneWidget);
    });
  });

  testWidgets('Change names the cylinder it changes for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);

    expect(
      tester.getSemantics(find.widgetWithText(TextButton, 'Change')).label,
      contains('Measured on AL80'),
    );
    handle.dispose();
  });

  testWidgets('a second open shows Custom selected', (tester) async {
    await _pump(tester);
    await _pickCylinder(tester, 'Custom');

    await tester.tap(find.widgetWithText(TextButton, 'Change'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Custom'))
          .selected,
      isTrue,
    );
  });

  testWidgets('says the rates are surface rates and explains them', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('RMV (volume per minute at the surface)'), findsOneWidget);
    expect(
      find.text('SAC (pressure per minute at the surface)'),
      findsOneWidget,
    );

    await tester.tap(find.byType(InfoButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('surface rates'), findsOneWidget);
    expect(find.textContaining('respiratory minute volume'), findsOneWidget);
  });

  testWidgets('leads to the RMV calculator and back', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: SingleChildScrollView(child: GasRateConverter()),
          ),
        ),
        GoRoute(
          path: '/planning/gas-calculators/rmv',
          builder: (_, _) => const Text('rmv page'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: (await getBaseOverrides()).cast(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field('L/min'), '17');
    final link = find.text('Calculate RMV from a dive');
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('rmv page'), findsOneWidget);

    // Back is the converter with what was typed, not a list never opened.
    expect(router.canPop(), isTrue);
    router.pop();
    await tester.pumpAndSettle();
    expect(_text(tester, 'L/min'), '17');
  });
}
