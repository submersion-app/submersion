// Issue #3482: each row status kind renders as one plain sentence.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/settings/domain/data_health/data_row_status.dart';
import 'package:submersion/features/settings/domain/data_health/feature_health.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/data_row_status_text.dart';
import 'package:submersion/features/settings/presentation/widgets/data_health/health_text.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final now = DateTime(2026, 10, 18, 12);
  final when = DateTime(2026, 10, 18, 11, 48);

  Future<AppLocalizations> l10n(WidgetTester tester) async {
    late AppLocalizations l;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            l = AppLocalizations.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return l;
  }

  testWidgets('renders each kind in English', (tester) async {
    final l = await l10n(tester);
    String text(DataRowStatus s) => dataRowStatusText(l, s, now);

    expect(
      text(const DataRowStatus(DataRowStatusKind.backupsNever)),
      'Not backed up yet',
    );
    expect(
      text(DataRowStatus(DataRowStatusKind.backupsLocal, when: when)),
      'Backed up 12m ago, on this device only',
    );
    expect(
      text(
        DataRowStatus(
          DataRowStatusKind.backupsCloud,
          when: when,
          name: 'Google Drive',
        ),
      ),
      'Backed up 12m ago, copy in Google Drive',
    );
    expect(
      text(DataRowStatus(DataRowStatusKind.backupsFolder, when: when)),
      'Backed up 12m ago, copy in your backup folder',
    );
    expect(
      text(DataRowStatus(DataRowStatusKind.backupsFailed, when: when)),
      'Last backup failed: 12m ago',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.syncOff)),
      'Only on this device',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.syncNever)),
      'Not synced yet',
    );
    // No peer names known: say when it synced, never that it is alone.
    expect(
      text(DataRowStatus(DataRowStatusKind.syncSynced, when: when)),
      'Synced 12m ago',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.syncFolder)),
      "Kept in step by your folder's sync service",
    );
    expect(
      text(DataRowStatus(DataRowStatusKind.backupsPlain, when: when)),
      'Backed up 12m ago',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.accountsUnavailable)),
      'Could not load accounts',
    );
    expect(
      text(
        DataRowStatus(
          DataRowStatusKind.syncWithOne,
          when: when,
          name: "Eric's iPhone",
        ),
      ),
      "In step with Eric's iPhone, 12m ago",
    );
    expect(
      text(DataRowStatus(DataRowStatusKind.syncWithMany, when: when, count: 3)),
      'In step with 3 devices, 12m ago',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.photosOff)),
      'Copies are not kept in the cloud',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.photosOn, name: 'b @ host')),
      'Copies kept in b @ host',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.photosOn, name: '')),
      'Copies kept in the cloud',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.photosOn)),
      'Copies kept in the cloud',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.librariesNone)),
      'None joined',
    );
    expect(
      text(
        DataRowStatus(DataRowStatusKind.librariesSome, count: 1, when: when),
      ),
      '1 library, last sync 12m ago',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.librariesSomeNever, count: 2)),
      '2 libraries, not synced yet',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.accountsNone)),
      'None yet',
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.checking)),
      'Checking\u2026',
    );
    expect(
      text(
        const DataRowStatus(
          DataRowStatusKind.accountsListed,
          name: 'Google Drive, nas.home',
        ),
      ),
      'Google Drive, nas.home',
    );
    // No account label (still loading, or no roster row for sync) never
    // leaves a dangling "copy in ".
    expect(
      text(DataRowStatus(DataRowStatusKind.backupsCloud, when: when)),
      'Backed up 12m ago, copy in the cloud',
    );
    expect(
      text(
        DataRowStatus(DataRowStatusKind.backupsCloud, when: when, name: ' '),
      ),
      'Backed up 12m ago, copy in the cloud',
    );
    // Mid-sentence times are lowercase, unlike the standalone label.
    expect(
      text(DataRowStatus(DataRowStatusKind.backupsLocal, when: now)),
      'Backed up just now, on this device only',
    );
    expect(
      text(
        DataRowStatus(
          DataRowStatusKind.syncWithOne,
          when: now,
          name: "Eric's iPhone",
        ),
      ),
      "In step with Eric's iPhone, just now",
    );
    expect(
      text(const DataRowStatus(DataRowStatusKind.accountsNeedSignIn, count: 2)),
      '2 accounts need sign-in',
    );
  });

  testWidgets('health-backed kinds reuse the attention line text', (
    tester,
  ) async {
    final l = await l10n(tester);
    const paused = FeatureHealth(
      feature: DataFeature.sync,
      level: HealthLevel.failing,
      reason: HealthReason.syncNeedsPassphrase,
    );
    const photos = FeatureHealth(
      feature: DataFeature.media,
      level: HealthLevel.attention,
      reason: HealthReason.mediaTransfersPaused,
    );
    const library = FeatureHealth(
      feature: DataFeature.sharedLibraries,
      level: HealthLevel.attention,
      reason: HealthReason.librariesEditsHeld,
      name: 'Club Sites',
    );
    expect(
      dataRowStatusText(
        l,
        const DataRowStatus(DataRowStatusKind.syncAttention, health: paused),
        now,
      ),
      healthReasonText(l, paused, now),
    );
    expect(
      dataRowStatusText(
        l,
        const DataRowStatus(DataRowStatusKind.photosAttention, health: photos),
        now,
      ),
      healthReasonText(l, photos, now),
    );
    expect(
      dataRowStatusText(
        l,
        const DataRowStatus(
          DataRowStatusKind.librariesAttention,
          health: library,
          count: 1,
        ),
        now,
      ),
      healthReasonText(l, library, now),
    );
  });

  // Issue #2064: a problem Sync row keeps when it last synced.
  group('dataRowDetailText', () {
    DataRowStatus problem(HealthReason reason, DateTime? at) => DataRowStatus(
      DataRowStatusKind.syncAttention,
      when: at,
      health: FeatureHealth(
        feature: DataFeature.sync,
        level: HealthLevel.failing,
        reason: reason,
      ),
    );

    testWidgets('a problem row adds when it last synced', (tester) async {
      final l = await l10n(tester);
      expect(
        dataRowDetailText(l, problem(HealthReason.syncSignedOut, when), now),
        'Last synced 12m ago',
      );
      expect(
        dataRowDetailText(
          l,
          problem(
            HealthReason.syncFailed,
            now.subtract(const Duration(days: 3)),
          ),
          now,
        ),
        'Last synced 3d ago',
      );
    });

    testWidgets('under a minute reads just now, mid-sentence', (tester) async {
      final l = await l10n(tester);
      expect(
        dataRowDetailText(
          l,
          problem(
            HealthReason.syncConflicts,
            now.subtract(const Duration(seconds: 20)),
          ),
          now,
        ),
        'Last synced just now',
      );
    });

    testWidgets('a problem row that never synced says so', (tester) async {
      final l = await l10n(tester);
      expect(
        dataRowDetailText(l, problem(HealthReason.syncSignedOut, null), now),
        'Not synced yet',
      );
    });

    testWidgets('offline and healthy rows have no second line', (tester) async {
      final l = await l10n(tester);
      expect(
        dataRowDetailText(l, problem(HealthReason.syncOffline, when), now),
        isNull,
      );
      expect(
        dataRowDetailText(
          l,
          DataRowStatus(DataRowStatusKind.syncSynced, when: when),
          now,
        ),
        isNull,
      );
    });
  });
}
