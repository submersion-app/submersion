import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/library_thumbnail_sql.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/domain/media_backup_status.dart';

import '../../helpers/test_database.dart';

/// The Dart predicates and their SQL twins must agree on every row, or the
/// badge on a photo and the count on the settings page tell two stories
/// (issue #5815).
void main() {
  late AppDatabase db;
  late MediaRepository repo;
  late String me;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = MediaRepository();
    me = await SyncRepository().getDeviceId();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'dive-1',
            diveDateTime: DateTime(2026).millisecondsSinceEpoch,
            createdAt: DateTime(2026).millisecondsSinceEpoch,
            updatedAt: DateTime(2026).millisecondsSinceEpoch,
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  /// One row of every origin, identifier, source and set of stamps.
  Future<List<MediaItem>> seedEveryKind() async {
    final ids = <String>[];
    for (final source in [
      MediaSourceType.platformGallery,
      MediaSourceType.localFile,
    ]) {
      for (final origin in [me, 'other', null]) {
        for (final appleId in ['cloud', '', null]) {
          for (final stamps in ['', 't', 'o', 'r', 'to', 'tr']) {
            final row = await repo.createMedia(
              MediaItem(
                id: '',
                mediaType: MediaType.photo,
                sourceType: source,
                platformAssetId: 'asset-${ids.length}',
                filePath: '/photos/${ids.length}.jpg',
                diveId: 'dive-1',
                takenAt: DateTime(2026),
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            );
            await (db.update(
              db.media,
            )..where((m) => m.id.equals(row.id))).write(
              MediaCompanion(
                originDeviceId: Value(origin),
                cloudAssetId: Value(appleId),
                remoteThumbUploadedAt: Value(stamps.contains('t') ? 1 : null),
                remoteUploadedAt: Value(stamps.contains('o') ? 1 : null),
                remoteCompressedUploadedAt: Value(
                  stamps.contains('r') ? 1 : null,
                ),
              ),
            );
            ids.add(row.id);
          }
        }
      }
    }
    return repo.getMediaByIds(ids);
  }

  List<LibraryThumbnailRule> everyRule() => [
    for (final library in [null, ...PhotoLibraryKind.values])
      for (final apple in [false, true])
        for (final android in [false, true])
          for (final device in [me, null])
            LibraryThumbnailRule(
              apple: apple,
              android: android,
              deviceId: device,
              library: library,
            ),
  ];

  test('the covered rows are the same in Dart and in SQL', () async {
    final items = await seedEveryKind();
    expect(items, hasLength(108));
    for (final rule in everyRule()) {
      final query = db.selectOnly(db.media)
        ..addColumns([db.media.id])
        ..where(coveredByLibraryRule(db.media, rule));
      final covered = {
        for (final row in await query.get()) row.read(db.media.id)!,
      };
      expect(covered, {
        for (final item in items)
          if (rule.covers(item)) item.id,
      }, reason: '$rule');
    }
  });

  test('what is copied, and what a backfill uploads, follow the same rule '
      'as the badge', () async {
    final items = await seedEveryKind();
    for (final rule in everyRule()) {
      final mine = items.where(
        (i) => i.originDeviceId == null || i.originDeviceId == me,
      );
      final done = {
        for (final item in mine)
          if (isBackedUp(item, library: rule)) item.id,
      };
      final progress = await repo.countUploadProgress(library: rule);
      expect(progress.total, mine.length, reason: '$rule');
      expect(progress.copied, done.length, reason: '$rule');
      final candidates = await repo.getBackfillCandidateIds(library: rule);
      expect(candidates.toSet(), {
        for (final item in mine)
          if (!done.contains(item.id)) item.id,
      }, reason: '$rule');
    }
  });

  test('one row is an upload candidate by the same rule', () async {
    final items = await seedEveryKind();
    final thumbOnly = items.firstWhere(
      (i) =>
          i.sourceType == MediaSourceType.platformGallery &&
          i.originDeviceId == me &&
          i.remoteThumbUploadedAt != null &&
          i.remoteUploadedAt == null &&
          i.remoteCompressedUploadedAt == null,
    );
    final rule = LibraryThumbnailRule(
      apple: true,
      deviceId: me,
      library: PhotoLibraryKind.apple,
    );
    expect(await repo.isUploadCandidate(thumbOnly.id), isTrue);
    expect(await repo.isUploadCandidate(thumbOnly.id, library: rule), isFalse);
  });
}
