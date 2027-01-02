import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:submersion/features/settings/presentation/widgets/planner_gas_defaults_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../helpers/test_database.dart';

void main() {
  group('planner bailout settings through SettingsNotifier', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({currentDiverIdKey: 'd1'});
      final prefs = await SharedPreferences.getInstance();
      db = await setUpTestDatabase();

      final now = DateTime.now().millisecondsSinceEpoch;
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: 'd1',
              name: 'Test Diver',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await DiverSettingsRepository().createSettingsForDiver('d1');

      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);

      container.read(settingsProvider);
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
    });

    test(
      'both settings persist independently through the real repository',
      () async {
        final notifier = container.read(settingsProvider.notifier);
        await notifier.setPlannerBailoutResidualPressure(42);
        await notifier.setPlannerBailoutDemandMarginPercent(12.5);
        final repo = DiverSettingsRepository();
        final stored = (await repo.getSettingsForDiver('d1'))!;
        expect(stored.plannerReservePressure, 50);
        expect(stored.plannerBailoutResidualPressure, 42);
        expect(stored.plannerBailoutDemandMarginPercent, 12.5);
        await notifier.setPlannerBailoutDemandMarginPercent(null);
        expect(
          (await repo.getSettingsForDiver(
            'd1',
          ))!.plannerBailoutDemandMarginPercent,
          isNull,
        );
      },
    );
    testWidgets(
      'independent bailout defaults persist and the extra margin can be removed',
      (tester) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(body: PlannerGasDefaultsSection()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> edit(String title, String value) async {
          final tile = find.text(title);
          await tester.ensureVisible(tile);
          await tester.pumpAndSettle();
          await tester.tap(tile);
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField), value);
          await tester.tap(find.text('Save'));
          await tester.pumpAndSettle();
        }

        await edit('Bailout residual pressure', '42');
        await edit('Additional bailout demand margin', '12.5');
        final edited = container.read(settingsProvider);
        expect(edited.plannerBailoutResidualPressure, 42);
        expect(edited.plannerBailoutDemandMarginPercent, 12.5);
        await edit('Additional bailout demand margin', '0');
        expect(
          container.read(settingsProvider).plannerBailoutDemandMarginPercent,
          isNull,
        );
      },
    );
  });
}
