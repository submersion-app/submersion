import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/presentation/providers/backup_history_view_provider.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_calendar_view.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_history_section.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_history_tile.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

BackupRecord _rec(String id, DateTime t) => BackupRecord(
  id: id,
  filename: '$id.db',
  timestamp: t,
  sizeBytes: 2048,
  location: BackupLocation.local,
  diveCount: 3,
  siteCount: 2,
);

final _history = [
  _rec('dec5', DateTime(2026, 12, 5, 2)),
  _rec('dec4', DateTime(2026, 12, 4, 2)),
  _rec('nov30', DateTime(2026, 11, 30, 2)),
];

Finder get _switch => find.byType(SegmentedButton<BackupHistoryView>);

Future<SharedPreferences> _pump(
  WidgetTester tester, {
  required List<BackupRecord> history,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final shared = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(400, 1600) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(shared),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        backupHistoryProvider.overrideWith((ref) async => history),
        backupDeviceIdProvider.overrideWith((ref) async => null),
        peerDeviceNamesProvider.overrideWith(
          (ref) => Stream.value(const <String, String>{}),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(child: BackupHistorySection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return shared;
}

void main() {
  testWidgets('no switch on an empty history', (tester) async {
    await _pump(tester, history: const []);
    expect(_switch, findsNothing);
    expect(find.text('No backups yet'), findsOneWidget);
  });

  testWidgets('List is the default', (tester) async {
    await _pump(tester, history: _history);
    expect(_switch, findsOneWidget);
    expect(find.byType(BackupHistoryTile), findsNWidgets(3));
    expect(find.byType(BackupCalendarView), findsNothing);
  });

  testWidgets('choosing Calendar shows the month and saves the choice', (
    tester,
  ) async {
    final shared = await _pump(tester, history: _history);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    expect(find.byType(BackupCalendarView), findsOneWidget);
    expect(find.text('December 2026'), findsOneWidget);
    // Only the selected day's row.
    expect(find.byType(BackupHistoryTile), findsOneWidget);
    expect(shared.getString('backup_history_view'), 'calendar');

    await tester.tap(find.text('List'));
    await tester.pumpAndSettle();
    expect(find.byType(BackupHistoryTile), findsNWidgets(3));
    expect(shared.getString('backup_history_view'), 'list');
  });

  testWidgets('a saved Calendar choice opens in Calendar', (tester) async {
    await _pump(
      tester,
      history: _history,
      prefs: const {'backup_history_view': 'calendar'},
    );
    expect(find.byType(BackupCalendarView), findsOneWidget);
  });

  testWidgets('an unknown saved value falls back to List', (tester) async {
    await _pump(
      tester,
      history: _history,
      prefs: const {'backup_history_view': 'timeline'},
    );
    expect(find.byType(BackupCalendarView), findsNothing);
    expect(find.byType(BackupHistoryTile), findsNWidgets(3));
  });

  testWidgets('rows under the calendar keep their actions', (tester) async {
    await _pump(
      tester,
      history: _history,
      prefs: const {'backup_history_view': 'calendar'},
    );
    await tester.tap(
      find.descendant(
        of: find.byType(BackupHistoryTile),
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Restore'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });
}
