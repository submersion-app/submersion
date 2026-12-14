import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/sync_now_action.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

import '../../../../support/haptics_recorder.dart';

void main() {
  Future<List<String>> hapticsFor(
    WidgetTester tester,
    SyncStatus status, {
    bool synced = true,
  }) async {
    final recorded = recordHaptics();
    await tester.pumpWidget(
      withHaptics(
        Builder(
          builder: (context) {
            syncOutcomeHaptics(AppHaptics.of(context), status, synced: synced);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump(AppHaptics.successGap);
    return recorded;
  }

  for (final status in [SyncStatus.idle, SyncStatus.success]) {
    testWidgets('a sync that ended ${status.name} taps twice', (tester) async {
      expect(await hapticsFor(tester, status), [Haptic.light, Haptic.light]);
    });
  }

  for (final status in [SyncStatus.error, SyncStatus.hasConflicts]) {
    testWidgets('a sync that ended ${status.name} warns', (tester) async {
      expect(await hapticsFor(tester, status), [Haptic.heavy]);
    });
  }

  testWidgets('a sync that paused idle without syncing stays silent', (
    tester,
  ) async {
    expect(await hapticsFor(tester, SyncStatus.idle, synced: false), isEmpty);
  });

  testWidgets('a sync still running gives nothing yet', (tester) async {
    expect(await hapticsFor(tester, SyncStatus.syncing), isEmpty);
  });
}
