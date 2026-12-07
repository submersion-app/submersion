// Issue #3503: the "count backups from all devices" switch, its confirmation,
// and lowering "Keep" while it is on.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_group.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/account_usage_service.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/repositories/backup_preferences.dart';
import 'package:submersion/features/backup/data/services/backup_attribution.dart';
import 'package:submersion/features/backup/data/services/backup_service.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/backup_settings.dart';
import 'package:submersion/features/backup/domain/entities/backup_type.dart';
import 'package:submersion/features/backup/presentation/providers/backup_copy_providers.dart';
import 'package:submersion/features/backup/presentation/providers/backup_providers.dart';
import 'package:submersion/features/backup/presentation/providers/cross_device_retention_providers.dart';
import 'package:submersion/features/backup/presentation/providers/quarantined_database_providers.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_storage_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/unused_backup_database_adapter.dart';

class _Device extends SyncRepository {
  @override
  Future<String> getDeviceId() async => 'dev-A';

  @override
  Future<String?> getSyncAccountId() async => 'acct';
}

/// [_Device] whose account lookup waits on [hold] while one is set.
class _HeldDevice extends _Device {
  Completer<void>? hold;

  @override
  Future<String?> getSyncAccountId() async {
    await hold?.future;
    return super.getSyncAccountId();
  }
}

/// Holds every listing until [release] is called.
class _GatedCloud extends FakeCloudStorageProvider {
  final gate = Completer<void>();

  void release() => gate.complete();

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async {
    await gate.future;
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}

/// A backup of this app still in flight.
class _RunningBackupOp extends StateNotifier<BackupOperationState>
    implements BackupOperationNotifier {
  _RunningBackupOp()
    : super(
        const BackupOperationState(status: BackupOperationStatus.inProgress),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _t = DateTime.utc(2026);
final _stamp = DateFormat('yyyy-MM-dd_HHmmss');

final _syncing = groupAccounts(
  rows: [
    ConnectedAccount(
      id: 'acct',
      kind: AccountKind.dropbox,
      label: 'Dropbox',
      createdAt: _t,
      updatedAt: _t,
    ),
  ],
  statusById: const {'acct': AccountStatus.signedIn},
  localLocationById: const {},
  usagesOf: (_) => const [AccountUsage(AccountUsageKind.databaseSync)],
).holding('acct');

void main() {
  late SharedPreferences prefs;
  late FakeCloudStorageProvider cloud;

  /// Seeds a backup [daysAgo] old from another device; returns its name.
  String seed(int daysAgo) {
    final at = DateTime.now().subtract(Duration(days: daysAgo));
    final name =
        'submersion_backup_${_stamp.format(at)}__d${deviceTag('dev-B')}.db';
    cloud.seedFile(name, Uint8List.fromList([1, 2, 3]), modified: at);
    return name;
  }

  Future<void> pump(
    WidgetTester tester, {
    BackupCopyTarget? target,
    Map<String, Object> initial = const {},
    bool backupRunning = false,
    SyncRepository? device,
  }) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'backup_cloud_enabled': true,
      'backup_retention_count': 5,
      ...initial,
    });
    prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localeProvider.overrideWithValue('en'),
          sharedPreferencesProvider.overrideWithValue(prefs),
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          backupServiceProvider.overrideWithValue(
            BackupService(
              dbAdapter: UnusedBackupDatabaseAdapter(),
              preferences: BackupPreferences(prefs),
              cloudProvider: cloud,
              syncRepository: device ?? _Device(),
            ),
          ),
          backupCopyTargetProvider.overrideWith(
            (ref) async => target ?? CopyFollowsSync(_syncing),
          ),
          quarantinedDatabasesProvider.overrideWith((ref) async => const []),
          if (backupRunning)
            backupOperationProvider.overrideWith((ref) => _RunningBackupOp()),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(child: BackupStorageSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final switchTile = find.widgetWithText(
    SwitchListTile,
    'Count backups from all devices',
  );
  bool isOn(WidgetTester tester) =>
      tester.widget<SwitchListTile>(switchTile).value;
  bool savedOn() =>
      BackupPreferences(prefs).getSettings().crossDeviceRetentionFor('acct');
  bool has(String name) => cloud.bytesOf(name) != null;

  setUp(() => cloud = FakeCloudStorageProvider());

  // Issue #5412: the rows sit under a heading that says what they are, and
  // Password protection and set-aside databases are groups of their own on
  // the page rather than part of this section.
  testWidgets('heads its rows Storage and holds only them', (tester) async {
    await pump(tester);
    expect(find.text('Storage'), findsOneWidget);
    expect(find.text('Advanced'), findsNothing);
    expect(find.text('Password protection'), findsNothing);
  });

  testWidgets('no switch without a cloud copy', (tester) async {
    await pump(tester, target: const NoCopy());
    expect(switchTile, findsNothing);
  });

  testWidgets('the switch is off by default', (tester) async {
    await pump(tester);
    expect(isOn(tester), isFalse);
    expect(
      find.text('Off: this device removes only the backups it made'),
      findsOneWidget,
    );
  });

  testWidgets('nothing to remove: it turns on with no dialog', (tester) async {
    await pump(tester);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(savedOn(), isTrue);
    expect(isOn(tester), isTrue);
    expect(find.textContaining('keeps the last 5 backups'), findsOneWidget);
  });

  testWidgets('the switch is disabled while turning it on is in flight', (
    tester,
  ) async {
    final gated = _GatedCloud();
    cloud = gated;
    await pump(tester);
    await tester.tap(switchTile);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(switchTile).onChanged, isNull);

    expect(
      tester
          .widget<ListTile>(
            find.widgetWithText(ListTile, 'Keep the last 5 backups'),
          )
          .enabled,
      isFalse,
    );

    gated.release();
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(switchTile).onChanged, isNotNull);
    expect(isOn(tester), isTrue);
  });

  testWidgets('leaving the page while it runs does not throw', (tester) async {
    final gated = _GatedCloud();
    cloud = gated;
    await pump(tester);
    await tester.tap(switchTile);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());

    gated.release();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('one backup in the folder reads in the singular', (tester) async {
    seed(3);
    await pump(
      tester,
      initial: {'backup_retention_all_devices_account': 'acct'},
    );
    expect(find.text('1 backup in the cloud folder uses 3 B'), findsOneWidget);
  });

  testWidgets('the folder footprint leaves out copies in another account', (
    tester,
  ) async {
    seed(3);
    final elsewhere = BackupRecord(
      id: 'elsewhere',
      filename: 'submersion_backup_2026-01-01_090000.db',
      timestamp: DateTime(2026),
      sizeBytes: 500,
      location: BackupLocation.cloud,
      cloudFileId: 'gone',
      cloudAccountId: 'other',
    );
    await pump(
      tester,
      initial: {
        'backup_retention_all_devices_account': 'acct',
        'backup_history': jsonEncode([elsewhere.toJson()]),
      },
    );
    expect(find.text('1 backup in the cloud folder uses 3 B'), findsOneWidget);
  });

  testWidgets('a second change while one runs starts nothing', (tester) async {
    for (var d = 2; d <= 8; d++) {
      seed(d);
    }
    final gated = _GatedCloud();
    final seeded = cloud;
    for (final f in await seeded.listFiles()) {
      gated.seedFile(f.name, seeded.bytesOf(f.name)!, modified: f.modifiedTime);
    }
    cloud = gated;
    await pump(
      tester,
      initial: {
        'backup_retention_count': 10,
        'backup_retention_all_devices_account': 'acct',
      },
    );
    gated.release();
    await tester.pumpAndSettle();
    final gate2 = _GatedCloud();
    for (final f in await gated.listFiles()) {
      gate2.seedFile(f.name, gated.bytesOf(f.name)!, modified: f.modifiedTime);
    }
    cloud = gate2;
    await pump(
      tester,
      initial: {
        'backup_retention_count': 10,
        'backup_retention_all_devices_account': 'acct',
      },
    );
    await tester.tap(find.text('Keep the last 10 backups'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('5').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // The first change is still listing: neither control starts another.
    final keep = find.widgetWithText(ListTile, 'Keep the last 10 backups');
    expect(tester.widget<ListTile>(keep).enabled, isFalse);
    expect(tester.widget<SwitchListTile>(switchTile).onChanged, isNull);
    await tester.tap(keep, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(SimpleDialog), findsNothing);

    gate2.release();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('with the switch on, the page lists the folder once', (
    tester,
  ) async {
    seed(3);
    await pump(
      tester,
      initial: {'backup_retention_all_devices_account': 'acct'},
    );
    expect(find.text('1 backup in the cloud folder uses 3 B'), findsOneWidget);
    expect(cloud.operationLog.where((o) => o == 'list'), hasLength(1));
  });

  testWidgets('the folder footprint counts only what the folder holds', (
    tester,
  ) async {
    seed(3);
    final goneElsewhere = BackupRecord(
      id: 'gone',
      filename: 'submersion_backup_2026-01-01_090000.db',
      timestamp: DateTime(2026),
      sizeBytes: 500,
      location: BackupLocation.both,
      cloudFileId: 'deleted-by-another-device',
      cloudAccountId: 'acct',
      localPath: '/backups/gone.db',
    );
    await pump(
      tester,
      initial: {
        'backup_retention_all_devices_account': 'acct',
        'backup_history': jsonEncode([goneElsewhere.toJson()]),
      },
    );
    expect(find.text('1 backup in the cloud folder uses 3 B'), findsOneWidget);
  });

  testWidgets('turning it off needs no dialog and deletes nothing', (
    tester,
  ) async {
    final name = seed(3);
    await pump(
      tester,
      initial: {'backup_retention_all_devices_account': 'acct'},
    );
    expect(isOn(tester), isTrue);
    await tester.tap(switchTile);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(savedOn(), isFalse);
    expect(has(name), isTrue);
  });

  group('Keep all (issue #4535)', () {
    const keepAll = BackupSettings.keepAllRetentionCount;

    testWidgets('the tile says every backup is kept', (tester) async {
      await pump(tester, initial: {'backup_retention_count': keepAll});
      expect(find.text('Keep all backups'), findsOneWidget);
      expect(
        find.text('Backups are never removed automatically'),
        findsOneWidget,
      );
      expect(find.textContaining('$keepAll'), findsNothing);
    });

    testWidgets('choosing Keep all saves it', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Keep the last 5 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep all'));
      await tester.pumpAndSettle();
      expect(BackupPreferences(prefs).getSettings().keepsAll, isTrue);
      expect(find.text('Keep all backups'), findsOneWidget);
    });

    testWidgets('a typed count is saved and shown', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Keep the last 5 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom number…'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '365');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(BackupPreferences(prefs).getSettings().retentionCount, 365);
      expect(find.text('Keep the last 365 backups'), findsOneWidget);
    });

    testWidgets('the all-devices switch, on, says nothing is removed', (
      tester,
    ) async {
      await pump(
        tester,
        initial: {
          'backup_retention_count': keepAll,
          'backup_retention_all_devices_account': 'acct',
        },
      );
      expect(isOn(tester), isTrue);
      expect(
        find.text(
          'Keep all is on, so this device removes no backups from the cloud '
          'folder. Pinned backups are kept.',
        ),
        findsOneWidget,
      );
    });
  });

  group('with backups to remove', () {
    late List<String> names;
    setUp(() => names = [for (var d = 2; d <= 8; d++) seed(d)]);

    testWidgets('Cancel leaves it off and deletes nothing', (tester) async {
      await pump(tester);
      await tester.tap(switchTile);
      await tester.pumpAndSettle();
      expect(find.text('Remove 2 backups?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(savedOn(), isFalse);
      expect(names.every(has), isTrue);
    });

    testWidgets('confirming deletes exactly the listed backups', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(switchTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove 2 backups'));
      await tester.pumpAndSettle();

      expect(savedOn(), isTrue);
      expect(
        [for (final n in names) has(n)],
        [...List.filled(5, true), false, false],
      );
      expect(
        find.text('Removed 2 backups from the cloud folder'),
        findsOneWidget,
      );
    });

    testWidgets('a failed listing says so and stays off', (tester) async {
      await pump(tester);
      cloud.failLists = true;
      await tester.tap(switchTile);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not read the cloud backup folder, so nothing was changed.',
        ),
        findsOneWidget,
      );
      expect(savedOn(), isFalse);
    });

    testWidgets('lowering Keep while on asks first; Cancel keeps it', (
      tester,
    ) async {
      await pump(
        tester,
        initial: {
          'backup_retention_count': 10,
          'backup_retention_all_devices_account': 'acct',
        },
      );
      await tester.tap(find.text('Keep the last 10 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5').last);
      await tester.pumpAndSettle();
      expect(find.text('Remove 2 backups?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(BackupPreferences(prefs).getSettings().retentionCount, 10);
      expect(names.every(has), isTrue);
    });

    testWidgets('lowering Keep while on and confirming saves and prunes', (
      tester,
    ) async {
      await pump(
        tester,
        initial: {
          'backup_retention_count': 10,
          'backup_retention_all_devices_account': 'acct',
        },
      );
      await tester.tap(find.text('Keep the last 10 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove 2 backups'));
      await tester.pumpAndSettle();
      expect(BackupPreferences(prefs).getSettings().retentionCount, 5);
      expect(has(names.last), isFalse);
    });

    testWidgets('going from Keep all to a number asks first', (tester) async {
      await pump(
        tester,
        initial: {
          'backup_retention_count': BackupSettings.keepAllRetentionCount,
          'backup_retention_all_devices_account': 'acct',
        },
      );
      await tester.tap(find.text('Keep all backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5').last);
      await tester.pumpAndSettle();
      expect(find.text('Remove 2 backups?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(BackupPreferences(prefs).getSettings().keepsAll, isTrue);
      expect(names.every(has), isTrue);
    });

    testWidgets('raising Keep needs no dialog', (tester) async {
      await pump(
        tester,
        initial: {'backup_retention_all_devices_account': 'acct'},
      );
      await tester.tap(find.text('Keep the last 5 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('10').last);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(BackupPreferences(prefs).getSettings().retentionCount, 10);
    });

    testWidgets('lowering Keep with the switch off and nothing of this '
        "device's to remove needs no dialog", (tester) async {
      await pump(tester, initial: {'backup_retention_count': 10});
      await tester.tap(find.text('Keep the last 10 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5').last);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(names.every(has), isTrue);
    });

    testWidgets('when on, the footprint describes the cloud folder', (
      tester,
    ) async {
      await pump(
        tester,
        initial: {'backup_retention_all_devices_account': 'acct'},
      );
      expect(
        find.text('7 backups in the cloud folder use 21 B'),
        findsOneWidget,
      );
    });
  });

  group("this device's own backups (issue #5304)", () {
    /// A backup [daysAgo] old written by this device, in the cloud folder
    /// only (no local file, so no disk I/O in a widget test).
    BackupRecord own(int daysAgo, {BackupType type = BackupType.manual}) {
      final at = DateTime.now().subtract(Duration(days: daysAgo));
      final name =
          'submersion_backup_${_stamp.format(at)}__d${deviceTag('dev-A')}.db';
      cloud.seedFile(name, Uint8List.fromList([1, 2, 3]), modified: at);
      return BackupRecord(
        id: 'own$daysAgo',
        filename: name,
        timestamp: at,
        sizeBytes: 3,
        location: BackupLocation.cloud,
        diveCount: 1,
        siteCount: 1,
        cloudFileId: name,
        cloudAccountId: 'acct',
        type: type,
      );
    }

    Map<String, Object> history(List<BackupRecord> records) => {
      'backup_history': jsonEncode([for (final r in records) r.toJson()]),
    };

    List<String> ownIds() => [
      for (final r in BackupPreferences(prefs).getHistory()) r.id,
    ];

    Future<void> lowerTo5(WidgetTester tester) async {
      await tester.tap(find.text('Keep the last 10 backups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('5').last);
      await tester.pumpAndSettle();
    }

    testWidgets('lowering Keep with the switch off lists them; confirming '
        'saves and removes exactly those', (tester) async {
      final records = [for (var d = 2; d <= 8; d++) own(d)];
      await pump(
        tester,
        initial: {'backup_retention_count': 10, ...history(records)},
      );
      await lowerTo5(tester);

      expect(find.text('Remove 2 backups?'), findsOneWidget);
      expect(
        find.text('Keeping the last 5 backups removes these (6 B in all).'),
        findsOneWidget,
      );
      expect(find.text('In the cloud folder'), findsNWidgets(2));
      expect(find.text('Made on this device'), findsNothing);

      await tester.tap(find.text('Remove 2 backups'));
      await tester.pumpAndSettle();

      expect(BackupPreferences(prefs).getSettings().retentionCount, 5);
      expect(ownIds(), ['own2', 'own3', 'own4', 'own5', 'own6']);
      expect(cloud.fileCount, 5);
      expect(find.text('Removed 2 old backups'), findsOneWidget);
    });

    testWidgets('the number cannot change while a backup runs', (tester) async {
      final records = [for (var d = 2; d <= 8; d++) own(d)];
      await pump(
        tester,
        initial: {'backup_retention_count': 10, ...history(records)},
        backupRunning: true,
      );
      final tile = find.widgetWithText(ListTile, 'Keep the last 10 backups');
      expect(tester.widget<ListTile>(tile).enabled, isFalse);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(ownIds(), hasLength(7));
    });

    testWidgets('no number is saved while a cross-device change is in '
        'flight, not even a higher one', (tester) async {
      await pump(tester, initial: {'backup_retention_count': 10});
      await tester.tap(find.text('Keep the last 10 backups'));
      await tester.pumpAndSettle();
      // The change starts after the picker opened, so the tile was enabled.
      ProviderScope.containerOf(
        tester.element(find.byType(BackupStorageSection)),
      ).read(crossDeviceRetentionBusyProvider.notifier).set(true);
      await tester.tap(find.text('20').last);
      await tester.pumpAndSettle();

      expect(BackupPreferences(prefs).getSettings().retentionCount, 10);
    });

    testWidgets('a cross-device change that starts while the folder setting '
        'is read still blocks the save (PR #5305 review)', (tester) async {
      final device = _HeldDevice();
      await pump(
        tester,
        initial: {'backup_retention_count': 10},
        device: device,
      );
      await tester.tap(find.text('Keep the last 10 backups'));
      await tester.pumpAndSettle();
      device.hold = Completer<void>();
      await tester.tap(find.text('5').last);
      await tester.pump();
      final busy = ProviderScope.containerOf(
        tester.element(find.byType(BackupStorageSection)),
      ).read(crossDeviceRetentionBusyProvider.notifier);
      busy.set(true);
      addTearDown(() => busy.set(false));
      device.hold!.complete();
      device.hold = null;
      await tester.pumpAndSettle();

      expect(BackupPreferences(prefs).getSettings().retentionCount, 10);
    });

    testWidgets('a backup that lands while the dialog is open is asked '
        'about too (PR #5305 review)', (tester) async {
      final records = [for (var d = 2; d <= 8; d++) own(d)];
      await pump(
        tester,
        initial: {'backup_retention_count': 10, ...history(records)},
      );
      await lowerTo5(tester);
      expect(find.text('Remove 2 backups?'), findsOneWidget);

      // A scheduled backup ends now; its prune used the old number.
      await BackupPreferences(prefs).addRecord(own(1));
      await tester.tap(find.text('Remove 2 backups'));
      await tester.pumpAndSettle();

      expect(find.text('Remove 3 backups?'), findsOneWidget);
      expect(BackupPreferences(prefs).getSettings().retentionCount, 10);
      await tester.tap(find.text('Remove 3 backups'));
      await tester.pumpAndSettle();

      expect(BackupPreferences(prefs).getSettings().retentionCount, 5);
      expect(ownIds(), ['own1', 'own2', 'own3', 'own4', 'own5']);
    });

    testWidgets('Cancel keeps the old number and every backup', (tester) async {
      final records = [for (var d = 2; d <= 8; d++) own(d)];
      await pump(
        tester,
        initial: {'backup_retention_count': 10, ...history(records)},
      );
      await lowerTo5(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(BackupPreferences(prefs).getSettings().retentionCount, 10);
      expect(ownIds(), hasLength(7));
      expect(cloud.fileCount, 7);
    });

    testWidgets('pre-migration copies are not counted and not listed', (
      tester,
    ) async {
      final records = [
        for (var d = 2; d <= 6; d++) own(d),
        own(7, type: BackupType.preMigration),
      ];
      await pump(
        tester,
        initial: {'backup_retention_count': 10, ...history(records)},
      );
      await lowerTo5(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(BackupPreferences(prefs).getSettings().retentionCount, 5);
      expect(ownIds(), hasLength(6));
    });

    testWidgets('with the switch on, one dialog lists both, each backup '
        'once, and the total is counted once', (tester) async {
      // This device: 2 to 8 days old. Another device: 9 and 10 days old.
      final records = [for (var d = 2; d <= 8; d++) own(d)];
      final elsewhere = [seed(9), seed(10)];
      await pump(
        tester,
        initial: {
          'backup_retention_count': 10,
          'backup_retention_all_devices_account': 'acct',
          ...history(records),
        },
      );
      await lowerTo5(tester);

      // Own prune: 7 and 8 days. The folder keeps 2-5 and 9 (the other
      // device's newest), so it also removes 6 and 10.
      expect(find.text('Remove 4 backups?'), findsOneWidget);
      expect(find.text('Made on this device'), findsOneWidget);
      expect(find.text('Other backups in the cloud folder'), findsOneWidget);

      await tester.tap(find.text('Remove 4 backups'));
      await tester.pumpAndSettle();

      expect(ownIds(), ['own2', 'own3', 'own4', 'own5']);
      expect(has(elsewhere.first), isTrue);
      expect(has(elsewhere.last), isFalse);
      expect(cloud.fileCount, 5);
      expect(find.text('Removed 4 old backups'), findsOneWidget);
    });

    testWidgets('the tile says pre-migration copies are kept apart, only '
        'when there are some', (tester) async {
      await pump(
        tester,
        initial: history([own(2), own(3, type: BackupType.preMigration)]),
      );
      expect(
        find.text(
          'Backups taken before an app update are not counted; the last 3 '
          'are kept.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('no pre-migration note without pre-migration copies', (
      tester,
    ) async {
      await pump(tester, initial: history([own(2)]));
      expect(
        find.byKey(const ValueKey('backup_retention_preMigrationNote')),
        findsNothing,
      );
    });
  });
}
