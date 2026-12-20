import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_conversion_repository.dart';
import 'package:submersion/features/connections/data/connections_reader.dart';
import 'package:submersion/features/connections/domain/entities/connection_kind.dart';
import 'package:submersion/features/connections/domain/entities/node_ref.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/domain/entities/document_page.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/data/repositories/observation_inputs_queries.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';

import '../../../helpers/test_database.dart';
import '../../media/data/repositories/species_photo_fixtures.dart';

/// Lists read straight from SQL name a buddy with its suffix, as
/// `Test Buddy (Egypt)`, so same-named buddies can be told apart
/// (issue #5795).
void main() {
  late AppDatabase db;
  const label = 'Test Buddy (Egypt)';

  setUp(() async {
    db = await setUpTestDatabase();
    Future<void> sql(String s) => db.customStatement(s);
    await sql(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('A', 'Ana', 0, 0)",
    );
    await sql(
      'INSERT INTO buddies (id, diver_id, name, name_suffix, created_at, '
      "updated_at) VALUES ('eg', 'A', 'Test Buddy', 'Egypt', 0, 0)",
    );
    await sql(
      'INSERT INTO dives (id, diver_id, dive_date_time, created_at, '
      "updated_at) VALUES ('d1', 'A', 1700000000000, 0, 0)",
    );
    await sql(
      'INSERT INTO dive_buddies (id, dive_id, buddy_id, role, created_at) '
      "VALUES ('db1', 'd1', 'eg', 'buddy', 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  test('the buddy ranking names the buddy with its suffix', () async {
    final top = await InsightsRepository().getTopBuddies(diverId: 'A');
    expect(top.single.name, label);
  });

  test(
    'the regular-buddy observation names the buddy with its suffix',
    () async {
      final dives = await ObservationInputsQueries().dives(diverId: 'A');
      expect(dives.single.buddies.single.name, label);
    },
  );

  test('a photo people chip names the buddy with its suffix', () async {
    await insertTestMedia(id: 'm1', diveId: 'd1');
    final repo = MediaPeopleRepository();
    await repo.addTag(mediaId: 'm1', buddyId: 'eg');
    final chips = await repo.getChipsForMedia('m1', diverId: 'A');
    expect(chips.single.buddyName, label);
  });

  test('a connections node names the buddy with its suffix', () async {
    final reader = ConnectionsReader(db);
    final nodes = await reader.nodes(
      ConnectionKind.buddy,
      diverId: 'A',
      filter: const DiveFilterState(),
    );
    expect(nodes.single.label, label);
    final only = await reader.labelOnly(
      const NodeRef(ConnectionKind.buddy, 'eg'),
      diverId: 'A',
    );
    expect(only.label, label);
  });

  test('the connections search finds a buddy by its suffix', () async {
    final nodes = await ConnectionsReader(db).nodes(
      ConnectionKind.buddy,
      diverId: 'A',
      filter: const DiveFilterState(),
      labelLike: '%egypt%',
    );
    expect(nodes.single.label, label);
  });

  test('a document owned by the buddy names it with its suffix', () async {
    final repo = DocumentRepository();
    await repo.save(
      Document(
        id: '',
        diverId: 'A',
        owner: const DocumentOwner(DocumentOwnerKind.buddy, 'eg'),
        type: DocumentType.other,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      [
        DocumentPage(
          id: '',
          documentId: '',
          pageIndex: 0,
          fileName: 'p0.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: 1,
          bytes: Uint8List.fromList([1]),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ],
    );
    final all = await repo.getAllForDiver('A');
    expect(all.single.ownerLabel, label);

    // A whitespace-only suffix (written by a peer) is no suffix, as
    // buddyLabel reads it.
    await db.customStatement(
      "UPDATE buddies SET name_suffix = char(9, 10) WHERE id = 'eg'",
    );
    expect((await repo.getAllForDiver('A')).single.ownerLabel, 'Test Buddy');
  });

  test('a legacy conversion candidate carries the suffix apart', () async {
    final candidates = await BuddyConversionRepository().candidateBuddies('A');
    expect(candidates.single.name, 'Test Buddy');
    expect(candidates.single.nameSuffix, 'Egypt');
  });
}
