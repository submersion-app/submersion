import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/unit_converter/presentation/unit_converter_labels.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planning/presentation/widgets/planning_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/features/unit_converter/presentation/pages/unit_converter_page.dart';
import 'package:submersion/features/unit_converter/presentation/providers/unit_converter_providers.dart';
import 'package:submersion/features/unit_converter/presentation/widgets/converter_category_grid.dart';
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

Future<List<dynamic>> _overrides({
  AppSettings settings = const AppSettings(hasAcceptedPlanningDisclaimer: true),
}) async => [
  ...await getBaseOverrides(settingsNotifier: MockSettingsNotifier(settings)),
  divePlanSummariesProvider.overrideWith((ref) async => const []),
];

Future<void> _pump(WidgetTester tester, List<dynamic> overrides) async {
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: overrides,
      child: const UnitConverterPage(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('plain pairs', () {
    testWidgets('psi converts to bar live, and back', (tester) async {
      await _pump(tester, await _overrides());

      await tester.enterText(_field('psi'), '3000');
      await tester.pump();
      expect(_text(tester, 'bar'), '206.8');

      await tester.enterText(_field('bar'), '200');
      await tester.pump();
      expect(_text(tester, 'psi'), '2901');
    });

    testWidgets('unreadable input shows an error and keeps the other field', (
      tester,
    ) async {
      await _pump(tester, await _overrides());

      await tester.enterText(_field('psi'), '3000');
      await tester.pump();
      await tester.enterText(_field('psi'), 'abc');
      await tester.pump();

      expect(find.text('Enter a number'), findsOneWidget);
      expect(_text(tester, 'bar'), '206.8');
    });

    testWidgets('clearing a field clears the other', (tester) async {
      await _pump(tester, await _overrides());

      await tester.enterText(_field('psi'), '3000');
      await tester.pump();
      await tester.enterText(_field('psi'), '');
      await tester.pump();

      expect(_text(tester, 'bar'), '');
      expect(find.text('Enter a number'), findsNothing);
    });

    testWidgets('depth refuses a negative, temperature takes one', (
      tester,
    ) async {
      await _pump(tester, await _overrides());

      await tester.tap(find.widgetWithText(ConverterCategoryTile, 'Depth'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('m'), '-5');
      await tester.pump();
      expect(find.text('Enter zero or more'), findsOneWidget);
      expect(_text(tester, 'ft'), '');

      await tester.tap(
        find.widgetWithText(ConverterCategoryTile, 'Temperature'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(_field('°C'), '-2');
      await tester.pump();
      expect(_text(tester, '°F'), '28.4');
    });

    testWidgets('marks the diver own unit only', (tester) async {
      await _pump(
        tester,
        await _overrides(
          settings: const AppSettings(
            hasAcceptedPlanningDisclaimer: true,
            pressureUnit: PressureUnit.bar,
          ),
        ),
      );

      expect(
        find.descendant(of: _card('bar'), matching: find.text('Your unit')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _card('psi'), matching: find.text('Your unit')),
        findsNothing,
      );
    });

    testWidgets('fields carry their unit in words for screen readers', (
      tester,
    ) async {
      await _pump(tester, await _overrides());

      expect(find.bySemanticsLabel(RegExp('^Pressure, Bar')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Pressure, PSI')), findsOneWidget);
    });
  });

  group('last category', () {
    testWidgets('first open is Pressure', (tester) async {
      await _pump(tester, await _overrides());

      final chip = tester.widget<ConverterCategoryTile>(
        find.widgetWithText(ConverterCategoryTile, 'Pressure'),
      );
      expect(chip.selected, isTrue);
    });

    test('reopens on the category used last', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ProviderContainer open() {
        final c = ProviderContainer(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        );
        addTearDown(c.dispose);
        return c;
      }

      await open()
          .read(unitConverterCategoryProvider.notifier)
          .select(ConverterCategory.temperature);

      expect(prefs.getString(kUnitConverterCategoryPrefKey), 'temperature');
      expect(
        open().read(unitConverterCategoryProvider),
        ConverterCategory.temperature,
      );
    });

    testWidgets('tapping a chip selects and remembers it', (tester) async {
      await _pump(tester, await _overrides());
      await tester.tap(
        find.widgetWithText(ConverterCategoryTile, 'Temperature'),
      );
      await tester.pumpAndSettle();

      final chip = tester.widget<ConverterCategoryTile>(
        find.widgetWithText(ConverterCategoryTile, 'Temperature'),
      );
      expect(chip.selected, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(kUnitConverterCategoryPrefKey), 'temperature');
    });
  });

  group('Planning hub', () {
    testWidgets('lists the converter last among the tools', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? opened;
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: await _overrides(),
          child: PlanningListContent(
            showAppBar: false,
            onToolSelected: (id) => opened = id,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final converter = tester.getTopLeft(find.text('Unit converter')).dy;
      final load = tester.getTopLeft(find.text('Current dive load')).dy;
      expect(converter, greaterThan(load));

      await tester.tap(find.text('Unit converter'));
      await tester.pumpAndSettle();
      expect(opened, 'unit-converter');
    });
  });

  group('review fixes', () {
    testWidgets('a lone minus is a number being started, not an error', (
      tester,
    ) async {
      await _pump(tester, await _overrides());
      await tester.tap(
        find.widgetWithText(ConverterCategoryTile, 'Temperature'),
      );
      await tester.pumpAndSettle();

      await tester.enterText(_field('°C'), '20');
      await tester.pump();
      await tester.enterText(_field('°C'), '-');
      await tester.pump();

      expect(find.text('Enter a number'), findsNothing);
      expect(_text(tester, '°F'), '68');
    });

    testWidgets('a German diver types a decimal comma', (tester) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('de'),
          overrides: await _overrides(),
          child: const UnitConverterPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(_field('bar'), '3,5');
      await tester.pump();

      expect(_text(tester, 'psi'), '51');
    });
  });

  testWidgets('cylinder and SAC / RMV have no single pair of unit names', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );

    for (final c in [ConverterCategory.cylinder, ConverterCategory.sacRmv]) {
      expect(() => converterUnitNames(context, c), throwsArgumentError);
    }
  });

  group('second review fixes', () {
    String? errorOf(WidgetTester tester, String unit) =>
        tester.widget<TextField>(_field(unit)).decoration!.errorText;

    testWidgets('typing in one field keeps the error of the other', (
      tester,
    ) async {
      await _pump(tester, await _overrides());

      await tester.enterText(_field('bar'), 'abc');
      await tester.pump();
      await tester.enterText(_field('psi'), '.');
      await tester.pump();
      expect(errorOf(tester, 'bar'), 'Enter a number');

      await tester.enterText(_field('psi'), 'xyz');
      await tester.pump();
      expect(errorOf(tester, 'bar'), 'Enter a number');
      expect(errorOf(tester, 'psi'), 'Enter a number');
    });

    testWidgets('a Hebrew minus sign is a number being started', (
      tester,
    ) async {
      // The app sets the number locale when the diver picks a language.
      final previousLocale = Intl.defaultLocale;
      addTearDown(() => Intl.defaultLocale = previousLocale);
      Intl.defaultLocale = 'he';
      await tester.pumpWidget(
        testApp(
          locale: const Locale('he'),
          overrides: await _overrides(),
          child: const UnitConverterPage(),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(UnitConverterPage)),
      );
      await container
          .read(unitConverterCategoryProvider.notifier)
          .select(ConverterCategory.temperature);
      await tester.pumpAndSettle();

      await tester.enterText(_field('°F'), '5');
      await tester.pump();
      // Hebrew writes its minus sign as a left-to-right mark and a hyphen.
      final mark = String.fromCharCode(0x200E);
      expect(_text(tester, '°C'), '$mark-15');

      for (final text in ['$mark-', mark]) {
        await tester.enterText(_field('°C'), text);
        await tester.pump();
        expect(errorOf(tester, '°C'), isNull, reason: 'text ${text.runes}');
      }
    });
  });

  group('value cards', () {
    BoxDecoration cardOf(WidgetTester tester, String unit) =>
        tester
                .widget<DecoratedBox>(
                  find
                      .ancestor(
                        of: _field(unit),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as BoxDecoration;

    testWidgets("the diver's card is tinted and the other is not", (
      tester,
    ) async {
      await _pump(
        tester,
        await _overrides(
          settings: const AppSettings(
            hasAcceptedPlanningDisclaimer: true,
            pressureUnit: PressureUnit.bar,
          ),
        ),
      );
      final scheme = Theme.of(tester.element(_field('bar'))).colorScheme;

      expect(cardOf(tester, 'bar').color, scheme.primaryContainer);
      expect(cardOf(tester, 'psi').color, scheme.surfaceContainerLow);
    });

    testWidgets('no swap arrow between the cards', (tester) async {
      await _pump(tester, await _overrides());

      expect(find.byIcon(Icons.swap_vert), findsNothing);
    });
  });

  group('common values', () {
    const barDiver = AppSettings(
      hasAcceptedPlanningDisclaimer: true,
      pressureUnit: PressureUnit.bar,
    );

    testWidgets("a common value fills the diver's card and converts", (
      tester,
    ) async {
      await _pump(tester, await _overrides(settings: barDiver));

      await tester.tap(find.widgetWithText(ActionChip, '232 bar'));
      await tester.pump();

      expect(_text(tester, 'bar'), '232');
      expect(_text(tester, 'psi'), '3365');
    });

    testWidgets('a common value replaces unreadable text and its error', (
      tester,
    ) async {
      await _pump(tester, await _overrides(settings: barDiver));
      await tester.enterText(_field('bar'), 'abc');
      await tester.pump();

      await tester.tap(find.widgetWithText(ActionChip, '200 bar'));
      await tester.pump();

      expect(find.text('Enter a number'), findsNothing);
      expect(_text(tester, 'psi'), '2901');
    });

    testWidgets('an imperial diver sees psi values', (tester) async {
      await _pump(
        tester,
        await _overrides(
          settings: const AppSettings(
            hasAcceptedPlanningDisclaimer: true,
            pressureUnit: PressureUnit.psi,
          ),
        ),
      );

      expect(find.widgetWithText(ActionChip, '3000 psi'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, '200 bar'), findsNothing);
    });
  });

  group('redesign review fixes', () {
    testWidgets('the card being typed in shows a focus frame', (tester) async {
      await _pump(tester, await _overrides());
      final scheme = Theme.of(tester.element(_field('bar'))).colorScheme;
      Border borderOf(String unit) =>
          (tester
                          .widget<DecoratedBox>(
                            find
                                .ancestor(
                                  of: _field(unit),
                                  matching: find.byType(DecoratedBox),
                                )
                                .first,
                          )
                          .decoration
                      as BoxDecoration)
                  .border!
              as Border;

      await tester.tap(_field('bar'));
      await tester.pump();

      expect(borderOf('bar').top.width, 2);
      expect(borderOf('bar').top.color, scheme.primary);
      expect(borderOf('psi').top.width, 1);
    });

    testWidgets('screen readers hear no separator dots', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, await _overrides());

      expect(find.bySemanticsLabel(RegExp('\u00b7')), findsNothing);
      handle.dispose();
    });
  });
}
