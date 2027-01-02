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
import 'package:submersion/features/data_quality/presentation/pages/import_notes_action.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/l10n_test_helpers.dart';
import '../../../helpers/test_database.dart';

/// No findings, over a timer-free stream.
class _FakeFindingsRepository implements QualityFindingsRepository {
  @override
  Stream<List<QualityFinding>> watchFindings({String? diverId}) =>
      Stream.value(const []);

  @override
  Stream<int> watchOpenCount({String? diverId}) => Stream.value(0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<Widget> _page() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      qualityFindingsRepositoryProvider.overrideWithValue(
        _FakeFindingsRepository(),
      ),
      sharedPreferencesProvider.overrideWithValue(prefs),
      validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
      settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
    ],
    // Pinned so the English finders survive a non-English host locale.
    child: localizedMaterialApp(
      locale: const Locale('en'),
      home: const DataQualityInboxPage(),
    ),
  );
}

/// Issue #6332: the inbox cleans the notes an earlier Diving Log import wrote.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    QualityScanScheduler.enabled = false;
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  const needless = 'Great reef.\n\nGas / computer settings: Air';

  Future<void> seed(WidgetTester tester, String notes) =>
      tester.runAsync(() async {
        final db = DatabaseService.instance.database;
        final t = DateTime.utc(2026).millisecondsSinceEpoch;
        await db
            .into(db.dives)
            .insert(
              DivesCompanion(
                id: const Value('dive-1'),
                notes: Value(notes),
                diveDateTime: Value(t),
                createdAt: Value(t),
                updatedAt: Value(t),
              ),
            );
        await db
            .into(db.diveDataSources)
            .insert(
              DiveDataSourcesCompanion(
                id: const Value('src'),
                diveId: const Value('dive-1'),
                isPrimary: const Value(true),
                sourceFileFormat: const Value('divingLogSqlite'),
                importedAt: Value(DateTime.utc(2026)),
                createdAt: Value(DateTime.utc(2026)),
              ),
            );
      });

  Future<String> notes(WidgetTester tester) async {
    final db = DatabaseService.instance.database;
    final row = await tester.runAsync(() => db.select(db.dives).getSingle());
    return row!.notes;
  }

  final menu = find.byType(PopupMenuButton<void>);

  testWidgets('no menu when no dive has such lines', (tester) async {
    await seed(tester, 'Great reef.');
    await tester.pumpWidget(await _page());
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
  });

  testWidgets('confirming cleans the notes, and Undo puts them back', (
    tester,
  ) async {
    await seed(tester, needless);
    await tester.pumpWidget(await _page());
    await tester.pumpAndSettle();

    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Clean up Diving Log notes (1)'), findsOneWidget);
    await tester.tap(find.byKey(cleanImportNotesKey));
    await tester.pumpAndSettle();
    expect(find.text('Clean up the notes of 1 dive?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Cleaned up the notes of 1 dive'), findsOneWidget);
    expect(await notes(tester), 'Great reef.');
    expect(menu, findsNothing);

    await tester.tap(find.text('Undo'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(await notes(tester), needless);
    expect(menu, findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 11));
  });

  testWidgets('cancelling changes nothing', (tester) async {
    await seed(tester, needless);
    await tester.pumpWidget(await _page());
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(cleanImportNotesKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await notes(tester), needless);
  });
}
