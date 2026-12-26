// Issue #6194: the Backups page holds the history while it is open, so it has
// to read it again when the app comes back: a scheduled backup may have run
// from the background meanwhile.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/presentation/pages/backup_settings_page.dart';
import 'package:submersion/features/backup/presentation/providers/backup_copy_providers.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/quarantined_database_providers.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

class _FakeAdapter extends Fake implements BackupDatabaseAdapter {
  @override
  AppDatabase get database => throw UnimplementedError();
}

void main() {
  /// Pumps the page and returns how often the history was read.
  Future<(int Function(), SharedPreferences)> pumpPage(
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localeProvider.overrideWithValue('en'),
          sharedPreferencesProvider.overrideWithValue(prefs),
          backupServiceProvider.overrideWithValue(
            BackupService(
              dbAdapter: _FakeAdapter(),
              preferences: BackupPreferences(prefs),
            ),
          ),
          cloudStorageProviderProvider.overrideWithValue(null),
          accountGroupsProvider.overrideWith((ref) async => const []),
          backupCopyTargetProvider.overrideWith((ref) async => const NoCopy()),
          quarantinedDatabasesProvider.overrideWith((ref) async => const []),
          backupHistoryProvider.overrideWith((ref) async {
            reads++;
            return const [];
          }),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BackupSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (() => reads, prefs);
  }

  void send(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);

  testWidgets('coming back to the app shows a backup made meanwhile', (
    tester,
  ) async {
    final (reads, prefs) = await pumpPage(tester);
    expect(reads(), 1);
    expect(find.text('Not backed up yet'), findsOneWidget);

    send(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await BackupPreferences(prefs).setLastBackupTime(DateTime.now());
    send(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await tester.pumpAndSettle();

    expect(reads(), 2);
    expect(find.text('Not backed up yet'), findsNothing);
  });

  testWidgets('a window that only lost the focus lists nothing again', (
    tester,
  ) async {
    final (reads, _) = await pumpPage(tester);

    send(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await tester.pumpAndSettle();

    expect(reads(), 1);
  });
}
