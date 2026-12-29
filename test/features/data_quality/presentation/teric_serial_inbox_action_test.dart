import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_computer_gear_identity.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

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

/// Findings whose first read waits for [gate], counting the reads.
class _GatedFindings extends Fake implements QualityFindingsRepository {
  // Made on first use, inside runAsync: a completer born in the test's
  // fake-clock zone completes on microtasks nothing flushes there.
  Completer<void>? _gate;
  Completer<void> get gate => _gate ??= Completer<void>();
  var reads = 0;

  @override
  Future<List<QualityFinding>> getFindings({
    QualityStatus? status,
    String? diveId,
  }) async {
    reads++;
    await gate.future;
    return const [];
  }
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
    String locale = 'en',
    String? diverId = 'me',
  }) async {
    late BuildContext context;
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        // The action names placeholders in the app's language: pinned, as
        // the settings it is read from are not set up here.
        overrides: [
          localeProvider.overrideWithValue(locale),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => diverId),
          ...overrides,
        ],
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

  testWidgets('a download placeholder is renamed in the app\'s language, as '
      'the download named it', (tester) async {
    await tester.runAsync(() async {
      await seedReversedTank();
      final itemId = transmitterGearSeedId('me', '770718');
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: itemId,
              diverId: const Value('me'),
              name: 'Sender 770718',
              type: 'transmitter',
              serialNumber: const Value('770718'),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: autoTransmitterRowId('me', '770718'),
              diverId: const Value('me'),
              transmitterSerial: const Value('770718'),
              label: 'Sender 770718',
              tankRole: 'backGas',
              transmitterEquipmentId: Value(itemId),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    });
    final (context, ref) = await pumpHost(tester, locale: 'de');

    await tester.runAsync(() => runCorrectTericSerials(context, ref));
    await tester.pump();

    final entry = await tester.runAsync(
      () => db.select(db.transmitters).getSingle(),
    );
    expect(entry!.transmitterSerial, '180777');
    expect(entry.label, 'Sender 180777');
  });

  testWidgets('repairs only the active diver\'s dives', (tester) async {
    await tester.runAsync(seedReversedTank);
    final (context, ref) = await pumpHost(tester, diverId: 'someone-else');

    await tester.runAsync(() => runCorrectTericSerials(context, ref));
    await tester.pump();

    expect(await tester.runAsync(serialOfTank), '770718');
    expect(find.text('Nothing to repair here'), findsOneWidget);
  });

  testWidgets('corrects every one of the active diver\'s flagged dives, as '
      'one transmitter\'s dives move with its registry entry', (tester) async {
    await tester.runAsync(() async {
      await seedReversedTank();
      await insertDive(db, 'd2', diverId: 'me');
      await db
          .into(db.diveTanks)
          .insert(
            DiveTanksCompanion.insert(
              id: 't2',
              diveId: 'd2',
              transmitterSerial: const Value('770718'),
              computerId: const Value('teric'),
            ),
          );
      await QualityFindingsRepository().applyScanResults(
        scopeDiveIds: {'d2'},
        ranDetectorIds: {'teric_serial_order'},
        produced: [
          QualityFinding(
            id: qualityFindingId(
              diveId: 'd2',
              detectorId: 'teric_serial_order',
              discriminator: '',
            ),
            diveId: 'd2',
            computerId: 'teric',
            detectorId: 'teric_serial_order',
            detectorVersion: 1,
            category: QualityCategory.tank,
            severity: QualitySeverity.warning,
            status: QualityStatus.open,
            params: const {
              'tanks': {'t2': '180777'},
              'serials': {'770718': '180777'},
            },
            createdAt: DateTime.utc(2026, 12, 15),
            updatedAt: DateTime.utc(2026, 12, 15),
          ),
        ],
      );
    });
    final (context, ref) = await pumpHost(tester);

    await tester.runAsync(() => runCorrectTericSerials(context, ref));
    await tester.pump();

    final serials = await tester.runAsync(
      () async => {
        for (final t in await db.select(db.diveTanks).get())
          t.id: t.transmitterSerial,
      },
    );
    expect(serials, {'t1': '180777', 't2': '180777'});
    expect(find.text('Serials corrected on 2 dives'), findsOneWidget);
  });

  testWidgets('a second tap while a run is in flight starts no second run', (
    tester,
  ) async {
    final findings = _GatedFindings();
    final (context, ref) = await pumpHost(
      tester,
      overrides: [
        qualityFindingsRepositoryProvider.overrideWithValue(findings),
      ],
    );

    await tester.runAsync(() async {
      // The first run is in flight once its synchronous start returns, so
      // the second tap meets the guard. Both are awaited, and the gate is
      // released before either, so a broken guard fails on the count below
      // rather than leaving a run waiting with the guard set.
      final first = runCorrectTericSerials(context, ref);
      final second = runCorrectTericSerials(context, ref);
      findings.gate.complete();
      await Future.wait([first, second]);
    });
    await tester.pump();

    expect(findings.reads, 1);

    expect(find.text('Nothing to repair here'), findsOneWidget);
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
