import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/settings/data/repositories/dive_incidents_shown_store.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../helpers/test_database.dart';

/// The default list with Near-misses switched to [shown].
List<DiveDetailSectionConfig> _sections({required bool shown}) => [
  for (final s in DiveDetailSectionConfig.defaultSections)
    s.id == DiveDetailSectionId.incidents ? s.copyWith(visible: shown) : s,
];

/// The key that keeps each diver's Near-misses choice (see
/// [DiveIncidentsShownStore]) is one row for every diver, so a sync keeps one
/// device's copy of it. What a sync brings in has to be put back in step with
/// the divers' own section lists.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    SyncClock.instance.reset();
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    final repository = DiverSettingsRepository();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in ['d1', 'd2']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: 'Diver $id',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final previous = await repository.createSettingsForDiver(id);
      await repository.updateSettingsForDiver(
        id,
        previous.copyWith(diveDetailSections: _sections(shown: true)),
        previous: previous,
      );
    }
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  SyncService buildService() =>
      SyncService(syncRepository: SyncRepository(), serializer: serializer);

  /// A peer's change, newer than anything here.
  Map<String, dynamic> fromPeer(Map<String, dynamic> row) {
    final updatedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    return {
      ...row,
      'updatedAt': updatedAt,
      'hlc': Hlc(updatedAt, 0, 'peer-dev').toString(),
    };
  }

  SyncPayload payloadOf(SyncData data) => SyncPayload(
    version: syncFormatVersion,
    exportedAt: 9000,
    deviceId: 'peer-dev',
    checksum: sha256.convert(utf8.encode(jsonEncode(data.toJson()))).toString(),
    data: data,
    deletions: const {},
  );

  test('a synced copy of the key that lost a diver is put right', () async {
    final key = (await serializer.fetchRecord(
      'settings',
      DiveIncidentsShownStore.settingKey,
    ))!;
    // A peer that turned on only d2 before syncing, and whose copy wins.
    final payload = payloadOf(
      SyncData(
        settings: [
          fromPeer({
            ...key,
            'value': jsonEncode(['d2']),
          }),
        ],
      ),
    );

    await buildService().debugApplyPayload(payload);

    expect(await DiveIncidentsShownStore().read(), {'d1', 'd2'});
  });

  test("keeping a peer's settings in a conflict updates the key", () async {
    final rowId = (await (db.select(
      db.diverSettings,
    )..where((t) => t.diverId.equals('d1'))).getSingle()).id;
    final local = (await serializer.fetchRecord('diverSettings', rowId))!;
    // The peer had switched Near-misses off for d1.
    await SyncRepository().markRecordConflict(
      entityType: 'diverSettings',
      recordId: rowId,
      conflictDataJson: jsonEncode(
        fromPeer({
          ...local,
          'diveDetailSections': DiveDetailSectionConfig.sectionsToJson(
            _sections(shown: false),
          ),
        }),
      ),
      localUpdatedAt: 1000,
    );

    await buildService().resolveConflict(
      'diverSettings',
      rowId,
      ConflictResolution.keepRemote,
    );

    expect(await DiveIncidentsShownStore().read(), {'d2'});
  });
}
