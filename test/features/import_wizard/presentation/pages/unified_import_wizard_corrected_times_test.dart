// An Apple Health import moves dives an older version saved at the wrong hour.
// Weather fetched for that hour stayed on them, so the wizard asks about it on
// the summary (issue #6272).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/presentation/pages/unified_import_wizard.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/wizard/wizard_step_def.dart';

import '../../../../helpers/fake_moved_weather.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

final _canAdvance = Provider<bool>((_) => true);

/// An import that corrects the times of the saved dives [corrected].
class _CorrectingAdapter implements ImportSourceAdapter {
  _CorrectingAdapter(this.corrected);

  final Set<String> corrected;

  @override
  void resetState() {}

  @override
  ImportSourceType get sourceType => ImportSourceType.healthKit;

  @override
  String get displayName => 'Apple Health';

  @override
  String get defaultTagName => 'Apple Health 2026-04-02';

  @override
  List<WizardStepDef> get acquisitionSteps => [
    WizardStepDef(
      label: 'Step 1',
      builder: (_) => const SizedBox.shrink(),
      canAdvance: _canAdvance,
    ),
  ];

  @override
  Set<DuplicateAction> get supportedDuplicateActions => {DuplicateAction.skip};

  @override
  Set<DuplicateAction> duplicateActionsFor(ImportEntityType type) =>
      supportedDuplicateActions;

  @override
  Future<ImportBundle> buildBundle() async => const ImportBundle(
    source: ImportSourceInfo(
      type: ImportSourceType.healthKit,
      displayName: 'Apple Health',
    ),
    // One new dive, so that there is something to import.
    groups: {
      ImportEntityType.dives: EntityGroup(
        items: [EntityItem(title: 'New dive', subtitle: '18 m')],
      ),
    },
  );

  @override
  Future<ImportBundle> checkDuplicates(ImportBundle bundle) async => bundle;

  @override
  Future<UnifiedImportResult> performImport(
    ImportBundle bundle,
    Map<ImportEntityType, Set<int>> selections,
    Map<ImportEntityType, Map<int, DuplicateAction>> duplicateActions, {
    bool retainSourceDiveNumbers = false,
    ImportProgressCallback? onProgress,
    ImportCancellationToken? cancelToken,
  }) async => UnifiedImportResult(
    importedCounts: const {},
    consolidatedCount: 0,
    skippedCount: 0,
    timesCorrectedCount: corrected.length,
    timesCorrectedDiveIds: corrected,
  );
}

void main() {
  /// Runs an import that corrects [corrected] through to its summary.
  Future<void> import(
    WidgetTester tester, {
    required Set<String> corrected,
    required FakeMovedWeather weather,
  }) async {
    final adapter = _CorrectingAdapter(corrected);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
          bulkConditionsServiceProvider.overrideWithValue(weather),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: UnifiedImportWizard(
            adapter: adapter,
            notifierFactoryOverride: (_) => ImportWizardNotifier(adapter),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Import Selected'));
    await tester.pumpAndSettle();
  }

  testWidgets('asks once about the weather of the corrected dives', (
    tester,
  ) async {
    final weather = FakeMovedWeather({
      'd1',
      'd2',
      'untouched',
    }, entry: DateTime.utc(2026, 4, 2, 10));
    await import(tester, corrected: {'d1', 'd2'}, weather: weather);

    expect(
      find.byKey(const Key('import_summary_times_corrected_row')),
      findsOneWidget,
    );
    expect(find.text('Weather for the new times?'), findsOneWidget);
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    expect(weather.refetched, [
      {'d1', 'd2'},
    ]);
  });

  testWidgets('the replacement is part of the import that corrected the '
      'dives, so that reverting it takes the weather back', (tester) async {
    final db = await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final weather = FakeMovedWeather({
      'd1',
    }, entry: DateTime.utc(2026, 4, 2, 10));
    await import(tester, corrected: {'d1'}, weather: weather);
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();

    final imports = await (db.select(
      db.changeLogOperations,
    )..where((o) => o.source.equals(ChangeLogSource.import.name))).get();
    expect(weather.filedUnder, [imports.single.id]);
  });

  testWidgets('does not ask when no corrected dive holds fetched weather', (
    tester,
  ) async {
    final weather = FakeMovedWeather({
      'untouched',
    }, entry: DateTime.utc(2026, 4, 2, 10));
    await import(tester, corrected: {'d1'}, weather: weather);

    expect(
      find.byKey(const Key('import_summary_times_corrected_row')),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
  });
}
