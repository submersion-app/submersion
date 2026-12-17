import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';

import '../../../core/database/change_log/change_log_support.dart';
import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/l10n_test_helpers.dart';
import '../../../helpers/test_database.dart';

class _ThrowingFindings extends Fake implements QualityFindingsRepository {
  @override
  Future<List<QualityFinding>> getFindings({
    QualityStatus? status,
    String? diveId,
  }) => Future.error(StateError('boom'));
}

/// The inbox's Correct serials action (issue #5782): it runs the repair,
/// reports it in one snackbar, and offers one Undo for all of it.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    QualityScanScheduler.enabled = false;
  });

  tearDown(() async {
    applyGlobalTestDefaults();
    await tearDownTestDatabase();
  });

  Future<void> seedReversedTank() async {
    await insertDiver(db, 'me');
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: 'teric',
            name: 'teric',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await insertDive(db, 'd1', diverId: 'me');
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 't1',
            diveId: 'd1',
            transmitterSerial: const Value('770718'),
            computerId: const Value('teric'),
          ),
        );
    await QualityFindingsRepository().applyScanResults(
      scopeDiveIds: {'d1'},
      ranDetectorIds: {'teric_serial_order'},
      produced: [
        QualityFinding(
          id: qualityFindingId(
            diveId: 'd1',
            detectorId: 'teric_serial_order',
            discriminator: '',
          ),
          diveId: 'd1',
          computerId: 'teric',
          detectorId: 'teric_serial_order',
          detectorVersion: 1,
          category: QualityCategory.tank,
          severity: QualitySeverity.warning,
          status: QualityStatus.open,
          params: const {
            'tanks': {'t1': '180777'},
            'serials': {'770718': '180777'},
          },
          createdAt: DateTime.utc(2026, 12, 15),
          updatedAt: DateTime.utc(2026, 12, 15),
        ),
      ],
    );
  }

  Future<String?> serialOfTank() async => (await (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals('t1'))).getSingle()).transmitterSerial;

  /// Pumps a page and hands back what the action needs to run.
  Future<(BuildContext, WidgetRef)> pumpHost(
    WidgetTester tester, {
    List overrides = const [],
  }) async {
    late BuildContext context;
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...overrides],
        child: localizedMaterialApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: Consumer(
              builder: (c, r, _) {
                context = c;
                ref = r;
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    return (context, ref);
  }

  testWidgets('reports the corrected dive and its Undo puts it back', (
    tester,
  ) async {
    await tester.runAsync(seedReversedTank);
    final (context, ref) = await pumpHost(tester);

    await tester.runAsync(() => runCorrectTericSerials(context, ref));
    await tester.pump();

    expect(await tester.runAsync(serialOfTank), '180777');
    expect(find.text('Serials corrected on 1 dive'), findsOneWidget);

    // Let the snackbar slide in so the tap lands on its action.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Undo'));
    // The Undo starts in the test's zone: let its database work run.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(await tester.runAsync(serialOfTank), '770718');
  });

  testWidgets('with nothing open, says there is nothing to repair', (
    tester,
  ) async {
    final (context, ref) = await pumpHost(tester);

    await tester.runAsync(() => runCorrectTericSerials(context, ref));
    await tester.pump();

    expect(find.text('Nothing to repair here'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a repair that throws is reported', (tester) async {
    final (context, ref) = await pumpHost(
      tester,
      overrides: [
        qualityFindingsRepositoryProvider.overrideWithValue(
          _ThrowingFindings(),
        ),
      ],
    );

    await tester.runAsync(() => runCorrectTericSerials(context, ref));
    await tester.pump();

    expect(find.textContaining('Repair failed'), findsOneWidget);
  });
}
