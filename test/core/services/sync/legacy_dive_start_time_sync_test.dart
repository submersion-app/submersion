import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// Issue #5702. A peer below v443 fills a planned dive without moving its
/// start to the computer's, and the v443 repair stamps nothing, so a sync
/// store keeps that shape. A device past the rung never runs it again, and a
/// new device never ran it at all, so applying such a row has to repair it.
void main() {
  // The wall clock as UTC milliseconds: planned for 09:01, dived at 08:38.
  final planned = DateTime.utc(2026, 12, 13, 9, 1).millisecondsSinceEpoch;
  final dived = DateTime.utc(2026, 12, 13, 8, 38).millisecondsSinceEpoch;

  late SyncDataSerializer serializer;

  setUp(() async {
    SyncClock.instance.reset();
    await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  SyncService buildService() =>
      SyncService(syncRepository: SyncRepository(), serializer: serializer);

  /// A filled plan as a peer below v443 publishes it, its guess left as the
  /// start.
  Future<SyncPayload> legacyPeerPayload() async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'template', diveNumber: 1),
    );
    final template = (await serializer.fetchRecord('dives', 'template'))!;
    final updatedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    final data = SyncData(
      dives: [
        {
          ...template,
          'id': 'peer-dive',
          'diveDateTime': planned,
          'entryTime': dived,
          'isPlanned': false,
          'isDraft': false,
          'updatedAt': updatedAt,
          'hlc': Hlc(updatedAt, 0, 'peer-dev').toString(),
        },
      ],
    );
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: 9000,
      deviceId: 'peer-dev',
      checksum: sha256
          .convert(utf8.encode(jsonEncode(data.toJson())))
          .toString(),
      data: data,
      deletions: const {},
    );
  }

  Future<void> expectRepaired() async {
    final row = (await serializer.fetchRecord('dives', 'peer-dive'))!;
    expect(row['diveDateTime'], dived);
    expect(row['entryTime'], dived);
    // The diver changed nothing, so the change log holds no edit of the
    // start to undo.
    final logged = await DatabaseService.instance.database
        .customSelect(
          'SELECT COUNT(*) AS n FROM change_log_fields f '
          'JOIN change_log_events e ON e.id = f.event_id '
          "WHERE e.record_id = 'peer-dive' AND e.action = 'U' "
          "AND f.column_name = 'dive_date_time'",
        )
        .getSingle();
    expect(logged.read<int>('n'), 0);
  }

  test('a payload applied from an older peer is repaired', () async {
    final payload = await legacyPeerPayload();

    await buildService().debugApplyPayload(payload);

    await expectRepaired();
  });

  test('a base file applied from an older peer is repaired', () async {
    final payload = await legacyPeerPayload();
    final dir = await Directory.systemTemp.createTemp('legacy_dive_start');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    await expectRepaired();
  });

  // A device with no dives of its own adopts the base under a suppression,
  // inside which the repair silences its own writes: ending the adoption's
  // suppression there would log the rest of the library.
  test('a library adopted from an older peer is repaired', () async {
    final payload = await legacyPeerPayload();
    final db = DatabaseService.instance.database;
    // Only the payload's template: with it gone this device has no library.
    await db.customStatement("DELETE FROM dives WHERE id = 'template'");
    final dir = await Directory.systemTemp.createTemp('legacy_dive_start');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    await expectRepaired();
    // Adopted under the suppression, whose summary is its only entry.
    final adopted = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM change_log_operations WHERE label = ?',
          variables: [const Variable<String>(ChangeLogLabels.libraryAdopted)],
        )
        .getSingle();
    expect(adopted.read<int>('n'), 1);
    final logged = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM change_log_events '
          "WHERE record_id = 'peer-dive'",
        )
        .getSingle();
    expect(logged.read<int>('n'), 0);
    final context = await db
        .customSelect(
          'SELECT suppressed_until FROM change_log_context WHERE id = 1',
        )
        .getSingle();
    expect(context.read<int?>('suppressed_until'), isNull);
  });
}
