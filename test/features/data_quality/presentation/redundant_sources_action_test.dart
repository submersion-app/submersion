import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart'
    show DiveDataSourcesCompanion, DivesCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_page.dart';
import 'package:submersion/features/data_quality/presentation/pages/redundant_sources_action.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/l10n_test_helpers.dart';
import '../../../helpers/test_database.dart';

/// Findings repository stub with a timer-free stream, recording what the
/// action resolves and reopens.
class _FakeFindingsRepository implements QualityFindingsRepository {
  _FakeFindingsRepository(this.findings);
  final List<QualityFinding> findings;
  final resolved = <String>[];
  final reopened = <String>[];

  @override
  Stream<List<QualityFinding>> watchFindings({String? diverId}) =>
      Stream.value(findings);

  @override
  Stream<int> watchOpenCount({String? diverId}) => Stream.value(
    findings.where((f) => f.status == QualityStatus.open).length,
  );

  @override
  Future<void> resolveAll(Iterable<String> ids) async => resolved.addAll(ids);

  @override
  Future<void> reopenAll(Iterable<String> ids) async => reopened.addAll(ids);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

QualityFinding _conflict(String sourceId) => QualityFinding(
  id: 'f-$sourceId',
  diveId: 'dive-1',
  detectorId: 'source_conflict',
  detectorVersion: 3,
  category: QualityCategory.source,
  severity: QualitySeverity.info,
  status: QualityStatus.open,
  params: {'sourceId': sourceId, 'primarySeconds': 2880, 'sourceSeconds': 480},
  createdAt: DateTime.utc(2026, 7, 17),
  updatedAt: DateTime.utc(2026, 7, 17),
);

QualityFinding _gap() => QualityFinding(
  id: 'f-gap',
  diveId: 'dive-1',
  detectorId: 'sample_gap',
  detectorVersion: 1,
  category: QualityCategory.profile,
  severity: QualitySeverity.warning,
  status: QualityStatus.open,
  params: const {'gapSeconds': 120, 'atSeconds': 600},
  createdAt: DateTime.utc(2026, 7, 17),
  updatedAt: DateTime.utc(2026, 7, 17),
);

Future<Widget> _page(_FakeFindingsRepository repo) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      qualityFindingsRepositoryProvider.overrideWithValue(repo),
      sharedPreferencesProvider.overrideWithValue(prefs),
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    // Pinned so the English finders survive a non-English host locale.
    child: localizedMaterialApp(
      locale: const Locale('en'),
      home: const DataQualityInboxPage(),
    ),
  );
}

/// Issue #4574: the inbox removes redundant file sources in one batch.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    QualityScanScheduler.enabled = false;
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
    final db = DatabaseService.instance.database;
    final t = DateTime.utc(2026, 5, 7, 14, 6).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(t),
            createdAt: Value(t),
            updatedAt: Value(t),
          ),
        );
    for (final (id, primary) in [('dl', true), ('file', false)]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion(
              id: Value(id),
              diveId: const Value('dive-1'),
              isPrimary: Value(primary),
              computerModel: const Value('Perdix'),
              sourceFileFormat: Value(primary ? null : 'uddf'),
              rawData: Value(primary ? Uint8List.fromList([1, 2, 3]) : null),
              importedAt: Value(DateTime.utc(2026)),
              createdAt: Value(DateTime.utc(2026)),
            ),
          );
    }
    await ProfileSeriesRepository().insertSeries(
      diveId: 'dive-1',
      sourceId: 'dl',
      isPrimary: true,
      samples: const [ProfileSample(timestamp: 0, depth: 10.0)],
      now: 1000,
    );
  });

  Future<Set<String>> sourceIds(WidgetTester tester) async {
    final db = DatabaseService.instance.database;
    final rows = await tester.runAsync(
      () => db.select(db.diveDataSources).get(),
    );
    return {for (final r in rows!) r.id};
  }

  Future<void> openSources(WidgetTester tester) async {
    final chip = find.widgetWithText(FilterChip, 'Sources (1)');
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  testWidgets('the button shows only under Sources with a source conflict', (
    tester,
  ) async {
    await tester.pumpWidget(
      await _page(_FakeFindingsRepository([_conflict('file'), _gap()])),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(removeRedundantSourcesKey), findsNothing);

    await openSources(tester);
    expect(find.byKey(removeRedundantSourcesKey), findsOneWidget);
  });

  testWidgets('confirming removes the source, resolves its finding, and '
      'Undo brings both back', (tester) async {
    await seed(tester);
    final repo = _FakeFindingsRepository([_conflict('file')]);
    await tester.pumpWidget(await _page(repo));
    await tester.pumpAndSettle();
    await openSources(tester);

    await tester.tap(find.byKey(removeRedundantSourcesKey));
    await tester.pumpAndSettle();
    expect(find.text('Remove 1 redundant file source?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Removed 1 file source'), findsOneWidget);
    expect(await sourceIds(tester), {'dl'});
    expect(repo.resolved, ['f-file']);

    await tester.tap(find.text('Undo'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(await sourceIds(tester), {'dl', 'file'});
    expect(repo.reopened, ['f-file']);
    await tester.pumpAndSettle(const Duration(seconds: 11));
  });

  testWidgets('cancelling the dialog removes nothing', (tester) async {
    await seed(tester);
    final repo = _FakeFindingsRepository([_conflict('file')]);
    await tester.pumpWidget(await _page(repo));
    await tester.pumpAndSettle();
    await openSources(tester);

    await tester.tap(find.byKey(removeRedundantSourcesKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(await sourceIds(tester), {'dl', 'file'});
    expect(repo.resolved, isEmpty);
  });

  testWidgets('a source that is not safe to remove is left and named so', (
    tester,
  ) async {
    // No downloaded recording beside it: the file source is the only copy.
    final repo = _FakeFindingsRepository([_conflict('file')]);
    await tester.pumpWidget(await _page(repo));
    await tester.pumpAndSettle();
    await openSources(tester);

    await tester.tap(find.byKey(removeRedundantSourcesKey));
    await tester.pumpAndSettle();

    expect(find.text('Remove 1 redundant file source?'), findsNothing);
    expect(
      find.text('No file source here can be removed safely'),
      findsOneWidget,
    );
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });
}
