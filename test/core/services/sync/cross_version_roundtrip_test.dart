// Characterization tests for cross-version sync (issue #1089).
//
// A peer on an older schema (the App Store fleet during an Apple review
// window) republishes rows WITHOUT the columns its build does not know.
// These tests freeze the receiving-side behavior that makes that safe:
//  - the #474 overlay refills omitted keys from the local row,
//  - a tied HLC keeps local (an unedited old-peer snapshot applies nothing),
//  - rows created on the old device apply with newer columns as null.
// The compatibility floor (AppDatabase.minimumCompatibleSchemaVersion)
// asserts this safety; when a migration raises the floor, extend
// postV137DiveKeys and add the analogous projection for the new boundary.
//
// The floor moved 137 -> 160 with the service type unification, which renamed
// the synced column service_records.service_type to service_category. That
// stops pre-160 peers applying OUR payloads, but the gate is one-directional,
// so the second group below covers the direction the floor cannot reach: a
// pre-160 peer's payload, keyed with the old spelling, arriving here.
// postV137DiveKeys stays as the record of the previous boundary.
//
// The floor moved 183 -> 210 with the cylinder gear link: v210 lets a gear
// item a cylinder is linked to be deleted, and an older reader cannot apply
// that tombstone. v210 adds no synced column, so no new projection is
// needed. The direction the floor cannot reach, an older peer's payload
// arriving here, has nothing new to carry: that peer cannot delete such an
// item, and its live tank rows meet the parentRefs guard, which
// sync_deletion_propagation_test.dart covers for this link.
//
// The floor moved 224 -> 240 with scoped event tombstones (#1926): this
// build replaces a dive's per-event tombstones with one tombstone for the
// whole set, which an older reader stores as an inert unknown type, leaving
// the events on that device for good. The direction the floor cannot reach,
// an older peer republishing events we scope-deleted, is the merge guard's
// job; the last group below covers it.
//
// The floor moved 240 -> 275 with the decimal start pressure (#3091): v275
// retypes diver_settings.default_start_pressure from INTEGER to REAL, and an
// older reader's DiverSetting.fromJson casts the field to int, so our
// decimals would throw there. v275 adds no column, so no new projection is
// needed. The direction the floor cannot reach, an older peer's whole-bar int
// arriving here, is covered by sync_diver_settings_start_pressure_test.dart.
//
// The floor moved 280 -> 297 -> 298 -> 299 -> 300 by checklist sections
// (#3360), one rung per table group: each drops a synced free-text
// `category`/`section` column in favour of a `sectionId` row reference.
// Every rung's group below proves the same thing the v137 group above
// proves for dives.visibilityMeters: an old peer's payload, genuinely
// missing the `sectionId` key (never carrying it as an explicit null),
// still applies its own edit without nulling out a `sectionId` this
// device already backfilled or set locally.
//
// The floor moved 300 -> 308 with the planner Setup defaults (#3552):
// v305/v306/v308 make synced dive_plans and dive_plan_missions columns
// nullable, and an older reader's fromJson throws on the NULL that now
// means "follow Settings". v305-v308 add no key an older peer omits, so no
// new projection is needed. The direction the floor cannot reach, an older
// peer's concrete value arriving here, decodes as a plain override; the
// migration_v305/v306/v308 tests pin the floor itself.
//
// The floor moved 402 -> 411 with the plan's printed runtime (#5240): v411
// adds dive_plans.summary_printed_runtime_minutes, which must describe the
// plan's current runtime. The direction the floor cannot reach, an older
// peer's plan edit arriving here without the key, is covered through the
// real merge path by sync_plan_printed_runtime_old_peer_test.dart.
//
// The floor moved 442 -> 540 with animal groups (#5692): v540 adds the
// synced column species.is_group. The direction the floor cannot reach, an
// older peer's edit of a group arriving here without the key, is the second
// to last group below: the flag this device holds must survive it.
//
// The floor moved 540 -> 590 with the numbers agencies give a dive center
// (#5661): v590 adds the synced column dive_centers.affiliation_numbers. The
// direction the floor cannot reach, an older peer's edit of a center
// arriving here without the key, is the last group below.
//
// The floor moved 640 -> 650 with a dive center's WhatsApp number (#5660):
// v650 adds the synced column dive_centers.whatsapp, covered by the same
// group.
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' hide DiveCenter, Trip;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_manifest.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_series_codec.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/core/database/trip_checklist_default.dart';
import 'package:submersion/features/checklists/data/repositories/checklist_template_repository.dart';
import 'package:submersion/features/checklists/data/repositories/trip_checklist_repository.dart';
import 'package:submersion/features/checklists/data/repositories/trip_checklists_repository.dart';
import 'package:submersion/features/checklists/domain/entities/checklist_template.dart'
    as checklist_template;
import 'package:submersion/features/checklists/domain/entities/trip_checklist_item.dart'
    as trip_checklist;
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart'
    as pre_dive_template;
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart'
    as pre_dive_session;
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// The dives-table JSON keys a schema-137 (v1.7.2) build does not know.
/// From the migration ladder: v144 added dives.visibility_meters; no other
/// dives column landed between 138 and 153. v278 added
/// dives.visibility_min_meters and visibility_max_meters (issue #3226), and
/// v425 dives.swell_min_meters and swell_max_meters (issue #5197).
/// Extend this list when a later migration adds a dives column, so the
/// projection stays a faithful model of what the oldest supported reader
/// republishes.
const postV137DiveKeys = [
  'visibilityMeters',
  'visibilityMinMeters',
  'visibilityMaxMeters',
  'swellMinMeters',
  'swellMaxMeters',
];

void main() {
  group('v137 peer round-trip through the real merge path (#1089)', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    SyncService buildService() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );

    /// Seeds a synced (non-pending) dive carrying a post-137 column value,
    /// returning its full exported JSON: the row as this newer device would
    /// publish it.
    Future<Map<String, dynamic>> seedModernDive(String id) async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: id).copyWith(name: 'Original Name'),
      );
      final db = DatabaseService.instance.database;
      await db.customStatement(
        'UPDATE dives SET visibility_meters = 12.5 WHERE id = ?',
        [id],
      );
      final row = await SyncDataSerializer().fetchRecord('dives', id);
      expect(row!['visibilityMeters'], 12.5, reason: 'precondition');
      expect(row['hlc'], isNotNull, reason: 'precondition: row is clocked');
      await SyncRepository().resetSyncState();
      return Map<String, dynamic>.from(row);
    }

    /// Projects [row] onto the v137 dives schema: exactly what a 1.7.2 device
    /// ends up storing (fromJson ignores unknown keys) and later re-exporting
    /// (its row genuinely lacks the newer columns, so their keys are absent).
    Map<String, dynamic> asV137Peer(Map<String, dynamic> row) {
      final projected = Map<String, dynamic>.from(row);
      for (final key in postV137DiveKeys) {
        projected.remove(key);
      }
      return projected;
    }

    /// Publishes [diveRow] as peer `peer-137`'s data and pulls it through the
    /// full real pipeline (performSync, _mergeEntity, overlay, upsert).
    Future<void> pullPeerDive(Map<String, dynamic> diveRow) async {
      final data = SyncData(dives: [diveRow]);
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-137',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, 'peer-137', payload);
      final result = await buildService().performSync();
      // A per-row apply failure flips the whole run to error, so this
      // assertion covers recordsFailed too.
      expect(result.status, isNot(SyncResultStatus.error));
    }

    test('old-peer edit applies AND the post-137 column survives', () async {
      final row = await seedModernDive('dive-xver');

      // The v137 peer edits the dive: its republished row carries only v137
      // keys, the edit, and a strictly-greater HLC minted by its own clock.
      final peerRow = asV137Peer(row)
        ..['name'] = 'Renamed on old device'
        ..['hlc'] = Hlc(
          Hlc.parse(row['hlc'] as String).physicalTime + 60000,
          0,
          'peer-137',
        ).toString()
        ..['updatedAt'] = (row['updatedAt'] as int) + 60000;

      await pullPeerDive(peerRow);

      final after = await SyncDataSerializer().fetchRecord(
        'dives',
        'dive-xver',
      );
      expect(
        after!['name'],
        'Renamed on old device',
        reason: 'the old peer legitimately won LWW; its edit must apply',
      );
      expect(
        after['visibilityMeters'],
        12.5,
        reason: 'THE HAZARD: the column the old peer never knew must survive',
      );
    });

    test(
      'tied-HLC republish (unedited old-peer snapshot) applies nothing',
      () async {
        final row = await seedModernDive('dive-tie');

        // The old peer republishes its full base without editing: same HLC.
        final peerRow = asV137Peer(row)..['name'] = 'Should Not Apply';

        await pullPeerDive(peerRow);

        final after = await SyncDataSerializer().fetchRecord(
          'dives',
          'dive-tie',
        );
        expect(
          after!['name'],
          'Original Name',
          reason: 'a tied HLC keeps local; nothing applies',
        );
        expect(after['visibilityMeters'], 12.5);
      },
    );

    test('row CREATED on the old device applies cleanly', () async {
      final template = await seedModernDive('dive-template');

      // A brand-new dive logged on the v137 device: no post-137 keys at all,
      // an id this device has never seen, the old device's own clock.
      final peerRow = asV137Peer(template)
        ..['id'] = 'dive-born-on-137'
        ..['name'] = 'Logged on old device'
        ..['hlc'] = Hlc(
          Hlc.parse(template['hlc'] as String).physicalTime + 60000,
          0,
          'peer-137',
        ).toString();

      await pullPeerDive(peerRow);

      final after = await SyncDataSerializer().fetchRecord(
        'dives',
        'dive-born-on-137',
      );
      expect(after, isNotNull, reason: 'the new row must apply');
      expect(after!['name'], 'Logged on old device');
      expect(
        after['visibilityMeters'],
        isNull,
        reason: 'nullable post-137 column backfills as null, not garbage',
      );
    });
  });

  group('pre-160 peer publishing a service record (service type rename)', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
      // service_records.equipment_id is a real FK and foreign_keys is ON.
      await DatabaseService.instance.database.customStatement(
        "INSERT INTO equipment (id, name, type, purchase_currency, "
        "custom_reminder_enabled, custom_reminder_days, created_at, "
        "updated_at) VALUES ('e-xver', 'Reg', 'regulator', 'USD', 0, '', 1, 1)",
      );
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    SyncService buildService() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );

    /// Publishes one service-record row as a peer and pulls it through the
    /// full real pipeline (performSync, _mergeEntity, overlay, upsert).
    Future<void> pullPeerServiceRecord(Map<String, dynamic> row) async {
      final data = SyncData(serviceRecords: [row]);
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-159',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, 'peer-159', payload);
      final result = await buildService().performSync();
      expect(result.status, isNot(SyncResultStatus.error));
    }

    Map<String, dynamic> legacyRow(String id, String category) => {
      'id': id,
      'equipmentId': 'e-xver',
      // The pre-160 spelling. This is the whole point of the test.
      'serviceType': category,
      'serviceKindId': null,
      'serviceDate': 1700000000000,
      'provider': null,
      'cost': null,
      'currency': 'USD',
      'nextServiceDue': null,
      'notes': '',
      'createdAt': 1700000000000,
      'updatedAt': 1700000000000,
      'hlc': const Hlc(1700000000000, 0, 'peer-159').toString(),
    };

    test('an old-key payload applies through the merge path', () async {
      await pullPeerServiceRecord(legacyRow('rec-xver', 'repair'));

      final row = await DatabaseService.instance.database
          .customSelect(
            "SELECT service_category FROM service_records "
            "WHERE id = 'rec-xver'",
          )
          .getSingle();
      expect(row.read<String>('service_category'), 'repair');
    });
  });

  group('v181 peer round-trip across the series boundary (plan 2d)', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    SyncService buildService() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );

    /// Seeds a synced (non-pending) dive with no profile, mirroring
    /// [seedModernDive] in the v137 group above without the post-137 column
    /// edit this group has no use for.
    Future<Map<String, dynamic>> seedModernDive(String id) async {
      await DiveRepository().createDive(createTestDiveWithBottomTime(id: id));
      final row = await SyncDataSerializer().fetchRecord('dives', id);
      expect(row, isNotNull, reason: 'precondition');
      await SyncRepository().resetSyncState();
      return Map<String, dynamic>.from(row!);
    }

    /// Publishes [diveRow] alongside [legacyRows] as peer `peer-181`'s single
    /// changeset and pulls it through the real merge path, the way
    /// [pullPeerDive] does for the v137 group above. `SyncData.toJson` no
    /// longer carries the legacy `diveProfiles` key (it is inbound-only as of
    /// plan 2d task 2), so the payload's `data` section is assembled by hand
    /// from raw JSON and the checksum is recomputed over it, mirroring
    /// `buildPayloadJson`/`pullPeerPayload` in
    /// legacy_sample_entities_inbound_test.dart rather than going through a
    /// `SyncPayload` object (whose `toJson` would drop the key again).
    Future<void> pullPeerPayloadWithLegacy(
      Map<String, dynamic> diveRow,
      List<Map<String, dynamic>> legacyRows,
    ) async {
      const peerId = 'peer-181';
      final data = SyncData(dives: [diveRow]);
      final dataJson = {...data.toJson(), 'diveProfiles': legacyRows};
      final checksum = sha256
          .convert(utf8.encode(jsonEncode(dataJson)))
          .toString();
      final payloadJson = <String, dynamic>{
        'version': syncFormatVersion,
        'exportedAt': 9000,
        'deviceId': peerId,
        'lastSyncTimestamp': null,
        'checksum': checksum,
        'data': dataJson,
        'deletions': <String, dynamic>{},
        'uploadNonce': null,
        'epochId': null,
        'seq': 1,
        'baseSeq': null,
        'sinceHlc': null,
        'toHlc': null,
      };
      final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payloadJson)));
      final folder = await cloud.getOrCreateSyncFolder();
      await cloud.uploadFile(
        bytes,
        ChangesetLogLayout.changesetName(peerId, 1),
        folderId: folder,
      );
      final manifest = SyncManifest(
        deviceId: peerId,
        provider: cloud.providerId,
        headSeq: 1,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await cloud.uploadFile(
        manifest.toBytes(),
        ChangesetLogLayout.manifestName(peerId),
        folderId: folder,
      );
      final result = await buildService().performSync();
      // A per-row apply failure flips the whole run to error, so this
      // assertion covers recordsFailed too.
      expect(result.status, isNot(SyncResultStatus.error));
    }

    test('the floor is at least 183', () {
      // v210 raised it again; the v210 migration test owns the exact value.
      expect(
        AppDatabase.minimumCompatibleSchemaVersion,
        greaterThanOrEqualTo(183),
      );
    });

    test('an old peer that still sends dive_profiles rows produces a series '
        'here', () async {
      // seedModernDive('dive-old') as the v137 group does, then delete its
      // series locally so the dive looks like one the peer created:
      final diveRow = await seedModernDive('dive-old');
      await ProfileSeriesRepository().deleteForDive('dive-old');
      await SyncRepository().resetSyncState();
      final legacyRows = [
        {
          'id': 'r1',
          'diveId': 'dive-old',
          'timestamp': 0,
          'depth': 0.0,
          'isPrimary': true,
        },
        {
          'id': 'r2',
          'diveId': 'dive-old',
          'timestamp': 30,
          'depth': 9.0,
          'isPrimary': true,
        },
      ];
      await pullPeerPayloadWithLegacy(diveRow, legacyRows);
      final series = await ProfileSeriesRepository().getSeriesForDive(
        'dive-old',
      );
      expect(series.single.samples.map((s) => s.depth), [0.0, 9.0]);
    });

    test(
      'a series row pushed by a modern peer applies with LWW by hlc',
      () async {
        final diveRow = await seedModernDive('dive-new');
        final diveId = diveRow['id'] as String;
        final seriesId = await ProfileSeriesRepository().insertSeries(
          diveId: diveId,
          samples: const [
            ProfileSample(timestamp: 0, depth: 5.0),
            ProfileSample(timestamp: 60, depth: 10.0),
          ],
        );
        final row = (await SyncDataSerializer().fetchRecord(
          'diveProfileSeries',
          seriesId,
        ))!;
        await SyncRepository().resetSyncState();

        const codec = ProfileSeriesCodec();
        final encoded = codec.encode(const [
          ProfileSample(timestamp: 0, depth: 1.0),
          ProfileSample(timestamp: 45, depth: 30.0),
        ]);
        final summary = encoded.summary;
        final peerRow = Map<String, dynamic>.from(row)
          ..['samples'] = base64Encode(encoded.bytes)
          ..['codecVersion'] = encoded.codecVersion
          ..['sampleCount'] = summary.sampleCount
          ..['startTimestamp'] = summary.startTimestamp
          ..['endTimestamp'] = summary.endTimestamp
          ..['maxDepth'] = summary.maxDepth
          ..['firstDepth'] = summary.firstDepth
          ..['lastDepth'] = summary.lastDepth
          ..['hasDecoType'] = summary.hasDecoType
          ..['hasDecoStop'] = summary.hasDecoStop
          ..['hasPositiveCeiling'] = summary.hasPositiveCeiling
          ..['hlc'] = Hlc(
            Hlc.parse(row['hlc'] as String).physicalTime + 60000,
            0,
            'peer-182',
          ).toString()
          ..['updatedAt'] = (row['updatedAt'] as int) + 60000;

        final data = SyncData(diveProfileSeries: [peerRow]);
        final payload = SyncPayload(
          version: syncFormatVersion,
          exportedAt: 9000,
          deviceId: 'peer-182',
          checksum: sha256
              .convert(utf8.encode(jsonEncode(data.toJson())))
              .toString(),
          data: data,
          deletions: const {},
        );
        await seedPeerBaseFromPayload(cloud, 'peer-182', payload);
        final result = await buildService().performSync();
        expect(result.status, isNot(SyncResultStatus.error));

        final profile = await DiveRepository().getDiveProfile(diveId);
        expect(profile.map((p) => p.depth), [1.0, 30.0]);
      },
    );
  });

  group('pre-v213 peer editing a service clock baseline', () {
    // v213 added service_schedules.anchor_set_at: when the diver set the
    // baseline. A null set time keeps the pre-v213 rule (any record of the
    // kind outranks the baseline). An older peer republishes a schedule
    // WITHOUT the key, and the #474 overlay refills omitted keys from the
    // local row, so without care a baseline the old peer set would inherit
    // this device's set time for a DIFFERENT date.
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    /// A regulator whose service clock carries a stamped baseline, returned
    /// as the full exported schedule row.
    Future<Map<String, dynamic>> seedStampedBaseline() async {
      final reg = await EquipmentRepository().createEquipment(
        const EquipmentItem(id: '', name: 'Reg', type: EquipmentType.regulator),
      );
      final repo = ServiceScheduleRepository();
      final schedule = (await repo.getSchedulesForEquipment(
        reg.id,
      )).firstWhere((s) => s.serviceKindId == 'regulator-service');
      await repo.updateSchedule(
        schedule.withBaseline(DateTime(2025, 6, 1), now: DateTime(2026, 9)),
      );
      final row = await SyncDataSerializer().fetchRecord(
        'serviceSchedules',
        schedule.id,
      );
      expect(row!['anchorSetAt'], isNotNull, reason: 'precondition');
      expect(row['hlc'], isNotNull, reason: 'precondition: row is clocked');
      await SyncRepository().resetSyncState();
      return Map<String, dynamic>.from(row);
    }

    /// [row] as a pre-v213 peer republishes it, edited by [edit], with a
    /// strictly newer clock so it wins last-writer-wins.
    Future<Map<String, dynamic>> pullPeerEdit(
      Map<String, dynamic> row,
      void Function(Map<String, dynamic>) edit,
    ) async {
      final peerRow = Map<String, dynamic>.from(row)..remove('anchorSetAt');
      edit(peerRow);
      peerRow['hlc'] = Hlc(
        Hlc.parse(row['hlc'] as String).physicalTime + 60000,
        0,
        'peer-212',
      ).toString();
      peerRow['updatedAt'] = (row['updatedAt'] as int) + 60000;

      final data = SyncData(serviceSchedules: [peerRow]);
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-212',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, 'peer-212', payload);
      final result = await SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      ).performSync();
      expect(result.status, isNot(SyncResultStatus.error));
      final after = await SyncDataSerializer().fetchRecord(
        'serviceSchedules',
        row['id'] as String,
      );
      return after!;
    }

    test(
      'an old peer that moves the baseline leaves it without a set time',
      () async {
        final row = await seedStampedBaseline();
        final moved = DateTime(2024, 1, 1).millisecondsSinceEpoch;

        final after = await pullPeerEdit(row, (r) => r['anchorDate'] = moved);

        expect(after['anchorDate'], moved);
        expect(
          after['anchorSetAt'],
          isNull,
          reason:
              'the old peer set this baseline under the pre-v213 rule; '
              'keeping our set time would dress it in the new one',
        );
      },
    );

    test(
      'an old peer that clears the baseline clears the set time too',
      () async {
        final row = await seedStampedBaseline();

        final after = await pullPeerEdit(row, (r) => r['anchorDate'] = null);

        expect(after['anchorDate'], isNull);
        expect(after['anchorSetAt'], isNull);
      },
    );

    test(
      'an old-peer edit that leaves the baseline alone keeps its set time',
      () async {
        final row = await seedStampedBaseline();

        final after = await pullPeerEdit(row, (r) => r['intervalDays'] = 400);

        expect(after['intervalDays'], 400);
        expect(after['anchorDate'], row['anchorDate']);
        expect(after['anchorSetAt'], row['anchorSetAt']);
      },
    );
  });

  group('pre-v240 peer and scoped event tombstones', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    test('the floor holds readers that cannot apply a scope', () {
      expect(
        AppDatabase.minimumCompatibleSchemaVersion,
        greaterThanOrEqualTo(240),
      );
    });

    test('an older peer cannot bring scope-deleted events back', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
      );
      final db = DatabaseService.instance.database;
      await db.customStatement(
        'INSERT INTO dive_profile_events '
        '(id, dive_id, timestamp, event_type, created_at) '
        "VALUES ('e-old', 'd1', 60, 'bookmark', 1000)",
      );
      final row = (await SyncDataSerializer().fetchRecord(
        'diveProfileEvents',
        'e-old',
      ))!;
      // A pre-v210 writer's shape: it has no event clock at all.
      final oldPeerRow = Map<String, dynamic>.from(row)..remove('hlc');

      // This device replaced the dive's events: one scope tombstone.
      await db.customStatement("DELETE FROM dive_profile_events");
      await SyncRepository().logScopedDeletion(
        const EventScopeTombstone(diveId: 'd1'),
      );
      await SyncRepository().clearAllSyncRecords();

      final later = DateTime.now()
          .add(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      final data = SyncData(
        diveProfileEvents: [
          oldPeerRow,
          {...oldPeerRow, 'id': 'e-after', 'createdAt': later},
        ],
      );
      await seedPeerBaseFromPayload(
        cloud,
        'peer-old',
        SyncPayload(
          version: syncFormatVersion,
          exportedAt: later,
          deviceId: 'peer-old',
          checksum: sha256
              .convert(utf8.encode(jsonEncode(data.toJson())))
              .toString(),
          data: data,
          deletions: const {},
        ),
      );
      final result = await SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      ).performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final ids = (await db.select(db.diveProfileEvents).get()).map(
        (e) => e.id,
      );
      expect(ids, ['e-after']);
    });
  });

  // The floor moved 280 -> 297 -> 298 -> 299 -> 300 by checklist sections
  // (#3360): each rung drops a synced `category`/`section` column in
  // favour of a `sectionId` reference. Peers below each floor are held
  // (changeset_reader.dart), but their own payloads -- genuinely missing
  // the `sectionId` key, never carrying it as an explicit null -- still
  // arrive here. The #474 overlay (see the file header) refills the
  // omitted key from the local row before merging, the same mechanism
  // the v137 group above proves for dives.visibilityMeters. One test per
  // table group locks that in; see docs/design/plans/2026-10-18-checklist-
  // sections-plan.md's migration-safety section for the full reasoning.

  group('pre-v297 peer editing a trip checklist item (checklist sections)', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    test('the floor is at least 336', () {
      // v336 raised it again for issue #3356 (trip_id -> checklist_id on
      // this same table family); migration_v336_trip_checklists_test.dart
      // owns the exact value.
      expect(
        AppDatabase.minimumCompatibleSchemaVersion,
        greaterThanOrEqualTo(336),
      );
    });

    SyncService buildService() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );

    test('an old-peer edit applies AND the sectionId survives', () async {
      final trip = await TripRepository().createTrip(
        Trip(
          id: '',
          name: 'Red Sea',
          startDate: DateTime(2026, 9, 10),
          endDate: DateTime(2026, 9, 17),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      final repository = TripChecklistRepository();
      final checklist = await TripChecklistsRepository().createChecklist(
        tripId: trip.id,
        name: 'Checklist',
      );
      final section = await repository.createSection(
        checklistId: checklist.id,
        title: 'Gear',
      );
      final created = await repository.createItem(
        trip_checklist.TripChecklistItem(
          id: '',
          checklistId: checklist.id,
          title: 'Mask',
          sectionId: section.id,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      final row = (await SyncDataSerializer().fetchRecord(
        'tripChecklistItems',
        created.id,
      ))!;
      expect(row['sectionId'], section.id, reason: 'precondition');
      await SyncRepository().resetSyncState();

      // A pre-293 peer's republished shape: the key is absent, not null.
      final peerRow = Map<String, dynamic>.from(row)
        ..remove('sectionId')
        ..['title'] = 'Renamed on old device'
        ..['hlc'] = Hlc(
          Hlc.parse(row['hlc'] as String).physicalTime + 60000,
          0,
          'peer-pre297',
        ).toString()
        ..['updatedAt'] = (row['updatedAt'] as int) + 60000;

      final data = SyncData(tripChecklistItems: [peerRow]);
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-pre297',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, 'peer-pre297', payload);
      final result = await buildService().performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final after = await SyncDataSerializer().fetchRecord(
        'tripChecklistItems',
        created.id,
      );
      expect(after!['title'], 'Renamed on old device');
      expect(
        after['sectionId'],
        section.id,
        reason: 'THE HAZARD: the column the old peer never knew must survive',
      );
    });
  });

  group('pre-v336 peer publishing checklist rows (multiple checklists)', () {
    late FakeCloudStorageProvider cloud;
    late Trip trip;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
      trip = await TripRepository().createTrip(
        Trip(
          id: '',
          name: 'Red Sea',
          startDate: DateTime(2026, 9, 10),
          endDate: DateTime(2026, 9, 17),
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      await SyncRepository().resetSyncState();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      // The pulls advance the process-wide clock past a peer's, a minute
      // ahead; left there, a later file's writes stamp clocks later than its
      // own deletes (issue #2500).
      SyncClock.instance.reset();
    });

    SyncService buildService() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );

    /// A row as a build below v336 publishes it: `tripId`, no `checklistId`.
    Map<String, dynamic> peerItem(String id) => {
      'id': id,
      'tripId': trip.id,
      'title': 'Mask',
      'notes': '',
      'isDone': false,
      'sortOrder': 0,
      'createdAt': 1000,
      'updatedAt': 2000,
      'hlc': Hlc(
        DateTime.now().millisecondsSinceEpoch + 60000,
        0,
        'peer-old',
      ).toString(),
    };

    Future<void> publish(SyncData data, {String peer = 'peer-old'}) async {
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: peer,
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, peer, payload);
    }

    test('an item new here lands in the trip default checklist', () async {
      await publish(SyncData(tripChecklistItems: [peerItem('i1')]));

      final result = await buildService().performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final after = await SyncDataSerializer().fetchRecord(
        'tripChecklistItems',
        'i1',
      );
      expect(after, isNotNull);
      expect(after!['checklistId'], defaultTripChecklistId(trip.id));
      final checklists = await TripChecklistsRepository().getChecklistsForTrip(
        trip.id,
      );
      expect(checklists.single.id, defaultTripChecklistId(trip.id));
      expect(checklists.single.name, kDefaultTripChecklistName);
    });

    test('a section new here lands in the same checklist', () async {
      await publish(
        SyncData(
          tripChecklistSections: [
            {
              'id': 's1',
              'tripId': trip.id,
              'title': 'Gear',
              'sortOrder': 0,
              'createdAt': 1000,
              'updatedAt': 2000,
            },
          ],
        ),
      );

      final result = await buildService().performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final after = await SyncDataSerializer().fetchRecord(
        'tripChecklistSections',
        's1',
      );
      expect(after!['checklistId'], defaultTripChecklistId(trip.id));
    });

    test('an edit keeps the checklist the item already sits in', () async {
      final checklist = await TripChecklistsRepository().createChecklist(
        tripId: trip.id,
        name: 'Dive equipment',
      );
      final created = await TripChecklistRepository().createItem(
        trip_checklist.TripChecklistItem(
          id: '',
          checklistId: checklist.id,
          title: 'Mask',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );
      final row = (await SyncDataSerializer().fetchRecord(
        'tripChecklistItems',
        created.id,
      ))!;
      await SyncRepository().resetSyncState();

      // The same row as the old build republishes it.
      final peerRow = Map<String, dynamic>.from(row)
        ..remove('checklistId')
        ..['tripId'] = trip.id
        ..['title'] = 'Renamed'
        ..['hlc'] = Hlc(
          Hlc.parse(row['hlc'] as String).physicalTime + 60000,
          0,
          'peer-old',
        ).toString()
        ..['updatedAt'] = (row['updatedAt'] as int) + 60000;
      await publish(SyncData(tripChecklistItems: [peerRow]));
      final result = await buildService().performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final after = await SyncDataSerializer().fetchRecord(
        'tripChecklistItems',
        created.id,
      );
      expect(after!['title'], 'Renamed');
      expect(after['checklistId'], checklist.id);
    });

    test('a default checklist deleted here does not come back', () async {
      await publish(SyncData(tripChecklistItems: [peerItem('i1')]));
      await buildService().performSync();
      final repository = TripChecklistsRepository();
      expect(await repository.getChecklistsForTrip(trip.id), hasLength(1));
      await repository.deleteChecklist(defaultTripChecklistId(trip.id));

      await publish(
        SyncData(tripChecklistItems: [peerItem('i2')]),
        peer: 'peer-old-2',
      );
      final result = await buildService().performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      expect(await repository.getChecklistsForTrip(trip.id), isEmpty);
      expect(
        await SyncDataSerializer().fetchRecord('tripChecklistItems', 'i2'),
        isNull,
      );
    });
  });

  group(
    'pre-v298 peer editing a checklist template item (checklist sections)',
    () {
      late FakeCloudStorageProvider cloud;

      setUp(() async {
        await setUpTestDatabase();
        cloud = FakeCloudStorageProvider();
      });

      tearDown(() {
        DatabaseService.instance.resetForTesting();
        // The pulls advance the process-wide clock past a peer's, a minute
        // ahead; left there, a later file's writes stamp clocks later than its
        // own deletes (issue #2500).
        SyncClock.instance.reset();
      });

      SyncService buildService() => SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );

      test('an old-peer edit applies AND the sectionId survives', () async {
        final repository = ChecklistTemplateRepository();
        final template = await repository.createTemplate(
          checklist_template.ChecklistTemplate(
            id: '',
            name: 'Prep',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        final section = await repository.createSection(
          templateId: template.id,
          title: 'Bookings',
        );
        await repository.saveItems(template.id, [
          checklist_template.ChecklistTemplateItem(
            id: '',
            templateId: template.id,
            title: 'Book flights',
            sectionId: section.id,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ]);
        final created = (await repository.getItemsForTemplate(
          template.id,
        )).single;
        final row = (await SyncDataSerializer().fetchRecord(
          'checklistTemplateItems',
          created.id,
        ))!;
        expect(row['sectionId'], section.id, reason: 'precondition');
        await SyncRepository().resetSyncState();

        final peerRow = Map<String, dynamic>.from(row)
          ..remove('sectionId')
          ..['title'] = 'Renamed on old device'
          ..['hlc'] = Hlc(
            Hlc.parse(row['hlc'] as String).physicalTime + 60000,
            0,
            'peer-pre298',
          ).toString()
          ..['updatedAt'] = (row['updatedAt'] as int) + 60000;

        final data = SyncData(checklistTemplateItems: [peerRow]);
        final payload = SyncPayload(
          version: syncFormatVersion,
          exportedAt: 9000,
          deviceId: 'peer-pre298',
          checksum: sha256
              .convert(utf8.encode(jsonEncode(data.toJson())))
              .toString(),
          data: data,
          deletions: const {},
        );
        await seedPeerBaseFromPayload(cloud, 'peer-pre298', payload);
        final result = await buildService().performSync();
        expect(result.status, isNot(SyncResultStatus.error));

        final after = await SyncDataSerializer().fetchRecord(
          'checklistTemplateItems',
          created.id,
        );
        expect(after!['title'], 'Renamed on old device');
        expect(after['sectionId'], section.id);
      });
    },
  );

  group(
    'pre-v299 peer editing a pre-dive template item (checklist sections)',
    () {
      late FakeCloudStorageProvider cloud;

      setUp(() async {
        await setUpTestDatabase();
        cloud = FakeCloudStorageProvider();
      });

      tearDown(() {
        DatabaseService.instance.resetForTesting();
        // The pulls advance the process-wide clock past a peer's, a minute
        // ahead; left there, a later file's writes stamp clocks later than its
        // own deletes (issue #2500).
        SyncClock.instance.reset();
      });

      SyncService buildService() => SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );

      test('an old-peer edit applies AND the sectionId survives', () async {
        final repository = PreDiveTemplateRepository();
        final template = await repository.createTemplate(
          pre_dive_template.PreDiveChecklistTemplate(
            id: '',
            name: 'Custom',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        final section = await repository.createSection(
          templateId: template.id,
          title: 'Assembly',
        );
        await repository.saveItems(template.id, [
          pre_dive_template.PreDiveChecklistTemplateItem(
            id: '',
            templateId: template.id,
            title: 'Scrubber packed',
            sectionId: section.id,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ]);
        final created = (await repository.getItemsForTemplate(
          template.id,
        )).single;
        final row = (await SyncDataSerializer().fetchRecord(
          'preDiveChecklistTemplateItems',
          created.id,
        ))!;
        expect(row['sectionId'], section.id, reason: 'precondition');
        await SyncRepository().resetSyncState();

        final peerRow = Map<String, dynamic>.from(row)
          ..remove('sectionId')
          ..['title'] = 'Renamed on old device'
          ..['hlc'] = Hlc(
            Hlc.parse(row['hlc'] as String).physicalTime + 60000,
            0,
            'peer-pre299',
          ).toString()
          ..['updatedAt'] = (row['updatedAt'] as int) + 60000;

        final data = SyncData(preDiveChecklistTemplateItems: [peerRow]);
        final payload = SyncPayload(
          version: syncFormatVersion,
          exportedAt: 9000,
          deviceId: 'peer-pre299',
          checksum: sha256
              .convert(utf8.encode(jsonEncode(data.toJson())))
              .toString(),
          data: data,
          deletions: const {},
        );
        await seedPeerBaseFromPayload(cloud, 'peer-pre299', payload);
        final result = await buildService().performSync();
        expect(result.status, isNot(SyncResultStatus.error));

        final after = await SyncDataSerializer().fetchRecord(
          'preDiveChecklistTemplateItems',
          created.id,
        );
        expect(after!['title'], 'Renamed on old device');
        expect(after['sectionId'], section.id);
      });
    },
  );

  group(
    'pre-v300 peer editing a pre-dive session item (checklist sections)',
    () {
      late FakeCloudStorageProvider cloud;

      setUp(() async {
        await setUpTestDatabase();
        cloud = FakeCloudStorageProvider();
      });

      tearDown(() {
        DatabaseService.instance.resetForTesting();
        // The pulls advance the process-wide clock past a peer's, a minute
        // ahead; left there, a later file's writes stamp clocks later than its
        // own deletes (issue #2500).
        SyncClock.instance.reset();
      });

      SyncService buildService() => SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );

      test('an old-peer edit applies AND the sectionId survives', () async {
        final templateRepository = PreDiveTemplateRepository();
        final template = await templateRepository.createTemplate(
          pre_dive_template.PreDiveChecklistTemplate(
            id: '',
            name: 'Custom',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        final sessionRepository = PreDiveSessionRepository();
        // startSession mints a fresh id for a section whose id arrives
        // blank (same as it does for items), so an item referencing a
        // section by id must be given that section's REAL id upfront, the
        // same way SessionItemComposer pre-generates both before calling
        // startSession in production -- not the blank placeholder.
        const sectionId = 'section-1';
        final section = pre_dive_session.PreDiveSessionSection(
          id: sectionId,
          sessionId: '',
          title: 'Assembly',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        final session = await sessionRepository.startSession(
          template: template,
          sections: [section],
          items: [
            pre_dive_session.PreDiveSessionItem(
              id: '',
              sessionId: '',
              title: 'Scrubber packed',
              sectionId: sectionId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ),
          ],
        );
        final sections = await sessionRepository.getSectionsForSession(
          session.id,
        );
        final created = (await sessionRepository.getItemsForSession(
          session.id,
        )).single;
        final row = (await SyncDataSerializer().fetchRecord(
          'preDiveSessionItems',
          created.id,
        ))!;
        expect(row['sectionId'], sections.single.id, reason: 'precondition');
        await SyncRepository().resetSyncState();

        final peerRow = Map<String, dynamic>.from(row)
          ..remove('sectionId')
          ..['note'] = 'Edited on old device'
          ..['hlc'] = Hlc(
            Hlc.parse(row['hlc'] as String).physicalTime + 60000,
            0,
            'peer-pre300',
          ).toString()
          ..['updatedAt'] = (row['updatedAt'] as int) + 60000;

        final data = SyncData(preDiveSessionItems: [peerRow]);
        final payload = SyncPayload(
          version: syncFormatVersion,
          exportedAt: 9000,
          deviceId: 'peer-pre300',
          checksum: sha256
              .convert(utf8.encode(jsonEncode(data.toJson())))
              .toString(),
          data: data,
          deletions: const {},
        );
        await seedPeerBaseFromPayload(cloud, 'peer-pre300', payload);
        final result = await buildService().performSync();
        expect(result.status, isNot(SyncResultStatus.error));

        final after = await SyncDataSerializer().fetchRecord(
          'preDiveSessionItems',
          created.id,
        );
        expect(after!['note'], 'Edited on old device');
        expect(after['sectionId'], sections.single.id);
      });

      // v480 (issue #6075): the same peer knows neither re-check time.
      Future<pre_dive_session.PreDiveSessionItem> afterPeerEdit(
        Map<String, dynamic> Function(Map<String, dynamic> row) edit,
      ) async {
        final template = await PreDiveTemplateRepository().createTemplate(
          pre_dive_template.PreDiveChecklistTemplate(
            id: '',
            name: 'Custom',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        );
        final repository = PreDiveSessionRepository();
        final session = await repository.startSession(
          template: template,
          items: [
            pre_dive_session.PreDiveSessionItem(
              id: '',
              sessionId: '',
              title: 'Loop assembled',
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
            ),
          ],
        );
        final id = (await repository.getItemsForSession(session.id)).single.id;
        Future<void> tick() => repository.updateItemState(
          sessionId: session.id,
          itemId: id,
          state: pre_dive_session.PreDiveItemState.done,
        );
        await tick();
        Future<DateTime> ticked() async => (await repository.getItemsForSession(
          session.id,
        )).single.completedAt!;
        await repository.recordRecheckFailed(
          sessionId: session.id,
          itemId: id,
          tickedAt: await ticked(),
        );
        await tick();
        await repository.recordReconfirmed(
          sessionId: session.id,
          itemId: id,
          tickedAt: await ticked(),
        );
        final row = (await SyncDataSerializer().fetchRecord(
          'preDiveSessionItems',
          id,
        ))!;
        expect(row['reconfirmedAt'], isNotNull, reason: 'precondition');
        expect(row['recheckFailedAt'], isNotNull, reason: 'precondition');
        await SyncRepository().resetSyncState();

        final peerRow = edit(Map<String, dynamic>.from(row))
          ..remove('reconfirmedAt')
          ..remove('recheckFailedAt')
          ..['hlc'] = Hlc(
            Hlc.parse(row['hlc'] as String).physicalTime + 60000,
            0,
            'peer-pre480',
          ).toString()
          ..['updatedAt'] = (row['updatedAt'] as int) + 60000;
        final data = SyncData(preDiveSessionItems: [peerRow]);
        await seedPeerBaseFromPayload(
          cloud,
          'peer-pre480',
          SyncPayload(
            version: syncFormatVersion,
            exportedAt: 9000,
            deviceId: 'peer-pre480',
            checksum: sha256
                .convert(utf8.encode(jsonEncode(data.toJson())))
                .toString(),
            data: data,
            deletions: const {},
          ),
        );
        final result = await buildService().performSync();
        expect(result.status, isNot(SyncResultStatus.error));
        return (await repository.getItemsForSession(session.id)).single;
      }

      test('a note edited there keeps both local re-check times', () async {
        final item = await afterPeerEdit(
          (row) => row..['note'] = 'Edited on old device',
        );
        expect(item.note, 'Edited on old device');
        expect(item.validReconfirmedAt, isNotNull);
        expect(item.recheckFailedAt, isNotNull);
      });

      test('a step re-ticked there no longer counts as re-confirmed', () async {
        final item = await afterPeerEdit(
          (row) => row..['completedAt'] = (row['reconfirmedAt'] as int) + 30000,
        );
        expect(item.reconfirmedAt, isNotNull, reason: 'the peer cannot clear');
        expect(item.validReconfirmedAt, isNull);
        expect(item.recheckFailedAt, isNotNull);
      });
    },
  );

  group('v442 peer round-trip of an animal group (#5692)', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      SyncClock.instance.reset();
    });

    test('an old peer that renames a group leaves it a group', () async {
      final group = await SpeciesRepository().createSpecies(
        commonName: 'Lobster',
        category: SpeciesCategory.invertebrate,
        isGroup: true,
      );
      final row = await SyncDataSerializer().fetchRecord('species', group.id);
      expect(row!['isGroup'], isTrue, reason: 'precondition');
      await SyncRepository().resetSyncState();

      final peerRow = Map<String, dynamic>.from(row)
        ..remove('isGroup')
        ..['commonName'] = 'Lobsters'
        ..['hlc'] = Hlc(
          Hlc.parse(row['hlc'] as String).physicalTime + 60000,
          0,
          'peer-442',
        ).toString();
      final data = SyncData(species: [peerRow]);
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-442',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, 'peer-442', payload);
      final result = await SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      ).performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final after = await SyncDataSerializer().fetchRecord('species', group.id);
      expect(after!['commonName'], 'Lobsters');
      expect(after['isGroup'], isTrue);
    });
  });

  group('v540 peer round-trip of a numbered dive center (#5661)', () {
    late FakeCloudStorageProvider cloud;

    setUp(() async {
      await setUpTestDatabase();
      cloud = FakeCloudStorageProvider();
    });

    tearDown(() {
      DatabaseService.instance.resetForTesting();
      SyncClock.instance.reset();
    });

    test('an old peer that edits a center leaves its numbers and its '
        'WhatsApp number', () async {
      final center = await DiveCenterRepository().createDiveCenter(
        DiveCenter(
          id: '',
          name: 'Reef Divers',
          affiliations: const ['SSI'],
          affiliationNumbers: const {'SSI': '810100'},
          whatsapp: '+599 717 9000',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      final row = await SyncDataSerializer().fetchRecord(
        'diveCenters',
        center.id,
      );
      expect(row!['affiliationNumbers'], isNotNull, reason: 'precondition');
      expect(row['whatsapp'], isNotNull, reason: 'precondition');
      await SyncRepository().resetSyncState();

      final peerRow = Map<String, dynamic>.from(row)
        ..remove('affiliationNumbers')
        ..remove('whatsapp')
        ..['phone'] = '+599 717 2500'
        ..['hlc'] = Hlc(
          Hlc.parse(row['hlc'] as String).physicalTime + 60000,
          0,
          'peer-540',
        ).toString();
      final data = SyncData(diveCenters: [peerRow]);
      final payload = SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-540',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      );
      await seedPeerBaseFromPayload(cloud, 'peer-540', payload);
      final result = await SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      ).performSync();
      expect(result.status, isNot(SyncResultStatus.error));

      final after = await DiveCenterRepository().getDiveCenterById(center.id);
      expect(after!.phone, '+599 717 2500');
      expect(after.affiliationNumbers, {'SSI': '810100'});
      expect(after.whatsapp, '+599 717 9000');
    });
  });
}
