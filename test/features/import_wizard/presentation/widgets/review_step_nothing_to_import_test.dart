import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/domain/models/incoming_dive_data.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/review_step.dart';
import 'package:submersion/features/tags/presentation/providers/tag_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/wizard/wizard_step_def.dart';

// Issue #5820: a dive computer download whose dives were all skipped (already
// logged, or before the date cutoff) left Import disabled, so the import never
// ran and the computer never saved where the next download should stop. Every
// later download fetched the whole logbook again.

class _FakeAdapter implements ImportSourceAdapter {
  _FakeAdapter(this.sourceType);

  @override
  void resetState() {}

  @override
  final ImportSourceType sourceType;

  @override
  String get displayName => 'Teric';

  @override
  String get defaultTagName => 'Teric Import';

  @override
  List<WizardStepDef> get acquisitionSteps => const [];

  @override
  Set<DuplicateAction> get supportedDuplicateActions => const {
    DuplicateAction.skip,
    DuplicateAction.importAsNew,
    DuplicateAction.consolidate,
  };

  @override
  Set<DuplicateAction> duplicateActionsFor(ImportEntityType type) =>
      supportedDuplicateActions;

  @override
  Future<ImportBundle> buildBundle() => throw UnimplementedError();

  @override
  Future<ImportBundle> checkDuplicates(ImportBundle bundle) =>
      throw UnimplementedError();

  @override
  Future<UnifiedImportResult> performImport(
    ImportBundle bundle,
    Map<ImportEntityType, Set<int>> selections,
    Map<ImportEntityType, Map<int, DuplicateAction>> duplicateActions, {
    bool retainSourceDiveNumbers = false,
    ImportProgressCallback? onProgress,
    ImportCancellationToken? cancelToken,
  }) => throw UnimplementedError();
}

const _diveCount = 3;

ImportBundle _allSkipped(ImportSourceType type) => ImportBundle(
  source: ImportSourceInfo(
    type: type,
    displayName: 'Teric',
    savesDownloadPosition: type == ImportSourceType.diveComputer,
  ),
  groups: {
    ImportEntityType.dives: EntityGroup(
      items: [
        for (var i = 0; i < _diveCount; i++)
          EntityItem(
            title: 'Dive ${i + 1}',
            subtitle: '',
            diveData: IncomingDiveData(
              startTime: DateTime.utc(2024, 1, 1).add(Duration(days: i)),
              diveNumber: i + 1,
            ),
          ),
      ],
      autoSkipIndices: {for (var i = 0; i < _diveCount; i++) i},
    ),
  },
);

Future<void> _pump(
  WidgetTester tester,
  ImportSourceType type, {
  VoidCallback? onImport,
}) async {
  tester.view.physicalSize = const Size(700, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final notifier = ImportWizardNotifier(_FakeAdapter(type))
    ..setBundle(_allSkipped(type));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        importWizardNotifierProvider.overrideWith((_) => notifier),
        nextDiveNumberProvider.overrideWith((_) async => 1),
        tagsProvider.overrideWith((_) async => const []),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: ReviewStep(onImport: onImport ?? () {})),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _barButton => find.descendant(
  of: find.byType(SafeArea).last,
  matching: find.byType(FilledButton),
);

void main() {
  testWidgets('a download with nothing to import can still finish', (
    tester,
  ) async {
    var finished = 0;
    await _pump(
      tester,
      ImportSourceType.diveComputer,
      onImport: () => finished++,
    );

    final button = tester.widget<FilledButton>(_barButton);
    expect(button.onPressed, isNotNull);
    expect(
      find.descendant(of: _barButton, matching: find.text('Done')),
      findsOneWidget,
    );

    await tester.tap(_barButton);
    expect(finished, 1);
  });

  testWidgets('a file import with nothing selected keeps Import disabled', (
    tester,
  ) async {
    await _pump(tester, ImportSourceType.uddf);

    final button = tester.widget<FilledButton>(_barButton);
    expect(button.onPressed, isNull);
    expect(
      find.descendant(of: _barButton, matching: find.text('Import Selected')),
      findsOneWidget,
    );
  });
}
