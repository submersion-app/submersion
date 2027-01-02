import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart' show DivesCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_page.dart';
import 'package:submersion/features/data_quality/presentation/pages/profile_duplicates_action.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/widgets/combine_dives_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/l10n_test_helpers.dart';
import '../../../helpers/profile_match_fixtures.dart';
import '../../../helpers/test_database.dart';

class _FakeFindingsRepository implements QualityFindingsRepository {
  _FakeFindingsRepository(this.findings);
  final List<QualityFinding> findings;

  @override
  Stream<List<QualityFinding>> watchFindings({String? diverId}) =>
      Stream.value(findings);

  @override
  Stream<int> watchOpenCount({String? diverId}) =>
      Stream.value(findings.length);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QualityFinding _duplicate({required bool byProfile}) => QualityFinding(
  id: 'f1',
  diveId: 'first',
  relatedDiveId: 'second',
  detectorId: 'duplicate',
  detectorVersion: 5,
  category: QualityCategory.duplicate,
  severity: QualitySeverity.critical,
  status: QualityStatus.open,
  params: {
    'score': 0.95,
    'timeDiffMinutes': 70,
    if (byProfile) 'profileMatch': true,
    if (byProfile) 'clockDiffSeconds': 4200,
  },
  createdAt: DateTime.utc(2026, 7, 17),
  updatedAt: DateTime.utc(2026, 7, 17),
);

/// The inbox button that merges the pairs found by profile (issue #6392).
void main() {
  setUp(() async {
    await setUpTestDatabase();
    QualityScanScheduler.enabled = false;
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  Future<void> open(WidgetTester tester, QualityFinding finding) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          qualityFindingsRepositoryProvider.overrideWithValue(
            _FakeFindingsRepository([finding]),
          ),
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: localizedMaterialApp(
          locale: const Locale('en'),
          home: const DataQualityInboxPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(mergeProfileDuplicatesKey), findsNothing);
    final chip = find.widgetWithText(FilterChip, 'Duplicates (1)');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  /// Lets the database work behind a tap finish, then the frames it causes.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<Set<String>> diveIds(WidgetTester tester) async {
    final db = DatabaseService.instance.database;
    final rows = await tester.runAsync(() => db.select(db.dives).get());
    return {for (final r in rows!) r.id};
  }

  /// One dive on two computers, the second an hour and ten minutes late.
  Future<void> logPair(
    WidgetTester tester, {
    DepthKnots second = reefDive,
  }) async {
    await tester.runAsync(() async {
      final dives = DiveRepository();
      final at = DateTime.utc(2026, 5, 3, 10);
      await dives.createDive(
        recordedDive('first', at, recordDive(reefDive), model: 'Petrel 3'),
      );
      await dives.createDive(
        recordedDive(
          'second',
          at.add(const Duration(minutes: 70)),
          recordDive(second, ripple: 0.2),
          model: 'Nerd 2',
        ),
      );
      final db = DatabaseService.instance.database;
      await (db.update(db.dives)..where((d) => d.id.equals('first'))).write(
        const DivesCompanion(createdAt: Value(1000)),
      );
    });
  }

  testWidgets('a duplicate found by time alone has no merge button', (
    tester,
  ) async {
    await open(tester, _duplicate(byProfile: false));
    expect(find.byKey(mergeProfileDuplicatesKey), findsNothing);
  });

  testWidgets('dives that no longer match leave everything as it is', (
    tester,
  ) async {
    await open(tester, _duplicate(byProfile: true));
    await tester.tap(find.byKey(mergeProfileDuplicatesKey));
    await settle(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('lists the pair, merges it and takes it back', (tester) async {
    await logPair(tester);
    await open(tester, _duplicate(byProfile: true));
    await tester.tap(find.byKey(mergeProfileDuplicatesKey));
    await settle(tester);
    expect(find.textContaining('Clocks 1h 10m apart'), findsOneWidget);

    await tester.tap(find.text('Merge 1 dive'));
    await settle(tester);
    expect(await diveIds(tester), {'first'});
    expect(find.text('Merged 1 dive'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await diveIds(tester), {'first', 'second'});
  });

  testWidgets('Consolidate on one card lets the diver keep the other dive', (
    tester,
  ) async {
    await logPair(tester);
    await open(tester, _duplicate(byProfile: true));
    await tester.tap(find.text('Consolidate'));
    await settle(tester);
    expect(find.textContaining('Clocks 1h 10m apart'), findsOneWidget);

    await tester.tap(find.byTooltip('Keep the other dive'));
    await tester.pump();
    await tester.tap(find.text('Merge 1 dive'));
    await settle(tester);
    expect(await diveIds(tester), {'second'});
  });

  testWidgets('Consolidate on a pair that no longer matches opens the combine '
      'dialog', (tester) async {
    await logPair(tester, second: wallDive);
    await open(tester, _duplicate(byProfile: true));
    await tester.tap(find.text('Consolidate'));
    await settle(tester);
    expect(find.byType(BottomSheet), findsNothing);
    final dialog = tester.widget<CombineDivesDialog>(
      find.byType(CombineDivesDialog),
    );
    expect(dialog.diveIds, unorderedEquals(['first', 'second']));
    expect(dialog.consolidateOnly, isTrue);
  });

  testWidgets('Consolidate says nothing changed when a dive is gone', (
    tester,
  ) async {
    await logPair(tester);
    await open(tester, _duplicate(byProfile: true));
    await tester.runAsync(() => DiveRepository().bulkDeleteDives(['second']));
    await tester.tap(find.text('Consolidate'));
    await settle(tester);
    expect(find.byType(CombineDivesDialog), findsNothing);
    expect(find.text('Nothing to repair here'), findsOneWidget);
  });

  testWidgets('a pair that no longer matches is scanned again', (tester) async {
    await logPair(tester, second: wallDive);
    final finding = _duplicate(byProfile: true);
    await tester.runAsync(
      () => QualityFindingsRepository().applyScanResults(
        scopeDiveIds: {'first', 'second'},
        ranDetectorIds: {'duplicate'},
        produced: [finding],
      ),
    );
    await open(tester, finding);
    QualityScanScheduler.enabled = true;
    await tester.tap(find.byKey(mergeProfileDuplicatesKey));
    await settle(tester);
    final left = await tester.runAsync(
      () => QualityFindingsRepository().getFindings(),
    );
    expect(left!.where((f) => f.detectorId == 'duplicate'), isEmpty);
  });

  testWidgets('a dive deleted under the open overview is not merged', (
    tester,
  ) async {
    await logPair(tester);
    await open(tester, _duplicate(byProfile: true));
    await tester.tap(find.byKey(mergeProfileDuplicatesKey));
    await settle(tester);
    await tester.runAsync(() => DiveRepository().bulkDeleteDives(['second']));

    await tester.tap(find.text('Merge 1 dive'));
    await settle(tester);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Nothing to repair here'), findsOneWidget);
    expect(await diveIds(tester), {'first'});
  });
}
