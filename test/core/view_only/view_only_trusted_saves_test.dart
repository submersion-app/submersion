import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/view_only_write_guard.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/tide/entities/tide_extremes.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/safety_findings_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/view_config_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_findings_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_finding.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/tides/data/repositories/tide_record_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_day_weather_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_day_weather.dart'
    as domain;

import '../../helpers/global_test_defaults.dart';
import '../../helpers/mock_providers.dart';
import '../../helpers/test_database.dart';
import '../../helpers/view_only_database.dart';

/// What a view-only browser still saves (issue #4165): results it works out
/// for display, and its own connection. Everything beside them is refused.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  final now = DateTime.utc(2026, 7, 16);
  final ms = now.millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpViewOnlyTestDatabase();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'dive', diveNumber: 1),
    );
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'reg',
            name: 'Reg',
            type: 'regulator',
            createdAt: ms,
            updatedAt: ms,
          ),
        );
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip',
            name: 'Trip',
            startDate: Value(ms),
            endDate: Value(ms),
            createdAt: ms,
            updatedAt: ms,
          ),
        );
    for (final id in ['ann', 'bo']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: ms,
              updatedAt: ms,
            ),
          );
    }
    ViewOnlyMode.instance.debugActive = true;
  });

  tearDown(() async {
    applyGlobalTestDefaults();
    await tearDownTestDatabase();
  });

  final refused = throwsA(isA<ViewOnlyRefusal>());

  test('a safety review is saved, and dismissing a finding is not', () async {
    final repo = SafetyFindingsRepository();
    final saved = await repo.saveReview(
      SafetyReview(
        diveId: 'dive',
        engineVersion: 1,
        reviewedAt: now,
        inputsHash: 'h',
        findings: [
          SafetyFinding(
            id: 'f',
            diveId: 'dive',
            ruleId: SafetyRuleId.rapidAscent,
            severity: SafetySeverity.caution,
            startTimestamp: 100,
            endTimestamp: 140,
            value: 14.2,
            engineVersion: 1,
            createdAt: now,
          ),
        ],
      ),
    );
    expect((await repo.getReview('dive'))!.findings, hasLength(1));
    await expectLater(
      repo.setDismissed(
        findingId: saved.findings.single.id,
        dismissed: true,
        now: now,
      ),
      refused,
    );
  });

  test('a gear review is saved, and dismissing a finding is not', () async {
    final repo = EquipmentFindingsRepository();
    final evidence = FindingEvidence(
      n: 20,
      windowStart: now,
      windowEnd: now,
      diveIds: const ['dive'],
      values: const {'count': 1},
      tag: 'freeFlow',
    );
    final id = conditionFindingId(
      'reg',
      ConditionRuleId.issueRecurring,
      tag: 'freeFlow',
    );
    await repo.saveReview(
      equipmentId: 'reg',
      inputFingerprint: 'h',
      engineVersion: 1,
      now: now,
      findings: [
        EquipmentFinding(
          id: id,
          equipmentId: 'reg',
          ruleId: ConditionRuleId.issueRecurring,
          severity: ConditionSeverity.caution,
          value: 1,
          evidence: evidence,
          evidenceFingerprint: evidenceFingerprint(evidence),
          engineVersion: 1,
          createdAt: now,
        ),
      ],
    );
    expect(await db.select(db.equipmentFindings).get(), hasLength(1));
    await expectLater(
      repo.setDismissed(findingId: id, dismissed: true, now: now),
      refused,
    );
  });

  test('a corrected tide record is saved, and deleting it is not', () async {
    final repo = TideRecordRepository();
    await repo.createFromStatus(
      diveId: 'dive',
      status: const TideStatus(state: TideState.rising, currentHeight: 0.4),
    );
    expect(await repo.getTideRecordForDive('dive'), isNotNull);
    await expectLater(repo.deleteTideRecordForDive('dive'), refused);
  });

  test("a trip day's weather is saved", () async {
    final repo = TripDayWeatherRepository();
    await repo.upsert(
      domain.TripDayWeather(
        id: 'w',
        tripId: 'trip',
        date: now,
        latitude: 12,
        longitude: -68,
        airTemp: 28,
        weatherCode: 0,
        fetchedAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    );
    expect(await db.select(db.tripDayWeather).get(), hasLength(1));
  });

  test('the built-in table presets are there', () async {
    await ViewConfigRepository(db).ensureBuiltInPresets('ann');
    expect(await db.select(db.fieldPresets).get(), isNotEmpty);
  });

  test('the built-in species are there', () async {
    await SpeciesRepository().seedBuiltInSpecies();
    expect(await db.select(db.species).get(), isNotEmpty);
  });

  test('another diver can be looked at, and not changed', () async {
    final repo = DiverRepository();
    await repo.setActiveDiverIdInSettings('bo');
    expect(await repo.getActiveDiverIdFromSettings(), 'bo');
    await expectLater(repo.deleteDiver('ann'), refused);
  });

  test('connecting records the account; naming it is refused', () async {
    final repo = ConnectedAccountsRepository(database: db);
    final account = await repo.ensure(
      kind: AccountKind.dropbox,
      naturalKey: 'dropbox',
      label: 'Dropbox',
    );
    await repo.updateLabels(account.id, accountIdentifier: 'a@example.org');
    await repo.setProviderAccountId(account.id, 'dbid:1');
    final stored = await repo.getById(account.id);
    expect(stored!.accountIdentifier, 'a@example.org');
    expect(stored.providerAccountId, 'dbid:1');

    await expectLater(repo.setNickname(account.id, 'Mine'), refused);
    await expectLater(repo.delete(account.id), refused);
  });

  test("sync's own bookkeeping is open", () async {
    final sync = SyncRepository(database: db);
    await sync.updateLastSyncTime(now);
    expect(await sync.getLastSyncTime(), isNotNull);
  });
}
