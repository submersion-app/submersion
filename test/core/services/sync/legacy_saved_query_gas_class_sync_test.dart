import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// Issue #5510. The v429 rung publishes each search it rewrites as an edit:
/// it clears the row's stamp, and the next sync's backfill stamps and sends
/// it. Nothing rewrites a row as it arrives, so a search a diver saves after
/// v429 with the same shape (`tanks[o2 <= 21]`, on purpose) reads the same on
/// every device.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  final chipShape = ScopedNode(
    FieldPath(['tanks']),
    ConditionNode(FieldPath(['o2']), QueryOp.lte, const NumberValue(21, null)),
  );

  setUp(() async {
    SyncClock.instance.reset();
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  test('a search that arrives keeps the shape it was saved with', () async {
    final updatedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    final data = SyncData(
      savedQueries: [
        {
          'id': 'peer-query',
          'diverId': null,
          'subject': 'dives',
          'name': 'Any air cylinder',
          'queryJson': jsonEncode(queryNodeToJson(chipShape)),
          'sortOrder': 0,
          'createdAt': updatedAt,
          'updatedAt': updatedAt,
          'hlc': Hlc(updatedAt, 0, 'peer-dev').toString(),
        },
      ],
    );
    await SyncService(
      syncRepository: SyncRepository(),
      serializer: serializer,
    ).debugApplyPayload(
      SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-dev',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      ),
    );

    final row = (await serializer.fetchRecord('savedQueries', 'peer-query'))!;
    expect(row['queryJson'], jsonEncode(queryNodeToJson(chipShape)));
  });

  test('the backfill stamps and publishes a rewritten search', () async {
    await db.customStatement(
      'INSERT INTO saved_queries (id, subject, name, query_json, sort_order, '
      "created_at, updated_at, hlc) VALUES ('q1', 'dives', 'Nitrox', "
      "'{}', 0, 1000, 2000, NULL)",
    );

    await SyncRepository().backfillMissingHlc();

    final stamped = await db
        .customSelect("SELECT hlc FROM saved_queries WHERE id = 'q1'")
        .getSingle();
    expect(stamped.read<String?>('hlc'), isNotNull);
    final pending = await (db.select(
      db.syncRecords,
    )..where((t) => t.entityType.equals('savedQueries'))).get();
    expect(pending.map((r) => r.recordId), contains('q1'));
  });
}
