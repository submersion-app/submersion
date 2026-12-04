import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/features/backup/data/services/backup_attribution.dart';
import 'package:submersion/features/backup/data/services/cross_device_retention.dart';
import 'package:submersion/features/backup/domain/entities/backup_record.dart';
import 'package:submersion/features/backup/domain/entities/extra_cloud_copy.dart';
import 'package:submersion/features/backup/presentation/widgets/cross_device_retention_dialog.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

RetentionCandidate _candidate(
  int day,
  BackupOwnership ownership, {
  int? size = 108 * 1024 * 1024,
}) {
  final at = DateTime(2026, 8, day, 9, 14);
  return RetentionCandidate(
    file: CloudFileInfo(
      id: 'f$day',
      name:
          'submersion_backup_2026-08-${day.toString().padLeft(2, '0')}_091400.db',
      modifiedTime: at,
      sizeBytes: size,
    ),
    timestamp: at,
    ownership: ownership,
  );
}

CrossDeviceRetentionPlan _plan({
  int pinnedKept = 4,
  int deviceNewestKept = 0,
}) => CrossDeviceRetentionPlan(
  keepCount: 10,
  toDelete: [
    _candidate(12, BackupOwnership.otherDevice),
    _candidate(9, BackupOwnership.thisDevice),
    _candidate(4, BackupOwnership.unattributed),
  ],
  orphanMarkers: const [],
  pinnedKept: pinnedKept,
  deviceNewestKept: deviceNewestKept,
);

void main() {
  bool? result;

  Future<void> open(WidgetTester tester, CrossDeviceRetentionPlan plan) async {
    result = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showRetentionConfirmDialog(
                context,
                keepCount: plan.keepCount,
                cloudPlan: plan,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists every backup that goes, with its source', (tester) async {
    await open(tester, _plan());
    expect(find.text('Remove 3 backups?'), findsOneWidget);
    expect(
      find.text(
        'Keeping the last 10 backups removes these from the cloud folder '
        '(324 MB in all).',
      ),
      findsOneWidget,
    );
    expect(find.text('4 pinned backups are kept.'), findsOneWidget);
    expect(find.text('Another device'), findsOneWidget);
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Unknown device'), findsOneWidget);
    expect(find.text('108 MB'), findsNWidgets(3));
  });

  testWidgets('says nothing about pins when none are kept', (tester) async {
    await open(tester, _plan(pinnedKept: 0));
    expect(find.textContaining('pinned'), findsNothing);
  });

  testWidgets("says how many backups are kept as a device's newest", (
    tester,
  ) async {
    await open(tester, _plan(deviceNewestKept: 2));
    expect(
      find.text("2 backups are kept as their device's newest."),
      findsOneWidget,
    );
  });

  testWidgets("one backup kept as a device's newest reads in the singular", (
    tester,
  ) async {
    await open(tester, _plan(deviceNewestKept: 1));
    expect(
      find.text("1 backup is kept as its device's newest."),
      findsOneWidget,
    );
  });

  testWidgets("says nothing about a device's newest when none is kept", (
    tester,
  ) async {
    await open(tester, _plan());
    expect(find.textContaining("device's newest"), findsNothing);
  });

  testWidgets('a backup whose size is unknown shows no size', (tester) async {
    await open(
      tester,
      CrossDeviceRetentionPlan(
        keepCount: 10,
        toDelete: [_candidate(12, BackupOwnership.otherDevice, size: null)],
        orphanMarkers: const [],
        pinnedKept: 0,
        deviceNewestKept: 0,
      ),
    );
    expect(find.text('0 B'), findsNothing);
  });

  testWidgets('Cancel returns false', (tester) async {
    await open(tester, _plan());
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  group("this device's backups (issue #5304)", () {
    BackupRecord record(int day, {bool local = true, bool cloud = false}) =>
        BackupRecord(
          id: 'r$day',
          filename: 'submersion_backup_2026-08-0${day}_091400.db',
          timestamp: DateTime(2026, 8, day, 9, 14),
          sizeBytes: 50 * 1024 * 1024,
          location: BackupLocation.local,
          diveCount: 1,
          siteCount: 1,
          localPath: local ? 'backup_$day.db' : null,
          cloudFileId: cloud ? 'c$day' : null,
        );

    Future<void> openLocal(
      WidgetTester tester,
      List<BackupRecord> local, {
      CrossDeviceRetentionPlan? cloudPlan,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await showRetentionConfirmDialog(
                      context,
                      keepCount: 5,
                      cloudPlan: cloudPlan,
                      local: local,
                    ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('says where each one is, without headers when alone', (
      tester,
    ) async {
      await openLocal(tester, [
        record(3),
        record(2, cloud: true),
        record(1, local: false, cloud: true),
      ]);
      expect(find.text('Remove 3 backups?'), findsOneWidget);
      expect(
        find.text('Keeping the last 5 backups removes these (150 MB in all).'),
        findsOneWidget,
      );
      expect(find.text('On this device'), findsOneWidget);
      expect(
        find.text('On this device and in the cloud folder'),
        findsOneWidget,
      );
      expect(find.text('In the cloud folder'), findsOneWidget);
      expect(find.text('Made on this device'), findsNothing);
    });

    testWidgets('a long list builds only the rows on screen', (tester) async {
      final many = [
        for (var i = 0; i < 2000; i++)
          BackupRecord(
            id: 'm$i',
            filename: 'submersion_backup_$i.db',
            timestamp: DateTime(2020).add(Duration(hours: i)),
            sizeBytes: 1024,
            location: BackupLocation.local,
            diveCount: 1,
            siteCount: 1,
            localPath: 'b$i.db',
          ),
      ];
      await openLocal(tester, many);

      expect(find.text('Remove 2000 backups?'), findsOneWidget);
      expect(find.byType(ListTile), findsWidgets);
      expect(
        tester.widgetList(find.byType(ListTile)).length,
        lessThan(100),
        reason: 'rows past the viewport are not built',
      );
      expect(find.text('Remove 2000 backups'), findsOneWidget);
    });

    testWidgets('a copy in another account counts as a cloud copy '
        '(PR #5305 review)', (tester) async {
      const extra = [ExtraCloudCopy(accountId: 'acct-b', fileId: 'x')];
      await openLocal(tester, [
        record(3).copyWith(extraCloudCopies: extra),
        record(2, local: false).copyWith(extraCloudCopies: extra),
      ]);
      expect(
        find.text('On this device and in the cloud folder'),
        findsOneWidget,
      );
      expect(find.text('In the cloud folder'), findsOneWidget);
      expect(find.text('On this device'), findsNothing);
    });

    testWidgets('an old record naming neither copy gets no place', (
      tester,
    ) async {
      await openLocal(tester, [record(3, local: false)]);
      expect(find.text('Remove 1 backup?'), findsOneWidget);
      expect(find.text('In the cloud folder'), findsNothing);
      expect(find.text('On this device'), findsNothing);
    });

    testWidgets('with a cloud plan too, both are headed and counted', (
      tester,
    ) async {
      await openLocal(tester, [record(3)], cloudPlan: _plan(pinnedKept: 0));
      expect(find.text('Remove 4 backups?'), findsOneWidget);
      expect(find.text('Made on this device'), findsOneWidget);
      expect(find.text('Other backups in the cloud folder'), findsOneWidget);
      expect(
        find.text('Keeping the last 5 backups removes these (374 MB in all).'),
        findsOneWidget,
      );
      expect(find.text('Remove 4 backups'), findsOneWidget);
    });
  });

  testWidgets('the remove button returns true', (tester) async {
    await open(tester, _plan());
    await tester.tap(find.text('Remove 3 backups'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
