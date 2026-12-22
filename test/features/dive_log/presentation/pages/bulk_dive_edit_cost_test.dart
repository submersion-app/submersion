import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A dive's own cost in bulk edit (issue #5286).
void main() {
  late DiveRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<List<Dive>> pumpBulk(WidgetTester tester) async {
    final d1 = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(id: 'cost-1'),
    );
    final d2 = await repository.createDive(
      createTestDiveWithBottomTime().copyWith(id: 'cost-2'),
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

  Future<Finder> gateOf(WidgetTester tester, String label) async {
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

  Future<void> save(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('a bulk cost writes to every dive', (tester) async {
    final dives = await pumpBulk(tester);
    final cost = await gateOf(tester, 'Cost');
    await tester.enterText(
      find.descendant(of: cost, matching: find.byType(TextField)),
      '45',
    );
    await gateOf(tester, 'Currency');
    await save(tester);
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    for (final d in dives) {
      final dive = (await repository.getDiveById(d.id))!;
      expect(dive.cost, 45, reason: d.id);
      expect(dive.costCurrency, 'USD', reason: d.id);
    }
  });

  testWidgets('a negative bulk cost blocks the save', (tester) async {
    final dives = await pumpBulk(tester);
    final cost = await gateOf(tester, 'Cost');
    await tester.enterText(
      find.descendant(of: cost, matching: find.byType(TextField)),
      '-40',
    );
    await save(tester);

    // The form refuses it as the single dive's Cost row does: no apply.
    expect(find.text('Apply'), findsNothing);
    expect(
      find.text(AppLocalizationsEn().numberInput_notNegative),
      findsOneWidget,
    );
    for (final d in dives) {
      expect((await repository.getDiveById(d.id))!.cost, isNull);
    }
  });
}
