import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Air and water temperature in bulk edit (#5888): set or cleared on every
/// selected dive, in the diver's own temperature unit.
void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> pumpBulk(
    WidgetTester tester, {
    MockSettingsNotifier? settings,
  }) async {
    for (final (id, air, water) in [
      ('temp-1', 18.0, 24.0),
      ('temp-2', 22.0, 26.0),
    ]) {
      await repository.createDive(
        createTestDiveWithBottomTime().copyWith(
          id: id,
          airTemp: air,
          waterTemp: water,
        ),
      );
    }
    final overrides = await getBaseOverrides(settingsNotifier: settings);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          diveRepositoryProvider.overrideWithValue(repository),
          diveListNotifierProvider.overrideWith(
            (ref) => DiveListNotifier(repository, ref),
          ),
          customTankPresetsProvider.overrideWith((ref) async => []),
        ].cast(),
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BulkDiveEditPage(
              diveIds: ['temp-1', 'temp-2'],
              embedded: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Toggles the gate of the row labelled [label] and returns the gate.
  Future<Finder> toggleGate(WidgetTester tester, String label) async {
    final gate = find.ancestor(
      of: find.text(label).first,
      matching: find.byType(BulkFieldGate),
    );
    await tester.ensureVisible(gate);
    await tester.tap(
      find.descendant(of: gate, matching: find.byType(Checkbox)),
    );
    await tester.pumpAndSettle();
    return gate;
  }

  Future<void> enter(WidgetTester tester, Finder gate, String text) async {
    await tester.enterText(
      find.descendant(of: gate, matching: find.byType(TextField)),
      text,
    );
    await tester.pumpAndSettle();
  }

  Future<void> saveAndApply(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
  }

  Future<List<Dive>> dives() async => [
    (await repository.getDiveById('temp-1'))!,
    (await repository.getDiveById('temp-2'))!,
  ];

  testWidgets('a bulk air temperature writes to every dive', (tester) async {
    await pumpBulk(tester);
    final air = await toggleGate(tester, 'Air Temp');
    await enter(tester, air, '25');
    await saveAndApply(tester);

    for (final dive in await dives()) {
      expect(dive.airTemp, 25, reason: dive.id);
    }
  });

  testWidgets('a blank air temperature clears every dive', (tester) async {
    await pumpBulk(tester);
    await toggleGate(tester, 'Air Temp');
    await saveAndApply(tester);

    for (final dive in await dives()) {
      expect(dive.airTemp, isNull, reason: dive.id);
      // Only the gated column is touched.
      expect(dive.waterTemp, isNotNull, reason: dive.id);
    }
  });

  testWidgets('a Fahrenheit diver enters air temperature in °F', (
    tester,
  ) async {
    await pumpBulk(
      tester,
      settings: MockSettingsNotifier(
        const AppSettings(
          temperatureUnit: TemperatureUnit.fahrenheit,
          hasAcceptedPlanningDisclaimer: true,
        ),
      ),
    );
    final air = await toggleGate(tester, 'Air Temp');
    expect(find.descendant(of: air, matching: find.text('°F')), findsOneWidget);
    await enter(tester, air, '77');
    await saveAndApply(tester);

    for (final dive in await dives()) {
      expect(dive.airTemp, closeTo(25, 0.01), reason: dive.id);
    }
  });

  testWidgets('a negative water temperature is accepted', (tester) async {
    await pumpBulk(tester);
    final water = await toggleGate(tester, 'Water Temp');
    await enter(tester, water, '-2');
    await saveAndApply(tester);

    for (final dive in await dives()) {
      expect(dive.waterTemp, -2, reason: dive.id);
    }
  });

  testWidgets('a switched-off temperature row leaves dives alone', (
    tester,
  ) async {
    await pumpBulk(tester);
    final water = await toggleGate(tester, 'Water Temp');
    await enter(tester, water, '10');
    await toggleGate(tester, 'Water Temp');
    final cost = await toggleGate(tester, 'Cost');
    await enter(tester, cost, '5');
    await saveAndApply(tester);

    final [d1, d2] = await dives();
    expect(d1.waterTemp, 24);
    expect(d2.waterTemp, 26);
    expect(d1.cost, 5);
  });
}
