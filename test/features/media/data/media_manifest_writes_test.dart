// The two writes a subscription poll makes to rows it read before its
// network round-trip and dive lookups: each must leave alone whatever the
// user changed in between (PR #5208 review).
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late MediaRepository repo;

  final epoch = DateTime(2026, 1, 1).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = MediaRepository();
    for (final id in ['d1', 'd2', 'd3']) {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: Value(id),
              diveDateTime: Value(epoch),
              createdAt: Value(epoch),
              updatedAt: Value(epoch),
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<MediaItem> entryRow({String? diveId}) => repo.createMedia(
    MediaItem(
      id: '',
      diveId: diveId,
      mediaType: MediaType.photo,
      sourceType: MediaSourceType.manifestEntry,
      url: 'https://feed.example.com/a.jpg?v=1',
      entryKey: 'k1',
      takenAt: DateTime.utc(2026, 6, 1, 12),
      width: 800,
      height: 600,
      createdAt: DateTime.utc(2026, 6, 1),
      updatedAt: DateTime.utc(2026, 6, 1),
    ),
  );

  group('updateManifestFields', () {
    test('writes what the feed changed and nothing the user did', () async {
      final read = await entryRow(diveId: 'd1');
      // The user moves, captions and stars the photo after the poll read it.
      // A move goes through the owner links (issue #5272), the rest through
      // the row.
      await repo.reassignMediaToDive([read.id], 'd2');
      await repo.updateMedia(
        read.copyWith(caption: 'Frogfish', isFavorite: true),
      );

      await repo.updateManifestFields(
        read,
        read.copyWith(
          entryKey: 'k2',
          url: 'https://feed.example.com/a.jpg?v=2',
          takenAt: DateTime.utc(2026, 6, 1, 12, 30),
        ),
      );

      final row = (await repo.getMediaById(read.id))!;
      expect(row.entryKey, 'k2');
      expect(row.url, 'https://feed.example.com/a.jpg?v=2');
      expect(row.takenAt, DateTime.utc(2026, 6, 1, 12, 30));
      expect(row.diveId, 'd2');
      expect(row.caption, 'Frogfish');
      expect(row.isFavorite, isTrue);
    });

    test('a field the feed left as it was is not written back', () async {
      final read = await entryRow();
      await repo.updateMedia(read.copyWith(caption: 'Frogfish'));

      await repo.updateManifestFields(read, read.copyWith(entryKey: 'k2'));

      expect((await repo.getMediaById(read.id))!.caption, 'Frogfish');
    });
  });

  group('reassignMediaToDiveIfStillOn', () {
    test('moves a row still on the dive the caller saw', () async {
      final row = await entryRow(diveId: 'd1');

      await repo.reassignMediaToDiveIfStillOn({row.id: 'd1'}, 'd3');

      expect((await repo.getMediaById(row.id))!.diveId, 'd3');
    });

    test('leaves a row the user moved meanwhile', () async {
      final row = await entryRow(diveId: 'd1');
      await repo.reassignMediaToDive([row.id], 'd2');

      await repo.reassignMediaToDiveIfStillOn({row.id: 'd1'}, 'd3');

      expect((await repo.getMediaById(row.id))!.diveId, 'd2');
    });

    test('leaves a row the user pinned meanwhile', () async {
      // A pinned time means "here", whatever the clock says, and the pin
      // can land after the caller decided the move.
      final row = await entryRow(diveId: 'd1');
      await repo.setManualElapsedSeconds(row.id, 120);

      await repo.reassignMediaToDiveIfStillOn({row.id: 'd1'}, 'd3');

      expect((await repo.getMediaById(row.id))!.diveId, 'd1');
    });

    test('a row the caller saw on no dive moves only from none', () async {
      final unlinked = await entryRow();
      final linked = await entryRow(diveId: 'd1');

      await repo.reassignMediaToDiveIfStillOn({
        unlinked.id: null,
        linked.id: null,
      }, 'd3');

      expect((await repo.getMediaById(unlinked.id))!.diveId, 'd3');
      expect((await repo.getMediaById(linked.id))!.diveId, 'd1');
    });
  });
}
