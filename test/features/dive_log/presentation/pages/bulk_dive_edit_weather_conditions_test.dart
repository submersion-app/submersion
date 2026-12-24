import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'package:submersion/shared/widgets/forms/enum_multi_picker_row.dart';
import '../../../../helpers/picker_row_tester.dart';

/// Weather conditions set on several dives at once (issue #5578).
void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<List<Dive>> pumpBulk(
    WidgetTester tester, {
    Set<WeatherCondition> existing = const {},
  }) async {
    final d1 = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(
        id: 'conditions-1',
        weatherConditions: existing,
      ),
    );
    final d2 = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(id: 'conditions-2'),
    );
    final overrides = await getBaseOverrides();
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
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: BulkDiveEditPage(diveIds: [d1.id, d2.id], embedded: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return [d1, d2];
  }

  Future<Finder> enableGate(WidgetTester tester) async {
    final gate = find.ancestor(
      of: find.text('Weather Conditions').first,
      matching: find.byType(BulkFieldGate),
    );
    await tester.ensureVisible(gate);
    await tester.tap(
      find.descendant(of: gate, matching: find.byType(Checkbox)),
    );
    await tester.pumpAndSettle();
    return gate;
  }

  Future<void> saveAndApply(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
  }

  testWidgets('bulk sets {haze} on every dive', (tester) async {
    final dives = await pumpBulk(tester);
    final gate = await enableGate(tester);
    await openPickerSheet(
      tester,
      find.descendant(
        of: gate,
        matching: find.byType(EnumMultiPickerRow<WeatherCondition>),
      ),
    );
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Haze'));
    await tester.pumpAndSettle();
    await dismissSheet(tester);
    await saveAndApply(tester);

    for (final d in dives) {
      final dive = (await repository.getDiveById(d.id))!;
      expect(dive.weatherConditions, {WeatherCondition.haze}, reason: d.id);
    }
  });

  testWidgets('bulk clears to none when enabled with nothing picked', (
    tester,
  ) async {
    final dives = await pumpBulk(
      tester,
      existing: {WeatherCondition.fog, WeatherCondition.storm},
    );
    await enableGate(tester);
    await saveAndApply(tester);

    for (final d in dives) {
      final dive = (await repository.getDiveById(d.id))!;
      expect(dive.weatherConditions, isEmpty, reason: d.id);
    }
  });
}
