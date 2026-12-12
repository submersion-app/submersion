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
import 'package:submersion/shared/widgets/forms/form_section.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Exposure protection set on several dives at once (issue #5144).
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
    ExposureProtection? existing,
  }) async {
    final d1 = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(
        id: 'exposure-1',
        exposureProtection: existing,
      ),
    );
    final d2 = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(id: 'exposure-2'),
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
      of: find.text('Exposure protection').first,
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

  testWidgets('the row sits in Conditions, below Water Type', (tester) async {
    await pumpBulk(tester);
    final row = find.text('Exposure protection').first;
    final section = find.ancestor(of: row, matching: find.byType(FormSection));
    expect(section, findsOneWidget);
    expect(tester.widget<FormSection>(section).label, 'Conditions');
    final waterType = find.descendant(
      of: section,
      matching: find.text('Water Type'),
    );
    final visibility = find.descendant(
      of: section,
      matching: find.text('Visibility'),
    );
    final y = tester.getTopLeft(row).dy;
    expect(y, greaterThan(tester.getTopLeft(waterType.first).dy));
    expect(y, lessThan(tester.getTopLeft(visibility.first).dy));
  });

  testWidgets('a picked protection is written to every dive', (tester) async {
    final dives = await pumpBulk(tester);
    final gate = await enableGate(tester);
    await tester.tap(
      find.descendant(
        of: gate,
        matching: find.byType(DropdownButtonFormField<ExposureProtection?>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Drysuit').last);
    await tester.pumpAndSettle();
    await saveAndApply(tester);

    for (final d in dives) {
      final dive = (await repository.getDiveById(d.id))!;
      expect(dive.exposureProtection, ExposureProtection.drysuit, reason: d.id);
    }
  });

  testWidgets('enabled with nothing picked, it clears the protection', (
    tester,
  ) async {
    final dives = await pumpBulk(tester, existing: ExposureProtection.wetsuit);
    await enableGate(tester);
    await saveAndApply(tester);

    for (final d in dives) {
      final dive = (await repository.getDiveById(d.id))!;
      expect(dive.exposureProtection, isNull, reason: d.id);
    }
  });
}
