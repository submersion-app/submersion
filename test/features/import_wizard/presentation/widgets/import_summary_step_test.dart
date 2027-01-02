import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/domain/models/diver_import_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/duplicate_action.dart';
import 'package:submersion/features/import_wizard/domain/models/import_bundle.dart';
import 'package:submersion/features/import_wizard/domain/models/import_cancellation_token.dart';
import 'package:submersion/features/import_wizard/domain/models/import_file_outcome.dart';
import 'package:submersion/features/import_wizard/domain/models/import_notice.dart';
import 'package:submersion/features/import_wizard/domain/models/import_phase.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';
import 'package:submersion/shared/widgets/wizard/wizard_step_def.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/import_summary_step.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_match_review_notifier.dart';
import 'package:submersion/features/data_quality/presentation/providers/quality_inbox_providers.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

// ---------------------------------------------------------------------------
// Fake adapter
// ---------------------------------------------------------------------------

class _FakeAdapter implements ImportSourceAdapter {
  @override
  void resetState() {}

  @override
  ImportSourceType get sourceType => ImportSourceType.uddf;

  @override
  String get displayName => 'test.uddf';

  @override
  String get defaultTagName => 'test.uddf Import 2026-03-26';

  @override
  List<WizardStepDef> get acquisitionSteps => [];

  @override
  Set<DuplicateAction> get supportedDuplicateActions => {
    DuplicateAction.skip,
    DuplicateAction.importAsNew,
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

// ---------------------------------------------------------------------------
// Test helpers
// ---------------------------------------------------------------------------

Widget _buildWidget(
  ImportWizardNotifier notifier, {
  VoidCallback? onDone,
  VoidCallback? onViewDives,
}) {
  return ProviderScope(
    overrides: [importWizardNotifierProvider.overrideWith((_) => notifier)],
    child: MaterialApp(
      // Pinned so the English assertions in this file do not depend on the host
      // machine's locale, which flutter_test forwards to the app.
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ImportSummaryStep(
          onDone: onDone ?? () {},
          onViewDives: onViewDives ?? () {},
        ),
      ),
    ),
  );
}

ImportWizardNotifier _makeNotifier() => ImportWizardNotifier(_FakeAdapter());

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  group('ImportSummaryStep - loading state', () {
    testWidgets('shows CircularProgressIndicator when importResult is null', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      // importResult is null by default

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });
  });

  group('ImportSummaryStep - success state', () {
    testWidgets('shows success title', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 5},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_success_title')),
        findsOneWidget,
      );
      expect(find.text('Successfully Imported'), findsOneWidget);
    });

    testWidgets('shows dive count row when dives > 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 7},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Dives'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
    });

    testWidgets('shows sites count row when sites > 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.sites: 3},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Sites'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('shows match-sites button when imported dives are eligible', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ids = ['d1'];
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: UnifiedImportResult(
          importedCounts: const {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          importedDiveIds: ids,
        ),
      );

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
            ),
          ),
          GoRoute(
            path: '/dives/match-sites',
            builder: (_, _) => const Scaffold(body: Text('match review page')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importWizardNotifierProvider.overrideWith((_) => notifier),
            // Value-equality key: matches by contents regardless of instance.
            eligibleImportedDivesProvider(
              ImportedDiveIds(ids),
            ).overrideWith((ref) => ids),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Match 1 dives to sites'), findsOneWidget);

      // Tapping navigates to the review route (covers the push handler).
      await tester.tap(find.text('Match 1 dives to sites'));
      await tester.pumpAndSettle();
      expect(find.text('match review page'), findsOneWidget);
    });

    testWidgets('hides rows for entity types with count 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {
            ImportEntityType.dives: 5,
            ImportEntityType.sites: 0,
          },
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Dives'), findsOneWidget);
      expect(find.text('Sites'), findsNothing);
    });

    testWidgets('shows consolidated row when consolidatedCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 5},
          consolidatedCount: 2,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_consolidated_row')),
        findsOneWidget,
      );
      expect(find.text('Consolidated'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('hides consolidated row when consolidatedCount is 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 5},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_consolidated_row')),
        findsNothing,
      );
    });

    testWidgets('shows skipped row when skippedCount > 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 5},
          consolidatedCount: 0,
          skippedCount: 4,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_skipped_row')),
        findsOneWidget,
      );
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('hides skipped row when skippedCount is 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 5},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.byKey(const Key('import_summary_skipped_row')), findsNothing);
    });

    testWidgets('shows Done and View Dives buttons', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Done'), findsOneWidget);
      expect(find.text('View Dives'), findsOneWidget);
    });

    testWidgets('tapping Done fires onDone callback', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var doneCalled = false;
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(
        _buildWidget(notifier, onDone: () => doneCalled = true),
      );
      await tester.pump();

      await tester.tap(find.text('Done'));
      await tester.pump();

      expect(doneCalled, isTrue);
    });

    testWidgets('tapping View Dives fires onViewDives callback', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var viewDivesCalled = false;
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(
        _buildWidget(notifier, onViewDives: () => viewDivesCalled = true),
      );
      await tester.pump();

      await tester.tap(find.text('View Dives'));
      await tester.pump();

      expect(viewDivesCalled, isTrue);
    });

    testWidgets('shows multiple entity type rows', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {
            ImportEntityType.dives: 10,
            ImportEntityType.sites: 3,
            ImportEntityType.buddies: 2,
          },
          consolidatedCount: 1,
          skippedCount: 5,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Dives'), findsOneWidget);
      expect(find.text('Sites'), findsOneWidget);
      expect(find.text('Buddies'), findsOneWidget);
      expect(find.text('Consolidated'), findsOneWidget);
      expect(find.text('Skipped'), findsOneWidget);
    });
  });

  group('ImportSummaryStep - error state', () {
    testWidgets('shows error message when errorMessage is set', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
          errorMessage: 'Failed to connect to database',
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_error_message')),
        findsOneWidget,
      );
      expect(find.text('Failed to connect to database'), findsOneWidget);
    });

    testWidgets('does not show success title in error state', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
          errorMessage: 'Something went wrong',
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Successfully Imported'), findsNothing);
    });

    testWidgets('shows Done button in error state', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
          errorMessage: 'Something went wrong',
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('does not show View Dives button in error state', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
          errorMessage: 'Something went wrong',
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('View Dives'), findsNothing);
    });

    testWidgets('tapping Done in error state fires onDone callback', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var doneCalled = false;
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
          errorMessage: 'Something went wrong',
        ),
      );

      await tester.pumpWidget(
        _buildWidget(notifier, onDone: () => doneCalled = true),
      );
      await tester.pump();

      await tester.tap(find.text('Done'));
      await tester.pump();

      expect(doneCalled, isTrue);
    });
  });

  // Issue #5731: the dives landed but their tags did not, so the counts stay
  // and the failure is said beside them.
  group('ImportSummaryStep - tagging failed after the import', () {
    const taggingFailed =
        'Dives imported successfully but tagging failed: database is locked';

    testWidgets('shows the failure and keeps the counts', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        error: taggingFailed,
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 1,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text(taggingFailed), findsOneWidget);
      expect(
        find.byKey(const Key('import_summary_consolidated_row')),
        findsOneWidget,
      );
    });

    testWidgets('shows it beside a later profile\'s import error', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        error: taggingFailed,
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          errorMessage: 'Bo Ray could not be imported',
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'diver-1',
              name: 'Me',
              isNew: false,
              isActive: true,
              diveIds: ['d1'],
            ),
          ],
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.textContaining('Bo Ray could not be imported'),
        findsOneWidget,
      );
      expect(find.textContaining(taggingFailed), findsOneWidget);
    });
  });

  group('ImportSummaryStep - state.error fallback (importResult is null)', () {
    testWidgets('shows error view when importResult is null but error is set', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      // Set error without setting importResult — this is the fallback path
      notifier.state = notifier.state.copyWith(error: 'Import failed: timeout');

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_error_message')),
        findsOneWidget,
      );
      expect(find.text('Import failed: timeout'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a refused import is explained in the diver language', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importRefused: true,
        error: 'Another import is still running',
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.textContaining('An import is still running'), findsOneWidget);
      expect(find.text('Another import is still running'), findsNothing);
    });

    testWidgets('error fallback shows Done button', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(error: 'Connection lost');

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('error fallback does not show View Dives button', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(error: 'Connection lost');

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('View Dives'), findsNothing);
    });

    testWidgets('error fallback Done button fires onDone callback', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var doneCalled = false;
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(error: 'Something broke');

      await tester.pumpWidget(
        _buildWidget(notifier, onDone: () => doneCalled = true),
      );
      await tester.pump();

      await tester.tap(find.text('Done'));
      await tester.pump();

      expect(doneCalled, isTrue);
    });

    testWidgets('error fallback shows error icon', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(error: 'Some error occurred');

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });
  });

  group('ImportSummaryStep - no dives imported', () {
    testWidgets('shows No Dives Imported when all counts are zero', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('No Dives Imported'), findsOneWidget);
      expect(find.text('Successfully Imported'), findsNothing);
    });

    testWidgets('hides View Dives button when no dives imported', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('View Dives'), findsNothing);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('shows All dives were skipped when skippedCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          skippedCount: 10,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('No Dives Imported'), findsOneWidget);
      expect(find.text('All dives were skipped.'), findsOneWidget);
    });

    testWidgets(
      'does not show All dives were skipped when there are imported dives',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notifier = _makeNotifier();
        notifier.state = notifier.state.copyWith(
          importResult: const UnifiedImportResult(
            importedCounts: {ImportEntityType.dives: 3},
            consolidatedCount: 0,
            skippedCount: 5,
          ),
        );

        await tester.pumpWidget(_buildWidget(notifier));
        await tester.pump();

        expect(find.text('All dives were skipped.'), findsNothing);
      },
    );

    testWidgets('consolidated dives count as having new dives', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 3,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      // consolidatedCount > 0 means hasActivity is true
      expect(find.text('Successfully Consolidated'), findsOneWidget);
      expect(find.text('View Dives'), findsOneWidget);
    });
  });

  group('ImportSummaryStep - updated/replaced source data', () {
    testWidgets('shows Successfully Updated when only updatedCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          updatedCount: 3,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_success_title')),
        findsOneWidget,
      );
      expect(find.text('Successfully Updated'), findsOneWidget);
    });

    testWidgets('shows Replaced source data row when updatedCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          updatedCount: 5,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_updated_row')),
        findsOneWidget,
      );
      expect(find.text('Replaced source data'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('shows View Dives button when only updatedCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          updatedCount: 2,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('View Dives'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
    });

    testWidgets('hides updated row when updatedCount is 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          updatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.byKey(const Key('import_summary_updated_row')), findsNothing);
    });

    testWidgets(
      'prefers Successfully Imported title when both imported and updated',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notifier = _makeNotifier();
        notifier.state = notifier.state.copyWith(
          importResult: const UnifiedImportResult(
            importedCounts: {ImportEntityType.dives: 2},
            consolidatedCount: 0,
            updatedCount: 3,
            skippedCount: 0,
          ),
        );

        await tester.pumpWidget(_buildWidget(notifier));
        await tester.pump();

        expect(find.text('Successfully Imported'), findsOneWidget);
        expect(find.text('Successfully Updated'), findsNothing);
        // Both rows should appear
        expect(find.text('Dives'), findsOneWidget);
        expect(
          find.byKey(const Key('import_summary_updated_row')),
          findsOneWidget,
        );
      },
    );
  });

  group('ImportSummaryStep - corrected dive times (#2812)', () {
    testWidgets('counts the corrected dives when nothing else changed', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {},
          consolidatedCount: 0,
          timesCorrectedCount: 4,
          skippedCount: 4,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Successfully Updated'), findsOneWidget);
      expect(
        find.byKey(const Key('import_summary_times_corrected_row')),
        findsOneWidget,
      );
      expect(find.text('Dive times corrected'), findsOneWidget);
      expect(find.text('View Dives'), findsOneWidget);
    });

    testWidgets('hides the row when no time was corrected', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_times_corrected_row')),
        findsNothing,
      );
    });
  });

  group('ImportSummaryStep - entity type coverage', () {
    testWidgets('shows equipment row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.equipment: 4},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Equipment'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets('shows tags row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.tags: 6},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Tags'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
    });

    testWidgets('shows trips row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.trips: 2},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Trips'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('shows certifications row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.certifications: 1},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Certifications'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('shows dive centers row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.diveCenters: 3},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Dive Centers'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('shows dive types row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.diveTypes: 5},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Dive Types'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
    });

    testWidgets('shows equipment sets row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.equipmentSets: 2},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Equipment Sets'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('shows courses row', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.courses: 3},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Courses'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('shows cylinder fills row (cylinder passports phase 5)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.fills: 5},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Fills'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.byIcon(Icons.propane_tank_outlined), findsOneWidget);
    });
  });

  group('ImportSummaryStep - per-file outcomes (bulk import)', () {
    testWidgets('renders a row per file with each outcome status', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          fileOutcomes: [
            ImportFileOutcome(
              fileName: 'jan.fit',
              formatName: 'Garmin FIT',
              status: ImportFileOutcomeStatus.imported,
              importedDives: 2,
            ),
            ImportFileOutcome(
              fileName: 'feb.uddf',
              formatName: 'UDDF',
              status: ImportFileOutcomeStatus.imported,
              importedDives: 1,
            ),
            ImportFileOutcome(
              fileName: 'broken.uddf',
              formatName: 'UDDF',
              status: ImportFileOutcomeStatus.parseFailed,
              error: 'bad xml',
            ),
            ImportFileOutcome(
              fileName: 'log.csv',
              formatName: 'CSV',
              status: ImportFileOutcomeStatus.needsIndividualImport,
            ),
            ImportFileOutcome(
              fileName: 'mystery.dat',
              formatName: 'Unknown',
              status: ImportFileOutcomeStatus.unsupported,
            ),
          ],
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      // Section header (from l10n).
      expect(find.text('Files'), findsOneWidget);
      // One row per file.
      expect(find.text('jan.fit'), findsOneWidget);
      expect(find.text('feb.uddf'), findsOneWidget);
      expect(find.text('broken.uddf'), findsOneWidget);
      expect(find.text('log.csv'), findsOneWidget);
      expect(find.text('mystery.dat'), findsOneWidget);
      // Status labels for the non-imported outcomes.
      expect(find.text('Could not be read'), findsNothing);
      expect(find.text('Failed to read'), findsOneWidget);
      expect(find.text('Needs individual import'), findsOneWidget);
      expect(find.text('Unsupported format'), findsOneWidget);
      // Why the failed file failed, verbatim from its parser.
      expect(find.text('bad xml'), findsOneWidget);
      // Imported count label (pluralized).
      expect(find.text('2 dives imported'), findsOneWidget);
      expect(find.text('1 dive imported'), findsOneWidget);
    });

    testWidgets('only a failed file shows a reason', (tester) async {
      // The error is carried for failures only; an imported file that somehow
      // had one must not look like it failed.
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          fileOutcomes: [
            ImportFileOutcome(
              fileName: 'ok.uddf',
              formatName: 'UDDF',
              status: ImportFileOutcomeStatus.imported,
              importedDives: 1,
              error: 'stale reason',
            ),
            ImportFileOutcome(
              fileName: 'other.uddf',
              formatName: 'UDDF',
              status: ImportFileOutcomeStatus.imported,
              importedDives: 0,
            ),
          ],
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('stale reason'), findsNothing);
    });

    testWidgets('single-file imports render no file outcome section', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Files'), findsNothing);
    });
  });

  group('ImportSummaryStep - photo rows (ZIP imports)', () {
    testWidgets('shows photos-attached row when attachedPhotoCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
          attachedPhotoCount: 3,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_photos_row')),
        findsOneWidget,
      );
      expect(find.text('Photos attached'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('shows unmatched-photos row when unmatchedPhotoCount > 0', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
          unmatchedPhotoCount: 1,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_unmatched_photos_row')),
        findsOneWidget,
      );
      expect(find.text('Photos not matched to a dive'), findsOneWidget);
    });

    testWidgets('hides both photo rows when counts are 0', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.byKey(const Key('import_summary_photos_row')), findsNothing);
      expect(
        find.byKey(const Key('import_summary_unmatched_photos_row')),
        findsNothing,
      );
    });
  });

  group('ImportSummaryStep - notices', () {
    // A notice explains data the source file did not contain. The import
    // succeeded, so this must read as an explanation, not as a failure.
    Future<void> pumpWithNotices(
      WidgetTester tester,
      List<ImportNotice> notices, {
      int dives = 12,
    }) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: dives},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: notices,
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();
    }

    testWidgets('explains a missing-tank-pressure notice', (tester) async {
      await pumpWithNotices(tester, const [
        ImportNotice(kind: ImportNoticeKind.noTankPressure, count: 12),
      ]);

      expect(find.byKey(const Key('import_summary_notices')), findsOneWidget);
      expect(find.text('Cylinder pressure not recorded'), findsOneWidget);
      expect(find.textContaining('SAC cannot be calculated'), findsOneWidget);
      expect(find.text('Affects 12 dives'), findsOneWidget);
    });

    testWidgets('uses the singular for a single dive', (tester) async {
      await pumpWithNotices(tester, const [
        ImportNotice(kind: ImportNoticeKind.noTankPressure, count: 1),
      ], dives: 1);

      expect(find.text('Affects 1 dive'), findsOneWidget);
    });

    testWidgets('explains retained dive numbers that clash (issue #1832)', (
      tester,
    ) async {
      await pumpWithNotices(tester, const [
        ImportNotice(kind: ImportNoticeKind.diveNumberConflict, count: 2),
      ]);

      expect(find.text('Dive numbers already in use'), findsOneWidget);
      expect(find.textContaining('Dive Numbering'), findsOneWidget);
      expect(find.text('Affects 2 dives'), findsOneWidget);
      // Dive Numbering is a dialog on the dive list, not a route, so the card
      // has no action button to push.
      expect(
        find.descendant(
          of: find.byKey(const Key('import_summary_notices')),
          matching: find.byType(FilledButton),
        ),
        findsNothing,
      );
    });

    testWidgets('shows no notices section when there are none', (tester) async {
      await pumpWithNotices(tester, const []);

      expect(find.byKey(const Key('import_summary_notices')), findsNothing);
    });

    testWidgets('offers no transmitter action for dives in another profile '
        '(issue #2050)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'mitchell',
              name: 'Mitchell',
              isNew: false,
              isActive: false,
              diveIds: ['d1', 'd2', 'd3'],
            ),
          ],
          notices: [
            ImportNotice(kind: ImportNoticeKind.unknownTransmitter, count: 3),
          ],
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Unassigned transmitters'), findsOneWidget);
      expect(find.text('Assign transmitters'), findsNothing);
    });

    // Issue #5323: dives whose transmitters fit no cylinder configuration,
    // or several, are left for the diver to pick one on.
    testWidgets('explains dives no cylinder configuration fits', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: [
            ImportNotice(kind: ImportNoticeKind.noConfigurationFits, count: 2),
          ],
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      final l10n = AppLocalizationsEn();
      expect(
        find.text(l10n.universalImport_summary_noticeNoConfigurationFitsTitle),
        findsOneWidget,
      );
      expect(
        find.text(l10n.universalImport_summary_noticeNoConfigurationFitsBody),
        findsOneWidget,
      );
    });

    testWidgets('explains unassigned transmitters with an action', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: [
            ImportNotice(kind: ImportNoticeKind.unknownTransmitter, count: 3),
          ],
        ),
      );
      // The action pushes a route, so this test hosts the step in a router.
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
            ),
          ),
          GoRoute(
            path: '/transmitters',
            builder: (context, state) =>
                const Scaffold(body: Text('TRANSMITTERS_PAGE')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importWizardNotifierProvider.overrideWith((_) => notifier),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Unassigned transmitters'), findsOneWidget);
      expect(find.textContaining('not assigned to a cylinder'), findsOneWidget);
      expect(find.text('Affects 3 dives'), findsOneWidget);

      await tester.tap(find.text('Assign transmitters'));
      await tester.pumpAndSettle();
      expect(find.text('TRANSMITTERS_PAGE'), findsOneWidget);
    });

    testWidgets('a device that is already another item offers to open it '
        '(#3676)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: [
            ImportNotice(
              kind: ImportNoticeKind.deviceBelongsToOtherItem,
              count: 1,
              targetId: 'other-item',
            ),
          ],
        ),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
            ),
          ),
          GoRoute(
            path: '/equipment/:id',
            builder: (context, state) =>
                Scaffold(body: Text('ITEM ${state.pathParameters['id']}')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importWizardNotifierProvider.overrideWith((_) => notifier),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.text('This computer is already in Equipment'),
        findsOneWidget,
      );

      await tester.tap(find.text('Open that item'));
      await tester.pumpAndSettle();
      expect(find.text('ITEM other-item'), findsOneWidget);
    });

    testWidgets('explains roles read from transmitter names (#2595)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: [
            ImportNotice(kind: ImportNoticeKind.transmitterNameRoles, count: 3),
          ],
        ),
      );
      // The action pushes a route, so this test hosts the step in a router.
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
            ),
          ),
          GoRoute(
            path: '/transmitters',
            builder: (context, state) =>
                const Scaffold(body: Text('TRANSMITTERS_PAGE')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importWizardNotifierProvider.overrideWith((_) => notifier),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();

      expect(
        find.text('Cylinder roles read from transmitter names'),
        findsOneWidget,
      );
      expect(find.textContaining('starting with O'), findsOneWidget);
      expect(find.text('Affects 3 dives'), findsOneWidget);

      await tester.tap(find.text('Assign transmitters'));
      await tester.pumpAndSettle();
      expect(find.text('TRANSMITTERS_PAGE'), findsOneWidget);
    });

    testWidgets('still reports the import as successful', (tester) async {
      await pumpWithNotices(tester, const [
        ImportNotice(kind: ImportNoticeKind.noTankPressure, count: 12),
      ]);

      expect(find.text('Successfully Imported'), findsOneWidget);
    });

    testWidgets('heads the section "Import notes"', (tester) async {
      // The section now carries data-loss cards too, so "Not in the file" no
      // longer describes all of it.
      await pumpWithNotices(tester, const [
        ImportNotice(kind: ImportNoticeKind.noTankPressure, count: 12),
      ]);

      expect(find.text('Import notes'), findsOneWidget);
      expect(find.text('Not in the file'), findsNothing);
    });

    // One card per parser notice kind. [countLine] null means the card shows
    // no dive count, because its count is not a number of affected dives.
    Future<void> expectCard(
      WidgetTester tester,
      ImportNotice notice, {
      required String title,
      required String bodyFragment,
      required String? countLine,
    }) async {
      await pumpWithNotices(tester, [notice]);

      expect(find.text(title), findsOneWidget);
      expect(find.textContaining(bodyFragment), findsOneWidget);
      if (countLine == null) {
        expect(find.textContaining('Affects'), findsNothing);
      } else {
        expect(find.text(countLine), findsOneWidget);
      }
    }

    testWidgets('names columns an auto-mapping left out', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.columnsNotImported,
          count: 2,
          names: ['Location', 'Depth (ft)'],
        ),
        title: 'Some columns were not imported',
        bodyFragment:
            'already fills, so they were left out: Location, Depth (ft). '
            'To use one of them instead, import the file again and choose it '
            'on the Map Fields step.',
        countLine: null,
      );
    });

    testWidgets('explains unreadable profiles', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(kind: ImportNoticeKind.profileUnreadable, count: 2),
        title: 'Some profiles could not be read',
        bodyFragment: 'missing or could not be read',
        countLine: 'Affects 2 dives',
      );
    });

    testWidgets('points undecodable MacDive profiles at the XML export', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.macdiveProfileUndecodable,
          count: 4,
        ),
        title: 'MacDive profiles not decoded',
        bodyFragment: 'File > Export > MacDive XML',
        countLine: 'Affects 4 dives',
      );
    });

    testWidgets('explains profiles this device could not decode', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.profileUndecodableOnPlatform,
          count: 5,
        ),
        title: 'Profiles not decoded on this device',
        bodyFragment:
            'open Settings > Data > Data tools > Re-parse dives in Submersion '
            'on a phone or computer',
        countLine: 'Affects 5 dives',
      );
    });

    testWidgets("explains the logs kept beside MacDive's profiles", (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(kind: ImportNoticeKind.macdiveLogKept, count: 6),
        title: 'More dive computer data kept',
        bodyFragment: 'can hold more, such as gas switches',
        countLine: 'Affects 6 dives',
      );
    });

    testWidgets('counts CSV values left blank', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.valuesNotConverted,
          count: 40,
        ),
        title: 'Some values left blank',
        bodyFragment: '40 values could not be converted and were left blank.',
        countLine: null,
      );
    });

    testWidgets('names the rows whose gas mix was capped', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.gasMixesCapped,
          count: 2,
          rowNumbers: [4, 9],
        ),
        title: 'Some gas mixes were corrected',
        bodyFragment: 'over 100% in these rows: 4, 9.',
        countLine: 'Affects 2 dives',
      );
    });

    testWidgets('stops naming capped rows after the first ten', (tester) async {
      await expectCard(
        tester,
        ImportNotice(
          kind: ImportNoticeKind.gasMixesCapped,
          count: 12,
          rowNumbers: [for (var row = 2; row <= 13; row++) row],
        ),
        title: 'Some gas mixes were corrected',
        bodyFragment: 'in these rows: 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, +2.',
        countLine: 'Affects 12 dives',
      );
    });

    testWidgets('counts skipped photos in the singular', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(kind: ImportNoticeKind.photosSkipped, count: 1),
        title: 'Some photos skipped',
        bodyFragment: '1 photo had no file name and could not be linked.',
        countLine: null,
      );
    });

    testWidgets('counts pictures stored inside the logbook', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.logbookImagesNotImported,
          count: 3,
        ),
        title: 'Some pictures not imported',
        bodyFragment: '3 pictures stored in the logbook file',
        countLine: null,
      );
    });

    testWidgets('names the trips that had no dates', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.tripsNotImported,
          count: 2,
          names: ['Red Sea', 'Lake weekend'],
        ),
        title: 'Some trips not imported',
        bodyFragment: 'could not be imported: Red Sea, Lake weekend.',
        countLine: null,
      );
    });

    testWidgets('says which dives lost the site the file named', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(kind: ImportNoticeKind.sitesUnresolved, count: 3),
        title: 'Some dives have no dive site',
        bodyFragment: 'referred to a dive site the file does not describe',
        countLine: 'Affects 3 dives',
      );
    });

    testWidgets('says which dive times used this device\'s zone', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.macdiveDeviceTimeZone,
          count: 2,
        ),
        title: "Dive times read in this device's time zone",
        bodyFragment: 'MacDive saved no time zone Submersion could read',
        countLine: 'Affects 2 dives',
      );
    });

    testWidgets('says gear could not be fetched', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(kind: ImportNoticeKind.gearUnavailable, count: 1),
        title: 'Gear not imported',
        bodyFragment: 'gear list could not be fetched',
        countLine: null,
      );
    });

    testWidgets('says certifications could not be fetched', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.certificationsUnavailable,
          count: 1,
        ),
        title: 'Certifications not imported',
        bodyFragment: 'certification list could not be fetched',
        countLine: null,
      );
    });

    testWidgets('counts dives whose photos could not be listed', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.photoListingsUnavailable,
          count: 4,
        ),
        title: 'Some photos not listed',
        bodyFragment: 'Photos for 4 dives could not be listed',
        countLine: null,
      );
    });

    testWidgets('counts photos listed without a usable link', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(kind: ImportNoticeKind.photosWithoutLink, count: 3),
        title: 'Some photos without a link',
        bodyFragment: '3 photos had no download link',
        countLine: null,
      );
    });

    testWidgets('counts photos that could not be downloaded', (tester) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.photosNotDownloaded,
          count: 1,
        ),
        title: 'Some photos not downloaded',
        bodyFragment: '1 photo could not be downloaded',
        countLine: null,
      );
    });

    testWidgets('points a MacDive XML import at the sqlite database', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.macdiveXmlOmitsCertsAndService,
          count: 1,
        ),
        title: 'Certifications and service records not in the file',
        bodyFragment: 'import your MacDive.sqlite database',
        countLine: null,
      );
    });

    testWidgets('names the MacDive logbooks that were not imported', (
      tester,
    ) async {
      await expectCard(
        tester,
        const ImportNotice(
          kind: ImportNoticeKind.macdiveLogbooksNotImported,
          count: 1,
          names: ['Tropical', 'Wrecks'],
        ),
        title: 'MacDive logbooks not imported',
        bodyFragment: 'MacDive logbooks (Tropical, Wrecks) are saved searches',
        countLine: null,
      );
    });
  });

  // ---------------------------------------------------------------------------
  // Dives a parser could not read (DL7, Subsurface) are missing from the
  // import, like CSV rows with an unreadable date, and are shown the same way.
  group('ImportSummaryStep: dives that could not be read', () {
    Future<void> pumpWithSkippedDives(
      WidgetTester tester,
      int skipped, {
      int dives = 12,
    }) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: dives},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: [
            ImportNotice(kind: ImportNoticeKind.divesSkipped, count: skipped),
          ],
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();
    }

    testWidgets('get their own card with a count', (tester) async {
      await pumpWithSkippedDives(tester, 3);

      expect(
        find.byKey(const Key('import_summary_dives_skipped')),
        findsOneWidget,
      );
      expect(find.text('Some dives could not be read'), findsOneWidget);
      expect(
        find.text(
          'These dives were skipped because their data in the file could '
          'not be read.',
        ),
        findsOneWidget,
      );
      expect(find.text('3 dives skipped'), findsOneWidget);
      expect(find.textContaining('Affects'), findsNothing);
    });

    testWidgets('are not filed under import notes', (tester) async {
      await pumpWithSkippedDives(tester, 1);

      expect(find.byKey(const Key('import_summary_notices')), findsNothing);
      expect(find.text('1 dive skipped'), findsOneWidget);
    });

    testWidgets('are shown even when no dive imported', (tester) async {
      await pumpWithSkippedDives(tester, 2, dives: 0);

      expect(
        find.byKey(const Key('import_summary_dives_skipped')),
        findsOneWidget,
      );
    });

    testWidgets('are styled as a problem, like unreadable rows', (
      tester,
    ) async {
      await pumpWithSkippedDives(tester, 2);

      final card = tester.widget<Card>(
        find.descendant(
          of: find.byKey(const Key('import_summary_dives_skipped')),
          matching: find.byType(Card),
        ),
      );
      final context = tester.element(find.byType(ImportSummaryStep));
      expect(card.color, Theme.of(context).colorScheme.errorContainer);
    });
  });

  // ---------------------------------------------------------------------------
  // Issue #1828: rows whose date could not be read used to vanish silently.
  group('ImportSummaryStep: rows with an unreadable date', () {
    Future<void> pumpWithSkippedRows(
      WidgetTester tester,
      List<int> rowNumbers, {
      int dives = 12,
    }) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: dives},
          consolidatedCount: 0,
          skippedCount: 0,
          notices: [
            ImportNotice(
              kind: ImportNoticeKind.unreadableDates,
              count: rowNumbers.length,
              rowNumbers: rowNumbers,
            ),
          ],
        ),
      );

      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();
    }

    testWidgets('counts the rows and names them', (tester) async {
      await pumpWithSkippedRows(tester, const [4, 9, 12]);

      expect(
        find.byKey(const Key('import_summary_unreadable_dates')),
        findsOneWidget,
      );
      expect(find.text('Some rows were not imported'), findsOneWidget);
      expect(find.textContaining('date in these rows'), findsOneWidget);
      expect(find.text('3 rows not imported'), findsOneWidget);
      expect(find.text('Rows 4, 9, 12'), findsOneWidget);
    });

    testWidgets('uses the singular for a single row', (tester) async {
      await pumpWithSkippedRows(tester, const [7]);

      expect(find.text('1 row not imported'), findsOneWidget);
      expect(find.text('Row 7'), findsOneWidget);
    });

    testWidgets('shortens a long list of rows', (tester) async {
      await pumpWithSkippedRows(tester, [for (var r = 2; r <= 31; r++) r]);

      expect(find.text('30 rows not imported'), findsOneWidget);
      expect(
        find.text('Rows 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 and 20 more'),
        findsOneWidget,
      );
    });

    testWidgets('is not filed under data missing from the file', (
      tester,
    ) async {
      // "Not in the file" explains gaps in dives that imported; these rows
      // are dives that did not import at all.
      await pumpWithSkippedRows(tester, const [4]);

      expect(find.byKey(const Key('import_summary_notices')), findsNothing);
      expect(find.text('Not in the file'), findsNothing);
    });

    testWidgets('is shown even when no dive imported', (tester) async {
      await pumpWithSkippedRows(tester, const [2, 3], dives: 0);

      expect(
        find.byKey(const Key('import_summary_unreadable_dates')),
        findsOneWidget,
      );
      expect(find.text('2 rows not imported'), findsOneWidget);
    });
  });

  group('ImportSummaryStep - by profile (#1893)', () {
    const outcomes = [
      DiverImportOutcome(
        diverId: 'me',
        name: 'Marci Glazer',
        isNew: false,
        isActive: true,
        diveIds: ['d1', 'd2'],
      ),
      DiverImportOutcome(
        diverId: 'bo',
        name: 'Alex Glazer',
        isNew: true,
        isActive: false,
        diveIds: ['d3'],
      ),
    ];

    testWidgets('lists what each profile received', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 3},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: outcomes,
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('By profile'), findsOneWidget);
      expect(find.text('Marci Glazer'), findsOneWidget);
      expect(find.text('2 dives imported'), findsOneWidget);
      expect(find.text('Alex Glazer'), findsOneWidget);
      expect(find.text('New profile'), findsOneWidget);
      expect(
        find.text('Switch to Alex Glazer to see these dives'),
        findsOneWidget,
      );
    });

    /// The summary at a phone's width, where opening the site review shows
    /// the profile and dives it was given.
    Future<void> pumpWithReview(
      WidgetTester tester, {
      required List<String> eligible,
    }) async {
      await tester.binding.setSurfaceSize(const Size(360, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'bo',
              name: 'Alex Glazer',
              isNew: false,
              isActive: false,
              diveIds: ['d3', 'd4'],
            ),
          ],
        ),
      );
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
            ),
          ),
          GoRoute(
            path: '/dives/match-sites',
            builder: (_, state) => Scaffold(
              body: Text(
                'review ${state.uri.queryParameters['diver']} ${state.extra}',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importWizardNotifierProvider.overrideWith((_) => notifier),
            eligibleImportedDivesProvider(
              const ImportedDiveIds(['d3', 'd4'], diverId: 'bo'),
            ).overrideWith((ref) => eligible),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Issue #5967: such dives can hold a position from the phone.
    testWidgets('offers the site review for another profile\'s dives', (
      tester,
    ) async {
      await pumpWithReview(tester, eligible: ['d3']);
      final offer = find.descendant(
        of: find.byKey(const Key('import_summary_by_profile')),
        matching: find.text('Match 1 dives to sites'),
      );
      expect(offer, findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(offer);
      await tester.pumpAndSettle();

      expect(find.text('review bo [d3]'), findsOneWidget);
    });

    testWidgets('offers no site review when none of them need one', (
      tester,
    ) async {
      await pumpWithReview(tester, eligible: const []);
      expect(find.text('Alex Glazer'), findsOneWidget);
      expect(find.textContaining('to sites'), findsNothing);
    });

    testWidgets('a later failure keeps the success view', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'me',
              name: 'Marci Glazer',
              isNew: false,
              isActive: true,
              diveIds: ['d1', 'd2'],
            ),
          ],
          errorMessage: 'Imported Marci Glazer, then stopped before Alex',
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.byKey(const Key('import_summary_success_title')),
        findsOneWidget,
      );
      expect(
        find.text('Imported Marci Glazer, then stopped before Alex'),
        findsOneWidget,
      );
    });

    testWidgets('a profile with no name is still named (issue #2050)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'mitchell',
              name: '',
              isNew: false,
              isActive: false,
              diveIds: ['d1'],
            ),
          ],
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(find.text('Unnamed profile'), findsOneWidget);
      expect(
        find.text('Switch to Unnamed profile to see these dives'),
        findsOneWidget,
      );
    });

    testWidgets('offers no View Dives when every dive went to another '
        'profile (issue #2050)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'mitchell',
              name: 'Mitchell',
              isNew: false,
              isActive: false,
              diveIds: ['d1', 'd2'],
            ),
          ],
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();

      expect(
        find.text('Switch to Mitchell to see these dives'),
        findsOneWidget,
      );
      expect(find.text('View Dives'), findsNothing);
    });

    testWidgets('one active profile adds no section', (tester) async {
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: const UnifiedImportResult(
          importedCounts: {ImportEntityType.dives: 1},
          consolidatedCount: 0,
          skippedCount: 0,
          diverOutcomes: [
            DiverImportOutcome(
              diverId: 'me',
              name: 'Marci Glazer',
              isNew: false,
              isActive: true,
              diveIds: ['d1'],
            ),
          ],
        ),
      );
      await tester.pumpWidget(_buildWidget(notifier));
      await tester.pump();
      expect(find.text('By profile'), findsNothing);
    });
  });

  group('ImportSummaryStep - excluded Suunto JSON export in a batch', () {
    testWidgets(
      '"Import with Suunto importer" appears for a Suunto JSON outcome with a '
      'path, and the route action does not (#1445)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notifier = _makeNotifier();
        notifier.state = notifier.state.copyWith(
          importResult: const UnifiedImportResult(
            importedCounts: {},
            consolidatedCount: 0,
            skippedCount: 0,
            fileOutcomes: [
              ImportFileOutcome(
                fileName: 'no-path.json',
                formatName: 'Suunto JSON',
                status: ImportFileOutcomeStatus.needsIndividualImport,
                isSuuntoJson: true,
              ),
              ImportFileOutcome(
                fileName: 'nautic.json',
                formatName: 'Suunto JSON',
                status: ImportFileOutcomeStatus.needsIndividualImport,
                isSuuntoJson: true,
                // Only needs to be non-null; never read.
                filePath: 'nautic.json',
              ),
            ],
          ),
        );

        await tester.pumpWidget(_buildWidget(notifier));
        await tester.pump();

        expect(
          find.byKey(const ValueKey('import-summary-import-with-suunto')),
          findsOneWidget,
        );
        expect(find.text('Import with Suunto importer'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('import-summary-import-as-route')),
          findsNothing,
        );
      },
    );
  });

  group('ImportSummaryStep - excluded Seacraft ENC route in a batch', () {
    testWidgets(
      '"Import as underwater track" only appears for a navTrack outcome with a path',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final notifier = _makeNotifier();
        notifier.state = notifier.state.copyWith(
          importResult: const UnifiedImportResult(
            importedCounts: {},
            consolidatedCount: 0,
            skippedCount: 0,
            fileOutcomes: [
              // A plain CSV needing the mapping wizard: no equivalent
              // single-file flow to hand it back off to, so no button.
              ImportFileOutcome(
                fileName: 'log.csv',
                formatName: 'CSV',
                status: ImportFileOutcomeStatus.needsIndividualImport,
                filePath: '/tmp/log.csv',
              ),
              // A recognised route without a stored path (e.g. a
              // share-sheet intent with bytes only): no button either,
              // since there is nothing left to re-read.
              ImportFileOutcome(
                fileName: 'no-path.csv',
                formatName: 'Seacraft ENC log',
                status: ImportFileOutcomeStatus.needsIndividualImport,
                isNavTrackRoute: true,
              ),
              // The real case: recognised route, path on disk.
              ImportFileOutcome(
                fileName: '005.DAT.csv',
                formatName: 'Seacraft ENC log',
                status: ImportFileOutcomeStatus.needsIndividualImport,
                isNavTrackRoute: true,
                filePath: '/tmp/005.DAT.csv',
              ),
            ],
          ),
        );

        await tester.pumpWidget(_buildWidget(notifier));
        await tester.pump();

        expect(find.text('log.csv'), findsOneWidget);
        expect(find.text('no-path.csv'), findsOneWidget);
        expect(find.text('005.DAT.csv'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('import-summary-import-as-route')),
          findsOneWidget,
        );
      },
    );

    // A widget test driving the tap through to a real, pushed
    // NavTrackImportReviewPage (via getBaseOverrides()) was attempted here
    // and consistently hung for minutes regardless of pump strategy
    // (pumpAndSettle, bounded pumps, or a single pump) -- something in that
    // combination blocks on real I/O this harness does not stub out. Rather
    // than fabricate an unstable test, the tap handler's own two steps are
    // covered at their natural seams instead: `navigateToNavTrackReview` is
    // exercised directly by the nav_track feature's own tests (it is the
    // exact same function `global_drop_target.dart` and `app.dart` already
    // call), and the button-visibility test above covers the condition
    // this handler's precondition depends on (isNavTrackRoute && filePath
    // != null).
  });

  group('ImportSummaryStep - flagged findings (#2717)', () {
    testWidgets('the Review action sits under the flagged count and opens the '
        'quality inbox for the imported dives', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ids = ['d1', 'd2'];
      final notifier = _makeNotifier();
      notifier.state = notifier.state.copyWith(
        importResult: UnifiedImportResult(
          importedCounts: const {ImportEntityType.dives: 2},
          consolidatedCount: 0,
          skippedCount: 0,
          importedDiveIds: ids,
        ),
      );

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
            ),
          ),
          GoRoute(
            path: '/dives/quality',
            builder: (_, state) => Scaffold(
              body: Text('inbox ${state.uri.queryParameters['dive']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            importWizardNotifierProvider.overrideWith((_) => notifier),
            eligibleImportedDivesProvider(
              ImportedDiveIds(ids),
            ).overrideWith((ref) => const <String>[]),
            importedDivesOpenFindingsCountProvider(
              importedDivesFindingsKey(ids),
            ).overrideWith((ref) => Stream.value(3)),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final label = tester.getRect(find.text('3 items flagged for review'));
      final review = find.widgetWithText(TextButton, 'Review');
      expect(review, findsOneWidget);
      expect(tester.getRect(review).top, greaterThanOrEqualTo(label.bottom));

      await tester.tap(review);
      await tester.pumpAndSettle();

      expect(find.text('inbox d1,d2'), findsOneWidget);
    });
  });

  // A download filed under another profile reports its dives through
  // diverOutcomes alone, and those dives lack weather as much as any (#5336).
  testWidgets('offers conditions only once a download has fetched its own '
      '(#6272)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notifier = _makeNotifier();
    final state = notifier.state.copyWith(
      importResult: const UnifiedImportResult(
        importedCounts: {ImportEntityType.dives: 1},
        consolidatedCount: 0,
        skippedCount: 0,
        importedDiveIds: ['d1'],
      ),
    );
    notifier.state = state.copyWith(fetchingConditions: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importWizardNotifierProvider.overrideWith((_) => notifier),
          importedDivesMissingConditionsCountProvider(
            importedDivesFindingsKey(['d1']),
          ).overrideWith((_) => Stream.value(1)),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 dive is missing conditions'), findsNothing);

    notifier.state = state;
    await tester.pumpAndSettle();
    expect(find.text('1 dive is missing conditions'), findsOneWidget);
  });

  testWidgets('offers conditions for dives saved to another profile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notifier = _makeNotifier();
    notifier.state = notifier.state.copyWith(
      importResult: const UnifiedImportResult(
        importedCounts: {ImportEntityType.dives: 2},
        consolidatedCount: 0,
        skippedCount: 0,
        diverOutcomes: [
          DiverImportOutcome(
            diverId: 'mitchell',
            name: 'Mitchell',
            isNew: false,
            isActive: false,
            diveIds: ['m1', 'm2'],
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          importWizardNotifierProvider.overrideWith((_) => notifier),
          importedDivesMissingConditionsCountProvider(
            importedDivesFindingsKey(['m1', 'm2']),
          ).overrideWith((ref) => Stream.value(2)),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ImportSummaryStep(onDone: () {}, onViewDives: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 dives are missing conditions'), findsOneWidget);
  });
}
