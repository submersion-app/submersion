// Issue #6194: scrolling up from the bottom of the Backups page must move its
// rows by the finger's travel and nothing more. The sections above History
// are torn down while out of view; loading them again on the way back built
// them short and then grew them, which threw the history down the screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_usage_service.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/backup_settings.dart';
import 'package:submersion/features/backup/domain/entities/quarantined_database.dart';
import 'package:submersion/features/backup/presentation/pages/backup_settings_page.dart';
import 'package:submersion/features/backup/presentation/providers/backup_copy_providers.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/quarantined_database_providers.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
import 'package:submersion/features/settings/presentation/providers/data_row_status_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sign_in_again_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';

final _groups = groupAccounts(
  rows: [
    ConnectedAccount(
      id: 'gd-row',
      kind: AccountKind.googledrive,
      label: 'Google Drive',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  ],
  statusById: const {'gd-row': AccountStatus.signedIn},
  localLocationById: const {},
  usagesOf: (_) => const [AccountUsage(AccountUsageKind.databaseSync)],
);

final _history = [
  for (var i = 0; i < 15; i++)
    BackupRecord(
      id: 'r$i',
      filename: 'backup_$i.db',
      timestamp: DateTime(2026, 1, 28 - i),
      sizeBytes: 1000000,
      location: BackupLocation.local,
      diveCount: 5,
      siteCount: 2,
    ),
];

final _setAside = [
  for (var day = 1; day <= 2; day++)
    QuarantinedDatabase(
      path: 'copy_$day.db',
      kind: QuarantineKind.preRestore,
      quarantinedAt: DateTime.utc(2026, 1, day),
      files: ['copy_$day.db'],
      sizeBytes: 1000,
      status: QuarantinedDatabaseStatus.restorable,
    ),
];

class _FakeAdapter implements BackupDatabaseAdapter {
  @override
  Future<void> backup(String destinationPath, {String? note}) async {}

  @override
  Future<void> restore(
    String backupPath, {
    void Function(int, int)? onMigrationProgress,
  }) async {}

  @override
  Future<String> get databasePath async => 'fake.db';

  @override
  AppDatabase get database => throw UnimplementedError();

  @override
  String? get databaseKeyHex => null;
}

/// Answers a few frames later, as a read from disk or a server does.
Future<T> _later<T>(T value) =>
    Future.delayed(const Duration(milliseconds: 60), () => value);

void main() {
  /// Pumps the page at phone size and scrolls it to the bottom. Returns how
  /// often the set-aside databases were read.
  Future<int Function()> pumpAtBottom(
    WidgetTester tester, {
    required BackupCopyTarget target,
    List<QuarantinedDatabase> setAside = const [],
    String? lastCloudAccount,
    bool copyNeedsSignIn = false,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final backupPrefs = BackupPreferences(prefs);
    if (lastCloudAccount != null) {
      await backupPrefs.setLastBackupTime(DateTime.now());
      await backupPrefs.setLastBackupDestination(LastBackupDestination.cloud);
    }
    if (copyNeedsSignIn) {
      await backupPrefs.setCloudBackupEnabled(true);
      await backupPrefs.setLastCloudCopyMissing(true);
      await backupPrefs.setLastCloudCopyNeedsSignIn(true);
    }
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localeProvider.overrideWithValue('en'),
          sharedPreferencesProvider.overrideWithValue(prefs),
          backupServiceProvider.overrideWithValue(
            BackupService(dbAdapter: _FakeAdapter(), preferences: backupPrefs),
          ),
          cloudStorageProviderProvider.overrideWithValue(
            FakeCloudStorageProvider(),
          ),
          accountGroupsProvider.overrideWith((ref) => _later(_groups)),
          backupHistoryProvider.overrideWith((ref) => _later(_history)),
          backupCopyTargetProvider.overrideWith((ref) => _later(target)),
          lastBackupCloudAccountLabelProvider.overrideWith(
            (ref) => _later(lastCloudAccount),
          ),
          signInAgainGroupProvider(
            DataFeature.backup,
          ).overrideWith((ref) => _later(_groups.single)),
          quarantinedDatabasesProvider.overrideWith((ref) {
            reads++;
            return _later(setAside);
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
    final position = _position(tester);
    // The list learns its real length as it builds the last sections.
    for (var i = 0; i < 5; i++) {
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
    }
    return () => reads;
  }

  /// Drags slowly to the top and returns the furthest any visible text moved
  /// beyond the drag itself.
  Future<double> worstJumpScrollingUp(WidgetTester tester) async {
    const step = 5.0;
    final position = _position(tester);
    final gesture = await tester.startGesture(const Offset(200, 400));
    // Past the touch slop, so every later step scrolls in full.
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    var worst = 0.0;
    while (position.pixels > step) {
      final before = _visibleTextTops(tester);
      await gesture.moveBy(const Offset(0, step));
      await tester.pump(const Duration(milliseconds: 16));
      final after = _visibleTextTops(tester);
      expect(
        before.keys.where(after.containsKey),
        isNotEmpty,
        reason: 'every row on screen was thrown off it in one step',
      );
      for (final MapEntry(key: text, value: top) in before.entries) {
        final now = after[text];
        if (now == null) continue;
        final extra = (now - top - step).abs();
        if (extra > worst) worst = extra;
      }
    }
    await gesture.up();
    await tester.pumpAndSettle();
    return worst;
  }

  testWidgets('set-aside databases do not push the history down when they '
      'scroll back in', (tester) async {
    final reads = await pumpAtBottom(
      tester,
      target: const NoCopy(),
      setAside: _setAside,
    );

    expect(await worstJumpScrollingUp(tester), lessThan(1));
    expect(find.text('Back up automatically'), findsOneWidget);
    expect(reads(), 1);
  });

  testWidgets('the rows a cloud copy adds do not push the history down when '
      'they scroll back in', (tester) async {
    await pumpAtBottom(tester, target: CopyFollowsSync(_groups.single));

    expect(await worstJumpScrollingUp(tester), lessThan(1));
    expect(find.text('Back up automatically'), findsOneWidget);
  });

  testWidgets('the Sign in again button does not push the rows below it down '
      'when it scrolls back in', (tester) async {
    await pumpAtBottom(
      tester,
      target: CopyFollowsSync(_groups.single),
      copyNeedsSignIn: true,
    );

    expect(await worstJumpScrollingUp(tester), lessThan(1));
    expect(find.text('Sign in again'), findsOneWidget);
  });

  testWidgets('set-aside databases stay on screen while they are read '
      'again', (tester) async {
    final reads = await pumpAtBottom(
      tester,
      target: const NoCopy(),
      setAside: _setAside,
    );
    final section = find.text('Set-aside databases');
    await tester.scrollUntilVisible(
      section,
      -100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final rows = find.byIcon(Icons.restore_page_outlined);
    expect(rows, findsNWidgets(2));
    final top = tester.getTopLeft(find.text('History')).dy;

    ProviderScope.containerOf(
      tester.element(section),
    ).invalidate(quarantinedDatabasesProvider);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    expect(reads(), 2);
    expect(rows, findsNWidgets(2));
    expect(tester.getTopLeft(find.text('History')).dy, top);
    await tester.pumpAndSettle();
  });

  testWidgets('a long account name in the status line does not push the rows '
      'below it down', (tester) async {
    const account = 'dive-log-backups @ storage.a-long-host-name.example.com';
    await pumpAtBottom(
      tester,
      target: const NoCopy(),
      lastCloudAccount: account,
    );

    expect(await worstJumpScrollingUp(tester), lessThan(1));
    expect(find.textContaining(account), findsOneWidget);
  });
}

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// Where each text on screen below the app bar sits.
Map<Element, double> _visibleTextTops(WidgetTester tester) => {
  for (final element in find.byType(Text).evaluate())
    if ((element.renderObject! as RenderBox).localToGlobal(Offset.zero).dy
        case final top when top > 60 && top < 780)
      element: top,
};
