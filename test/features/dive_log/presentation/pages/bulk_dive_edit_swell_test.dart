import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/features/dive_log/presentation/providers/swell_input_mode_provider.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/pages/bulk_dive_edit_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_field_gate.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/tank_presets/presentation/providers/tank_preset_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import '../../../../helpers/picker_row_tester.dart';

/// Bulk edit sets swell as a band or a height (issue #5197).
void main() {
  group('bulk swell', () {
    late DiveRepository repository;

    setUp(() async {
      await setUpTestDatabase();
      repository = DiveRepository();
    });

    tearDown(() async {
      await tearDownTestDatabase();
    });

    Future<ProviderContainer> pumpBulk(
      WidgetTester tester,
      List<String> ids,
    ) async {
      final overrides = await getBaseOverrides();
      final container = ProviderContainer(
        overrides: [
          ...overrides,
          diveRepositoryProvider.overrideWithValue(repository),
          diveListNotifierProvider.overrideWith(
            (ref) => DiveListNotifier(repository, ref),
          ),
          customTankPresetsProvider.overrideWith((ref) async => []),
        ].cast(),
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: BulkDiveEditPage(diveIds: ids, embedded: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    Finder gate() => find.ancestor(
      of: find.text('Swell Height'),
      matching: find.byType(BulkFieldGate),
    );

    Future<void> enable(WidgetTester tester) async {
      await tester.ensureVisible(gate());
      await tester.tap(
        find.descendant(of: gate(), matching: find.byType(Checkbox)),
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

    Future<List<String>> twoDives(Dive Function(Dive) shape) async => [
      for (final id in ['sw-1', 'sw-2'])
        (await repository.createDive(
          shape(createTestDiveWithBottomTime().copyWith(id: id)),
        )).id,
    ];

    testWidgets('a band pick writes its range to every dive and clears '
        'their heights', (tester) async {
      final ids = await twoDives((d) => d.copyWith(swellHeight: 2));
      final container = await pumpBulk(tester, ids);
      await enable(tester);

      // Range is the input a device with nothing remembered opens in.
      await pickFromRow(tester, find.byType(EnumPickerRow<SwellBand>), 'Small');
      await tester.pumpAndSettle();
      await saveAndApply(tester);

      for (final id in ids) {
        final dive = (await repository.getDiveById(id))!;
        expect(dive.swellRange, SwellBand.small.range, reason: id);
        expect(dive.swellHeight, isNull, reason: id);
      }
      expect(container.read(swellInputModeProvider), SwellInputMode.range);
    });

    testWidgets('a height writes the number and clears ranges', (tester) async {
      final ids = await twoDives(
        (d) => d.copyWith(swellMinMeters: 0.5, swellMaxMeters: 1.25),
      );
      final container = await pumpBulk(tester, ids);
      await enable(tester);
      await tester.tap(
        find.descendant(of: gate(), matching: find.text('Precise')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(of: gate(), matching: find.byType(TextFormField)),
        '0.7',
      );
      await tester.pumpAndSettle();
      await saveAndApply(tester);

      for (final id in ids) {
        final dive = (await repository.getDiveById(id))!;
        expect(dive.swellHeight, 0.7, reason: id);
        expect(dive.swellRange, isNull, reason: id);
      }
      expect(container.read(swellInputModeProvider), SwellInputMode.precise);
    });
  });
}
