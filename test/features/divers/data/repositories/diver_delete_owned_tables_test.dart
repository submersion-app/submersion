import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';

import '../../../../helpers/test_database.dart';

/// Every table whose `diver_id` references `divers` without an ON DELETE
/// action has to be cleared by the diver delete itself. A row the delete
/// leaves behind fails the final `DELETE FROM divers` with
/// SqliteException(787), which rolls the whole transaction back: the diver
/// can then never be deleted.
///
/// The rows are tombstoned as well. A peer applies the diver's tombstone as a
/// single-row delete and its FK repair then sets every dangling `diver_id` to
/// NULL, which several readers treat as "shared with every diver": without a
/// tombstone the deleted diver's templates and kinds would surface for
/// everyone on the other devices.
void main() {
  late DiverRepository repository;
  late AppDatabase db;
  const stale = 1000;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiverRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDiver(String id, {bool isDefault = false}) async {
    await db
        .into(db.divers)
        .insert(
          DiversCompanion(
            id: Value(id),
            name: Value(id),
            isDefault: Value(isDefault),
            createdAt: const Value(stale),
            updatedAt: const Value(stale),
          ),
        );
  }

  Future<bool> diverExists(String id) async =>
      (await db
              .customSelect(
                'SELECT 1 FROM divers WHERE id = ?',
                variables: [Variable<String>(id)],
              )
              .get())
          .isNotEmpty;

  Future<int> countOf(String table, String id) async =>
      (await db
              .customSelect(
                'SELECT COUNT(*) AS n FROM $table WHERE id = ?',
                variables: [Variable<String>(id)],
              )
              .getSingle())
          .read<int>('n');

  Future<int> tombstonesFor(String entityType, String recordId) async =>
      (await db
              .customSelect(
                'SELECT COUNT(*) AS n FROM deletion_log '
                'WHERE entity_type = ? AND record_id = ?',
                variables: [
                  Variable<String>(entityType),
                  Variable<String>(recordId),
                ],
              )
              .getSingle())
          .read<int>('n');

  Future<int> pendingCountFor(String entityType, String recordId) async =>
      (await db
              .customSelect(
                'SELECT COUNT(*) AS n FROM sync_records WHERE entity_type = ? '
                "AND record_id = ? AND sync_status = 'pending'",
                variables: [
                  Variable<String>(entityType),
                  Variable<String>(recordId),
                ],
              )
              .getSingle())
          .read<int>('n');

  Future<void> insertServiceKind(String id, {String? diverId}) async {
    await db
        .into(db.serviceKinds)
        .insert(
          ServiceKindsCompanion.insert(
            id: id,
            name: 'O2 clean',
            diverId: Value(diverId),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
  }

  Future<void> insertEquipment(String id, {String? diverId}) async {
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: 'regulator',
            diverId: Value(diverId),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
  }

  Future<void> insertSchedule(String id, String equipmentId, String kindId) =>
      db
          .into(db.serviceSchedules)
          .insert(
            ServiceSchedulesCompanion.insert(
              id: id,
              equipmentId: equipmentId,
              serviceKindId: kindId,
              createdAt: stale,
              updatedAt: stale,
            ),
          );

  /// One seeder per diver-owned table: each inserts a row owned by
  /// `diver-a` (plus the child rows that hang off it) and names the rows the
  /// delete must have removed, as (table, sync entity type, id).
  final seeders = <String, Future<List<(String, String, String)>> Function()>{
    'a Health body measurement': () async {
      await db
          .into(db.diverHealthMeasurements)
          .insert(
            DiverHealthMeasurementsCompanion.insert(
              id: 'health-a',
              diverId: 'diver-a',
              measurementType: 'bodyMass',
              value: 80,
              canonicalUnit: 'kg',
              sourceUnit: 'kg',
              measuredAt: stale,
              endedAt: stale,
              sourceId: 'scale-a',
              sourceName: 'Scale',
              sourceDeviceId: 'watch-a',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('diver_health_measurements', 'diverHealthMeasurements', 'health-a'),
      ];
    },
    'a custom service kind': () async {
      await insertServiceKind('kind-a', diverId: 'diver-a');
      return [('service_kinds', 'serviceKinds', 'kind-a')];
    },
    'a weight preset and its entries': () async {
      await db
          .into(db.weightPresets)
          .insert(
            WeightPresetsCompanion.insert(
              id: 'wp-a',
              displayName: 'Drysuit',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.weightPresetEntries)
          .insert(
            WeightPresetEntriesCompanion.insert(
              id: 'wpe-a',
              presetId: 'wp-a',
              weightType: 'belt',
              amountKg: 4,
              createdAt: stale,
            ),
          );
      return [
        ('weight_presets', 'weightPresets', 'wp-a'),
        ('weight_preset_entries', 'weightPresetEntries', 'wpe-a'),
      ];
    },
    'a cylinder config and its items': () async {
      await db
          .into(db.cylinderConfigs)
          .insert(
            CylinderConfigsCompanion.insert(
              id: 'cc-a',
              name: 'Sidemount',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.cylinderConfigItems)
          .insert(
            CylinderConfigItemsCompanion.insert(
              id: 'cci-a',
              configId: 'cc-a',
              tankRole: 'backGas',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('cylinder_configs', 'cylinderConfigs', 'cc-a'),
        ('cylinder_config_items', 'cylinderConfigItems', 'cci-a'),
      ];
    },
    'a transmitter': () async {
      await db
          .into(db.transmitters)
          .insert(
            TransmittersCompanion.insert(
              id: 'tx-a',
              label: 'Back gas',
              tankRole: 'backGas',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [('transmitters', 'transmitters', 'tx-a')];
    },
    'a saved query': () async {
      await db
          .into(db.savedQueries)
          .insert(
            SavedQueriesCompanion.insert(
              id: 'sq-a',
              subject: 'dives',
              name: 'Deep',
              queryJson: '{"version":1,"node":{"t":"text","words":["x"]}}',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [('saved_queries', 'savedQueries', 'sq-a')];
    },
    'a rule': () async {
      await db
          .into(db.rules)
          .insert(
            RulesCompanion.insert(
              id: 'rule-a',
              subject: 'dives',
              name: 'Deep',
              conditionJson: '',
              actionsJson: '{"version":1,"actions":[]}',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [('rules', 'rules', 'rule-a')];
    },
    'a rule run and its change': () async {
      await db
          .into(db.ruleRuns)
          .insert(
            RuleRunsCompanion.insert(
              id: 'run-a',
              trigger: 'imported',
              ranAt: stale,
              changedCount: 1,
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.ruleRunChanges)
          .insert(
            RuleRunChangesCompanion.insert(
              id: 'change-a',
              runId: 'run-a',
              subject: 'dives',
              targetId: 'd',
              ruleName: 'Deep',
              field: 'diveTypes',
              beforeJson: '[]',
              afterJson: '["deep"]',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('rule_runs', 'ruleRuns', 'run-a'),
        ('rule_run_changes', 'ruleRunChanges', 'change-a'),
      ];
    },
    'an underwater route': () async {
      await db
          .into(db.navTracks)
          .insert(
            NavTracksCompanion.insert(
              id: 'route-a',
              diverId: const Value('diver-a'),
              source: 'seacraft_enc',
              startTime: stale,
              endTime: stale,
              pointCount: 0,
              points: Uint8List(0),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [('nav_tracks', 'navTracks', 'route-a')];
    },
    'a cylinder fill': () async {
      await db
          .into(db.cylinderFills)
          .insert(
            CylinderFillsCompanion.insert(
              id: 'fill-a',
              passportId: 'pp-a',
              filledAt: stale,
              o2Percent: 32,
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [('cylinder_fills', 'cylinderFills', 'fill-a')];
    },
    'a custom dive role': () async {
      await db
          .into(db.diveRoles)
          .insert(
            DiveRolesCompanion.insert(
              id: 'role-a',
              name: 'Safety diver',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [('dive_roles', 'diveRoles', 'role-a')];
    },
    'a custom certification agency and level': () async {
      await db
          .into(db.customCertificationAgencies)
          .insert(
            CustomCertificationAgenciesCompanion.insert(
              id: 'agency-a',
              diverId: 'diver-a',
              name: 'Club X',
              colorArgb: 0xFF3B82F6,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.customCertificationLevels)
          .insert(
            CustomCertificationLevelsCompanion.insert(
              id: 'level-a',
              diverId: 'diver-a',
              agencyId: 'agency-a',
              name: 'Club Diver',
              isProgression: true,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        (
          'custom_certification_agencies',
          'customCertificationAgencies',
          'agency-a',
        ),
        ('custom_certification_levels', 'customCertificationLevels', 'level-a'),
      ];
    },
    'a saved dive series and its plan': () async {
      await db
          .into(db.divePlanSeries)
          .insert(
            DivePlanSeriesCompanion.insert(
              id: 'series-a',
              name: 'Saturday',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.divePlans)
          .insert(
            DivePlansCompanion.insert(
              id: 'plan-s',
              name: 'Saturday',
              diverId: const Value('diver-a'),
              seriesId: const Value('series-a'),
              seriesIndex: const Value(0),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('dive_plan_series', 'divePlanSeries', 'series-a'),
        ('dive_plans', 'divePlans', 'plan-s'),
      ];
    },
    'a dive plan with its tanks and segments': () async {
      await db
          .into(db.divePlans)
          .insert(
            DivePlansCompanion.insert(
              id: 'plan-a',
              name: 'Wreck',
              gfLow: const Value(30),
              gfHigh: const Value(70),
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.divePlanTanks)
          .insert(
            DivePlanTanksCompanion.insert(
              id: 'ptank-a',
              planId: 'plan-a',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.divePlanSegments)
          .insert(
            DivePlanSegmentsCompanion.insert(
              id: 'pseg-a',
              planId: 'plan-a',
              type: 'bottom',
              startDepth: 30,
              endDepth: 30,
              durationSeconds: 1200,
              tankId: 'ptank-a',
              gasO2: 0.21,
              gasHe: 0,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.divePlanMissions)
          .insert(
            DivePlanMissionsCompanion.insert(
              id: 'plan-a',
              planId: 'plan-a',
              batteryReserveFraction: const Value(1 / 3),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.divePlanMissionLegs)
          .insert(
            DivePlanMissionLegsCompanion.insert(
              id: 'pleg-a',
              planId: 'plan-a',
              label: 'T',
              distanceM: 300,
              depthM: 20,
              headingDeg: 90,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.divePlanMissionMembers)
          .insert(
            DivePlanMissionMembersCompanion.insert(
              id: 'pmember-a',
              planId: 'plan-a',
              displayName: 'Sam',
              sacBottom: 15,
              swimSpeedMps: 0.2,
              scooterName: 'Blacktip',
              scooterSpeedMps: 0.9,
              scooterBurnSeconds: 5400,
              towSpeedFactor: 0.6,
              towBurnFactor: 1.5,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('dive_plans', 'divePlans', 'plan-a'),
        ('dive_plan_tanks', 'divePlanTanks', 'ptank-a'),
        ('dive_plan_segments', 'divePlanSegments', 'pseg-a'),
        ('dive_plan_missions', 'divePlanMissions', 'plan-a'),
        ('dive_plan_mission_legs', 'divePlanMissionLegs', 'pleg-a'),
        ('dive_plan_mission_members', 'divePlanMissionMembers', 'pmember-a'),
      ];
    },
    'a trip checklist template and its items': () async {
      await db
          .into(db.checklistTemplates)
          .insert(
            ChecklistTemplatesCompanion.insert(
              id: 'ct-a',
              name: 'Liveaboard',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.checklistTemplateSections)
          .insert(
            ChecklistTemplateSectionsCompanion.insert(
              id: 'cts-a',
              templateId: 'ct-a',
              title: 'Documents',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.checklistTemplateItems)
          .insert(
            ChecklistTemplateItemsCompanion.insert(
              id: 'cti-a',
              templateId: 'ct-a',
              title: 'Passport',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('checklist_templates', 'checklistTemplates', 'ct-a'),
        ('checklist_template_sections', 'checklistTemplateSections', 'cts-a'),
        ('checklist_template_items', 'checklistTemplateItems', 'cti-a'),
      ];
    },
    'a pre-dive checklist template and its items': () async {
      await db
          .into(db.preDiveChecklistTemplates)
          .insert(
            PreDiveChecklistTemplatesCompanion.insert(
              id: 'pdt-a',
              name: 'CCR build',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.preDiveChecklistTemplateSections)
          .insert(
            PreDiveChecklistTemplateSectionsCompanion.insert(
              id: 'pdts-a',
              templateId: 'pdt-a',
              title: 'Cells',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.preDiveChecklistTemplateItems)
          .insert(
            PreDiveChecklistTemplateItemsCompanion.insert(
              id: 'pdti-a',
              templateId: 'pdt-a',
              title: 'Cells',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('pre_dive_checklist_templates', 'preDiveChecklistTemplates', 'pdt-a'),
        (
          'pre_dive_checklist_template_sections',
          'preDiveChecklistTemplateSections',
          'pdts-a',
        ),
        (
          'pre_dive_checklist_template_items',
          'preDiveChecklistTemplateItems',
          'pdti-a',
        ),
      ];
    },
    'a pre-dive session and its items': () async {
      await db
          .into(db.preDiveSessions)
          .insert(
            PreDiveSessionsCompanion.insert(
              id: 'pds-a',
              templateName: 'CCR build',
              startedAt: stale,
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.preDiveSessionSections)
          .insert(
            PreDiveSessionSectionsCompanion.insert(
              id: 'pdss-a',
              sessionId: 'pds-a',
              title: 'Cells',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.preDiveSessionItems)
          .insert(
            PreDiveSessionItemsCompanion.insert(
              id: 'pdsi-a',
              sessionId: 'pds-a',
              title: 'Cells',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('pre_dive_sessions', 'preDiveSessions', 'pds-a'),
        ('pre_dive_session_sections', 'preDiveSessionSections', 'pdss-a'),
        ('pre_dive_session_items', 'preDiveSessionItems', 'pdsi-a'),
      ];
    },
    // The trip is not listed: private trips are deleted in bulk without a
    // tombstone. Its checklist and weather rows reference it with no
    // ON DELETE action, so they are what blocked `DELETE FROM trips`.
    'a trip with a checklist and weather': () async {
      await db
          .into(db.trips)
          .insert(
            TripsCompanion.insert(
              id: 'trip-a',
              name: 'Red Sea',
              startDate: const Value(stale),
              endDate: const Value(stale),
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.tripChecklists)
          .insert(
            TripChecklistsCompanion.insert(
              id: 'tc-a',
              tripId: 'trip-a',
              name: 'Checklist',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.tripChecklistSections)
          .insert(
            TripChecklistSectionsCompanion.insert(
              id: 'tcs-a',
              checklistId: 'tc-a',
              title: 'Documents',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.tripChecklistItems)
          .insert(
            TripChecklistItemsCompanion.insert(
              id: 'tci-a',
              checklistId: 'tc-a',
              title: 'Passport',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.tripDayWeather)
          .insert(
            TripDayWeatherCompanion.insert(
              id: 'tdw-a',
              tripId: 'trip-a',
              date: stale,
              latitude: 27.9,
              longitude: 34.3,
              fetchedAt: stale,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('trip_checklists', 'tripChecklists', 'tc-a'),
        ('trip_checklist_sections', 'tripChecklistSections', 'tcs-a'),
        ('trip_checklist_items', 'tripChecklistItems', 'tci-a'),
        ('trip_day_weather', 'tripDayWeather', 'tdw-a'),
      ];
    },
    // A custom currency rule references the diver with no ON DELETE action.
    // The pref and event cascade with the certification, so the delete has
    // to tombstone them itself (issue #2267).
    'a custom currency rule and a certification with currency rows': () async {
      await db
          .into(db.certificationCurrencyRules)
          .insert(
            CertificationCurrencyRulesCompanion.insert(
              id: 'ccr-a',
              diverId: const Value('diver-a'),
              name: 'Club refresher',
              clockKind: 'activity',
              lapseDays: 365,
              leadDays: 90,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.certifications)
          .insert(
            CertificationsCompanion.insert(
              id: 'cert-a',
              name: 'Open Water',
              agency: 'padi',
              diverId: const Value('diver-a'),
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.certificationCurrencyPrefs)
          .insert(
            CertificationCurrencyPrefsCompanion.insert(
              id: 'ccp-a',
              certificationId: 'cert-a',
              ruleId: 'ccr-a',
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      await db
          .into(db.certificationCurrencyEvents)
          .insert(
            CertificationCurrencyEventsCompanion.insert(
              id: 'cce-a',
              certificationId: 'cert-a',
              eventType: 'refresher',
              eventDate: stale,
              createdAt: stale,
              updatedAt: stale,
            ),
          );
      return [
        ('certification_currency_rules', 'certificationCurrencyRules', 'ccr-a'),
        ('certifications', 'certifications', 'cert-a'),
        ('certification_currency_prefs', 'certificationCurrencyPrefs', 'ccp-a'),
        (
          'certification_currency_events',
          'certificationCurrencyEvents',
          'cce-a',
        ),
      ];
    },
  };

  for (final MapEntry(key: label, value: seed) in seeders.entries) {
    test('a diver who owns $label can be deleted', () async {
      await insertDiver('diver-a');
      await insertDiver('diver-b', isDefault: true);
      final owned = await seed();

      await repository.deleteDiverWithReassignment('diver-a');

      expect(await diverExists('diver-a'), isFalse);
      expect(await diverExists('diver-b'), isTrue);
      for (final (table, entityType, id) in owned) {
        expect(
          await countOf(table, id),
          0,
          reason: '$table row $id belonged to the deleted diver',
        );
        expect(
          await tombstonesFor(entityType, id),
          1,
          reason: 'a peer keeps $entityType $id without a tombstone',
        );
      }
    });
  }

  group('a custom service kind still scheduled on surviving gear', () {
    test('moves to the surviving diver instead of taking the schedule '
        'with it', () async {
      // service_schedules.service_kind_id cascades, so deleting Alice's kind
      // would silently delete Bob's service clock.
      await insertDiver('diver-a');
      await insertDiver('diver-b', isDefault: true);
      await insertServiceKind('kind-a', diverId: 'diver-a');
      await insertEquipment('reg-b', diverId: 'diver-b');
      await insertSchedule('sched-b', 'reg-b', 'kind-a');

      await repository.deleteDiverWithReassignment('diver-a');

      final kind = await db
          .customSelect(
            "SELECT diver_id, updated_at FROM service_kinds WHERE id = 'kind-a'",
          )
          .getSingle();
      expect(kind.readNullable<String>('diver_id'), 'diver-b');
      expect(
        kind.read<int>('updated_at'),
        greaterThan(stale),
        reason: 'a peer cannot see a change that did not move updated_at',
      );
      expect(await pendingCountFor('serviceKinds', 'kind-a'), 1);
      expect(await tombstonesFor('serviceKinds', 'kind-a'), 0);
      expect(await countOf('service_schedules', 'sched-b'), 1);
    });

    test('becomes shared when no diver survives', () async {
      await insertDiver('diver-a');
      await insertServiceKind('kind-a', diverId: 'diver-a');
      // Ownerless gear (legacy or synced) outlives every diver.
      await insertEquipment('reg-x');
      await insertSchedule('sched-x', 'reg-x', 'kind-a');

      await repository.deleteDiverWithReassignment('diver-a');

      expect(await diverExists('diver-a'), isFalse);
      final kind = await db
          .customSelect(
            "SELECT diver_id FROM service_kinds WHERE id = 'kind-a'",
          )
          .getSingle();
      expect(kind.readNullable<String>('diver_id'), isNull);
      expect(await pendingCountFor('serviceKinds', 'kind-a'), 1);
      expect(await countOf('service_schedules', 'sched-x'), 1);
    });

    test("the diver's own gear does not keep the kind alive", () async {
      // Alice's regulator goes with her, and its schedule with it, so
      // nothing still needs the kind.
      await insertDiver('diver-a');
      await insertDiver('diver-b', isDefault: true);
      await insertServiceKind('kind-a', diverId: 'diver-a');
      await insertEquipment('reg-a', diverId: 'diver-a');
      await insertSchedule('sched-a', 'reg-a', 'kind-a');

      await repository.deleteDiverWithReassignment('diver-a');

      expect(await countOf('service_kinds', 'kind-a'), 0);
      expect(await tombstonesFor('serviceKinds', 'kind-a'), 1);
    });
  });

  test("a surviving plan linked to the diver's dives and site is cleared, "
      'stamped and marked', () async {
    // dive_plans.source_dive_id, linked_dive_id and site_id reference dives
    // and dive_sites with no ON DELETE action, and plans are not owned by a
    // diver in practice, so any plan built from or linked to one of the
    // diver's dives failed the `DELETE FROM dives` step, and one set at the
    // diver's private site failed `DELETE FROM dive_sites`.
    await insertDiver('diver-a');
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 'site-a',
            name: 'Thistlegorm',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-a',
            diverId: const Value('diver-a'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.divePlans)
        .insert(
          DivePlansCompanion.insert(
            id: 'plan-x',
            name: 'Repeat',
            gfLow: const Value(30),
            gfHigh: const Value(70),
            sourceDiveId: const Value('dive-a'),
            linkedDiveId: const Value('dive-a'),
            siteId: const Value('site-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    expect(await diverExists('diver-a'), isFalse);
    final plan = await db
        .customSelect(
          'SELECT source_dive_id, linked_dive_id, site_id, updated_at '
          "FROM dive_plans WHERE id = 'plan-x'",
        )
        .getSingle();
    expect(plan.readNullable<String>('source_dive_id'), isNull);
    expect(plan.readNullable<String>('linked_dive_id'), isNull);
    expect(plan.readNullable<String>('site_id'), isNull);
    expect(plan.read<int>('updated_at'), greaterThan(stale));
    expect(await pendingCountFor('divePlans', 'plan-x'), 1);
  });

  test("a surviving plan in the diver's series and a surviving series "
      "following the diver's dive are freed, stamped and marked", () async {
    // dive_plans.series_id and dive_plan_series.followed_dive_id have no
    // ON DELETE action (issue #3565), so either would fail the delete of
    // the diver's series or dives.
    await insertDiver('diver-a');
    await insertDiver('diver-b', isDefault: true);
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-a',
            diverId: const Value('diver-a'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.divePlanSeries)
        .insert(
          DivePlanSeriesCompanion.insert(
            id: 'series-a',
            name: 'Alice day',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.divePlanSeries)
        .insert(
          DivePlanSeriesCompanion.insert(
            id: 'series-b',
            name: 'Bob day',
            diverId: const Value('diver-b'),
            followedDiveId: const Value('dive-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.divePlans)
        .insert(
          DivePlansCompanion.insert(
            id: 'plan-x',
            name: 'Ownerless',
            seriesId: const Value('series-a'),
            seriesIndex: const Value(1),
            createdAt: stale,
            updatedAt: stale,
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    expect(await diverExists('diver-a'), isFalse);
    expect(await countOf('dive_plan_series', 'series-a'), 0);
    expect(await tombstonesFor('divePlanSeries', 'series-a'), 1);
    final plan = await db
        .customSelect(
          "SELECT series_id, updated_at FROM dive_plans WHERE id = 'plan-x'",
        )
        .getSingle();
    expect(plan.readNullable<String>('series_id'), isNull);
    expect(plan.read<int>('updated_at'), greaterThan(stale));
    expect(await pendingCountFor('divePlans', 'plan-x'), 1);
    final series = await db
        .customSelect(
          'SELECT followed_dive_id, updated_at FROM dive_plan_series '
          "WHERE id = 'series-b'",
        )
        .getSingle();
    expect(series.readNullable<String>('followed_dive_id'), isNull);
    expect(series.read<int>('updated_at'), greaterThan(stale));
    expect(await pendingCountFor('divePlanSeries', 'series-b'), 1);
  });

  test("another diver's dive at the diver's dive center is cleared, stamped "
      'and marked', () async {
    // dives.dive_center_id references dive_centers with no ON DELETE
    // action, so Bob's dive logged at Alice's center failed
    // `DELETE FROM dive_centers`.
    await insertDiver('diver-a');
    await insertDiver('diver-b', isDefault: true);
    await db
        .into(db.diveCenters)
        .insert(
          DiveCentersCompanion.insert(
            id: 'center-a',
            name: 'Blue Planet',
            diverId: const Value('diver-a'),
            createdAt: stale,
            updatedAt: stale,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-b',
            diverId: const Value('diver-b'),
            diveCenterId: const Value('center-a'),
            diveDateTime: stale,
            createdAt: stale,
            updatedAt: stale,
          ),
        );

    await repository.deleteDiverWithReassignment('diver-a');

    expect(await diverExists('diver-a'), isFalse);
    final dive = await db
        .customSelect(
          "SELECT dive_center_id, updated_at FROM dives WHERE id = 'dive-b'",
        )
        .getSingle();
    expect(dive.readNullable<String>('dive_center_id'), isNull);
    expect(dive.read<int>('updated_at'), greaterThan(stale));
    expect(await pendingCountFor('dives', 'dive-b'), 1);
  });

  /// Every foreign key in the live schema, as (from table, from column,
  /// referenced table, ON DELETE action).
  Future<List<(String, String, String, String)>> foreignKeys() async {
    final tables = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%'",
        )
        .get();
    return [
      for (final row in tables)
        for (final k
            in await db
                .customSelect(
                  "PRAGMA foreign_key_list('${row.read<String>('name')}')",
                )
                .get())
          (
            row.read<String>('name'),
            k.read<String>('from'),
            k.read<String>('table'),
            k.read<String>('on_delete').toUpperCase(),
          ),
    ];
  }

  test('every table owned by a diver is either cascaded by the schema or '
      'cleared by the diver delete', () async {
    // Adding a table with a plain `diver_id REFERENCES divers(id)` re-breaks
    // the delete for any diver who owns a row of it. This fails until the
    // new table gets an ON DELETE action or a step in
    // deleteDiverWithReassignment, and is listed in _clearedByDelete. SET
    // NULL keeps the row and cannot block the delete, as in the reference
    // census below (equipment_ownership_events, issue #2046).
    final unhandled = {
      for (final (table, _, target, onDelete) in await foreignKeys())
        if (target == 'divers' &&
            onDelete != 'CASCADE' &&
            onDelete != 'SET NULL' &&
            !_clearedByDelete.contains(table))
          table,
    };
    expect(unhandled, isEmpty);
  });

  test('every reference into a table the diver delete clears is either '
      'acted on by the schema or cleared by the delete', () async {
    // A row that survives the delete (another diver's, or an ownerless one)
    // and points with no ON DELETE action at a row the delete removes fails
    // that DELETE and rolls the diver deletion back: a plan at the diver's
    // site, another diver's dive at the diver's center, a checklist on the
    // diver's trip. This fails until the new reference gets an ON DELETE
    // action or a clearing step in deleteDiverWithReassignment, and is listed
    // here.
    const clearedReferences = {
      'checklist_template_items.template_id',
      'checklist_template_sections.template_id',
      'dive_plan_mission_legs.plan_id',
      'dive_plan_series.followed_dive_id',
      'dive_plan_mission_members.plan_id',
      'dive_plan_missions.plan_id',
      'dive_plan_segments.plan_id',
      'dive_plan_tanks.plan_id',
      'dive_plans.linked_dive_id',
      'dive_plans.series_id',
      'dive_plans.site_id',
      'dive_plans.source_dive_id',
      'dives.computer_id',
      'dives.dive_center_id',
      'dives.site_id',
      'dives.trip_id',
      'liveaboard_detail_records.trip_id',
      'pre_dive_checklist_template_items.template_id',
      'pre_dive_checklist_template_sections.template_id',
      'trip_checklists.trip_id',
      'trip_costs.trip_id',
      'trip_day_weather.trip_id',
      'trip_cylinders.trip_id',
      'trip_itinerary_days.trip_id',
    };
    final unhandled = {
      for (final (table, column, target, onDelete) in await foreignKeys())
        if (_clearedByDelete.contains(target) &&
            onDelete != 'CASCADE' &&
            onDelete != 'SET NULL' &&
            !clearedReferences.contains('$table.$column'))
          '$table.$column',
    };
    expect(unhandled, isEmpty);
  });
}

/// The tables whose `diver_id` references `divers` without a cascade and
/// that deleteDiverWithReassignment clears itself.
const _clearedByDelete = {
  'buddies',
  'buddy_groups',
  'certification_currency_rules',
  'certifications',
  'checklist_templates',
  'custom_certification_agencies',
  'custom_certification_levels',
  'cylinder_configs',
  'dive_centers',
  'dive_computers',
  'dive_plan_series',
  'dive_plans',
  'dive_roles',
  'dive_sites',
  'dive_types',
  'diver_settings',
  'diver_health_measurements',
  'diver_weight_entries',
  'dives',
  'documents',
  'equipment',
  'equipment_locations',
  'equipment_sets',
  'pre_dive_checklist_templates',
  'pre_dive_sessions',
  'service_kinds',
  'site_types',
  'tags',
  'tank_presets',
  'transmitters',
  'cylinder_fills',
  'saved_queries',
  'rules',
  'rule_runs',
  'nav_tracks',
  'trips',
  'weight_presets',
};
