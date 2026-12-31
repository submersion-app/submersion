import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/features/dive_day/data/manual_pressure_observation_repository.dart';
import 'package:submersion/features/dive_day/presentation/providers/dive_day_providers.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import '../../helpers/test_database.dart';
import '../../helpers/fake_cloud_storage_provider.dart';
import 'dive_day_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  final repo = ManualPressureObservationRepository();
  final today = DateTime.now();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await setUpTestDatabase();
    await db.customStatement(
      "INSERT INTO divers (id,name,created_at,updated_at) VALUES ('a','Diver',1,1),('b','Other',1,1)",
    );
  });
  tearDown(() => DatabaseService.instance.resetForTesting());
  Future<void> seed() async {
    await db.customStatement(
      "INSERT INTO dives (id,diver_id,dive_date_time,created_at,updated_at) VALUES ('d','a',1000,1,1)",
    );
    await db.customStatement(
      "INSERT INTO dive_tanks (id,dive_id,tank_role) VALUES ('t','d','backGas'),('bail','d','bailout'),('hose','d','surfaceSupply')",
    );
  }

  test('negative or nonfinite pressure never reaches storage', () async {
    for (final value in [-1.0, double.nan, double.infinity]) {
      await expectLater(
        repo.create(pressureBar: value, observedAt: today),
        throwsArgumentError,
      );
    }
  });
  testWidgets('entry prompt preselects start and allows edits or discard', (
    tester,
  ) async {
    await pumpDiveDay(tester, now: today);
    await tester.tap(find.text('Entered water'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Start Pressure'))
          .selected,
      isTrue,
    );
    await tester.tap(find.text('Start Pressure'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await repo.getForDay(today), isEmpty);
  });
  test(
    'sync snapshot and incremental replay preserve a single original offline reading',
    () async {
      const type = ManualPressureObservationRepository.entityType;
      final time = DateTime(2026, 11, 2, 0, 1).toUtc();
      final row = await repo.create(
        diverId: 'a',
        observedAt: time,
        pressureBar: 202.5,
        boundary: 'start',
        context: 'pier',
      );
      expect(await repo.getForDay(time.toLocal(), diverId: 'b'), isEmpty);
      expect(await repo.getForDay(DateTime(2026, 11, 1)), isEmpty);
      final sync = SyncDataSerializer();
      final full = await sync.exportData(deviceId: 'sender', deletions: []);
      final encoded = SyncPayload.fromJson(full.toJson());
      final record = encoded.data.manualPressureObservations.single;
      expect(record['id'], row.id);
      expect(record['hlc'], isNotNull);
      final delta = await sync.exportChangeset(
        deviceId: 'sender',
        hlcWatermark: '',
        deletions: [],
      );
      expect(delta.data.manualPressureObservations, [record]);
      expect(await sync.fetchRecord(type, row.id), record);
      expect(await sync.fetchRecords(type, [row.id]), {row.id: record});
      await sync.deleteRecord(type, row.id);
      expect(await sync.recordIdsFor(type), isEmpty);
      await sync.upsertRecord(type, record);
      await sync.deleteAllRecords(type);
      expect(await sync.recordIdsFor(type), isEmpty);
      final receiver = SyncService(
        syncRepository: SyncRepository(),
        serializer: sync,
        cloudProvider: FakeCloudStorageProvider(),
      );
      await receiver.applyNearbyPayload(encoded, lastSync: null);
      expect(await sync.recordIdsFor(type), {row.id});
      await sync.upsertRecords(type, [record]);
      expect(await repo.getForDay(time.toLocal(), diverId: 'a'), [row]);
    },
  );
  test(
    'confirmation rechecks owner, tank, pressure, series and observation identity',
    () async {
      await seed();
      final r = await repo.create(
        diverId: 'a',
        pressureBar: 185,
        observedAt: today.toUtc(),
      );
      Future<bool> confirm(
        String id, {
        String owner = 'a',
        String dive = 'd',
      }) => repo.confirm(
        reading: r,
        diverId: owner,
        diveId: dive,
        tankId: id,
        endpoint: 'start',
      );
      expect(await confirm('t', owner: 'b'), isFalse);
      expect(await confirm('t', dive: 'missing'), isFalse);
      expect(await confirm('hose'), isFalse);
      await db.customStatement(
        "INSERT INTO tank_pressure_series (id,dive_id,tank_id,sample_count,start_timestamp,end_timestamp,codec_version,samples,created_at,updated_at) VALUES ('s','d','t',1,0,0,1,X'01',1,1)",
      );
      expect(await confirm('t'), isFalse);
      expect(await confirm('bail'), isTrue);
      expect(await confirm('bail'), isFalse);
      final saved = (await repo.getForDay(today)).single;
      expect(saved.id, r.id);
      expect(saved.observedAt, r.observedAt);
      expect(saved.cylinderRole, 'bailout');
      expect(saved.assignmentConfirmed, isTrue);
      final high = await repo.create(
        diverId: 'a',
        pressureBar: 205,
        observedAt: today.toUtc(),
      );
      for (final endpoint in ['start', 'end']) {
        expect(
          await repo.confirm(
            reading: high,
            diverId: 'a',
            diveId: 'd',
            tankId: 'bail',
            endpoint: endpoint,
          ),
          isFalse,
        );
      }
      final end = await repo.create(
        diverId: 'a',
        pressureBar: 45,
        observedAt: today.toUtc(),
      );
      expect(
        await repo.confirm(
          reading: end,
          diverId: 'a',
          diveId: 'd',
          tankId: 'bail',
          endpoint: 'end',
        ),
        isTrue,
      );
      final tank = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals('bail'))).getSingle();
      expect(tank.startPressure, 185);
      expect(tank.endPressure, 45);
      expect((await db.select(db.tankPressureSeries).getSingle()).samples, [1]);
    },
  );
  testWidgets('between dives can capture without marking entry', (
    tester,
  ) async {
    await pumpDiveDay(tester, now: today, recording: true);
    await tester.tap(find.text('Record pressure'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '45');
    await tester.tap(find.text('End Pressure'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await repo.getForDay(today)).single.boundary, 'end');
  });
  testWidgets(
    'capture, cancel review, then allocate after the dive downloads',
    (tester) async {
      await seed();
      final day = await pumpDiveDay(tester, now: today);
      await tester.tap(find.text('Record pressure'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '-5');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Save'))
            .onPressed,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '205');
      await tester.tap(find.text('Start Pressure'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Pressure readings'), findsOneWidget);
      final r = (await repo.getForDay(today)).single;
      expect(r.boundary, 'start');
      expect(r.assignmentConfirmed, isFalse);
      final entry = DateTime.utc(
        today.year,
        today.month,
        today.day,
        today.hour,
        today.minute,
      ).add(const Duration(hours: 2));
      day.dives.value = [
        dayDive(
          'previous',
          entry: entry.subtract(const Duration(hours: 4)),
          exit: entry.subtract(const Duration(hours: 3)),
          isDraft: false,
        ),
        dayDive(
          'd',
          entry: entry,
          exit: entry.add(const Duration(hours: 1)),
          isDraft: false,
        ).copyWith(tanks: const [DiveTank(id: 't', endPressure: 50)]),
        dayDive(
          'next',
          entry: entry.add(const Duration(hours: 4)),
          exit: entry.add(const Duration(hours: 5)),
          isDraft: false,
        ),
      ];
      day.refreshDives();
      await tester.pumpAndSettle();
      for (final action in ['Cancel', 'reject', 'stale', 'accept']) {
        final tile = find.byIcon(Icons.speed).last;
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.lock), findsOneWidget);
        expect(find.byIcon(Icons.recommend), findsOneWidget);
        await tester.tap(
          find.text(action == 'Cancel' ? 'Cancel' : 'Start Pressure'),
        );
        await tester.pumpAndSettle();
        if (action != 'Cancel') {
          expect(
            (await repo.getForDay(today)).single.assignmentConfirmed,
            isFalse,
          );
          if (action == 'stale') {
            await db.customStatement(
              "UPDATE dive_tanks SET start_pressure=170 WHERE id='t'",
            );
          }
          await tester.tap(find.text(action == 'reject' ? 'Cancel' : 'Save'));
          await tester.pumpAndSettle();
          if (action == 'stale') {
            expect(
              (await db
                      .customSelect(
                        "SELECT start_pressure FROM dive_tanks WHERE id='t'",
                      )
                      .getSingle())
                  .read<double>('start_pressure'),
              170,
            );
            await db.customStatement(
              "UPDATE dive_tanks SET start_pressure=NULL WHERE id='t'",
            );
          }
        }

        expect(
          (await repo.getForDay(today)).single.assignmentConfirmed,
          action == 'accept',
        );
      }
      expect(
        day.container
            .read(manualPressureObservationsForDayProvider)
            .value!
            .single
            .tankId,
        't',
      );
    },
  );
}
