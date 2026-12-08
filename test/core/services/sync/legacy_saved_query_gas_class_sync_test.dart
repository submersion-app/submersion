import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/query/domain/query_json.dart';
import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_saved_query_gas_class.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// Issue #5510. The v429 rung stamps nothing, so a sync store keeps a saved
/// search the old gas chips made, and a peer below v429 still saves one. A
/// device past the rung never runs it again and a new device never ran it,
/// so applying such a row rewrites it.
void main() {
  late SyncDataSerializer serializer;

  final chip = ScopedNode(
    FieldPath(['tanks']),
    ConditionNode(FieldPath(['o2']), QueryOp.lte, const NumberValue(21, null)),
  );
  final trimix = ConditionNode(
    FieldPath(['gas']),
    QueryOp.eq,
    const EnumValue('trimix'),
  );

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

  Map<String, dynamic> legacyRow() {
    final updatedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    return {
      'id': 'peer-query',
      'diverId': null,
      'subject': 'dives',
      'name': 'Trimix dives',
      'queryJson': jsonEncode(queryNodeToJson(chip)),
      'sortOrder': 0,
      'createdAt': updatedAt,
      'updatedAt': updatedAt,
      'hlc': Hlc(updatedAt, 0, 'peer-dev').toString(),
    };
  }

  SyncPayload legacyPeerPayload() {
    final data = SyncData(savedQueries: [legacyRow()]);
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

  Future<void> expectRewritten() async {
    final row = (await serializer.fetchRecord('savedQueries', 'peer-query'))!;
    expect(
      queryNodeFromJson(
        (jsonDecode(row['queryJson'] as String) as Map).cast<String, Object?>(),
      ),
      trimix,
    );
  }

  test('a payload applied from an older peer is rewritten', () async {
    await buildService().debugApplyPayload(legacyPeerPayload());

    await expectRewritten();
  });

  test('a base file applied from an older peer is rewritten', () async {
    final dir = await Directory.systemTemp.createTemp('legacy_saved_query');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(
      utf8.encode(jsonEncode(legacyPeerPayload().toJson())),
    );

    await buildService().debugApplyBaseFile(file.path);

    await expectRewritten();
  });

  test('a stored conflict shows the remote side rewritten', () {
    final row = withSavedQueryGasClass('savedQueries', legacyRow());
    expect(
      queryNodeFromJson(
        (jsonDecode(row['queryJson'] as String) as Map).cast<String, Object?>(),
      ),
      trimix,
    );
    final dive = {'id': 'd', 'rating': 3};
    expect(identical(withSavedQueryGasClass('dives', dive), dive), isTrue);
  });
}
