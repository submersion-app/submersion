import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// One item the keeper should hold a copy of.
class KeepCandidate {
  const KeepCandidate({
    required this.mediaId,
    required this.contentHash,
    required this.type,
    required this.rendition,
    required this.storeStamp,
    required this.hasThumb,
    this.originalFilename,
    this.localPath,
    this.sizeBytes,
    this.thumbStamp,
  });

  /// The newest row with this hash, which names the item in the failures list.
  final String mediaId;
  final String contentHash;
  final MediaType type;

  /// The store holds only a compressed rendition, not the original.
  final bool rendition;

  /// When the copy the store holds was uploaded: the original's stamp, or
  /// the rendition's for a [rendition]. A newer stamp means a new upload.
  final DateTime? storeStamp;

  /// The store holds a thumbnail (or video poster) too.
  final bool hasThumb;

  final String? originalFilename;

  /// The path the uploading device had, which names a video's container
  /// when [originalFilename] does not.
  final String? localPath;

  /// The size of the object the store holds (the original's, or the
  /// rendition's for a [rendition]) as some row of the hash records it, or
  /// null when none does. The storage limit plans with it.
  final int? sizeBytes;

  /// When the store's thumbnail was uploaded (epoch milliseconds), so a
  /// poster the store lacked is asked for again once one is uploaded.
  final int? thumbStamp;

  /// `remoteUploadedAt|remoteCompressedUploadedAt` as the failures table keys
  /// a failure, so a new upload re-arms a permanent one.
  String get stamps => rendition
      ? '|${storeStamp?.millisecondsSinceEpoch ?? ''}'
      : '${storeStamp?.millisecondsSinceEpoch ?? ''}|';
}

/// Spellings of file_type read as video, and as photo (every other one not
/// in [kNonPhotoFileTypes], as [parseMediaType] reads them).
const _video = "m.file_type = 'video'";
final _photo =
    'm.file_type NOT IN (${kNonPhotoFileTypes.map((t) => "'$t'").join(', ')})';

/// The library's media the keeper should hold, computed in SQL (issue #5443).
///
/// The rules are the design's "What is kept": a photo or video with a hash,
/// a copy in the store this device reads (stamped by it, or by no store),
/// and not a file this device holds itself. A row is this device's own when
/// it came from this device's files or gallery and is not orphaned; a hash
/// any such row holds is not wanted through another row either.
class OfflineCopyCandidates {
  OfflineCopyCandidates({AppDatabase? db}) : _dbOverride = db;

  final AppDatabase? _dbOverride;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// A row this device holds as its own file or gallery item, with this
  /// device's id at the numbered parameter [deviceParam].
  static String _localToMeAt(int deviceParam) =>
      '''
    origin_device_id = ?$deviceParam
    AND source_type IN ('localFile', 'platformGallery')
    AND is_orphaned = 0''';

  static final _localToMe = _localToMeAt(2);

  /// The eligible rows of [types], a SQL filter over `m`.
  static String _eligible(String types) =>
      '''
    SELECT m.* FROM media m
    WHERE m.content_hash IS NOT NULL
      AND ($types)
      AND (m.remote_uploaded_at IS NOT NULL
        OR m.remote_compressed_uploaded_at IS NOT NULL)
      AND (m.remote_store_id IS NULL OR m.remote_store_id = ?1)
      AND m.content_hash NOT IN (
        SELECT content_hash FROM media
        WHERE content_hash IS NOT NULL AND $_localToMe)''';

  String? _typeFilter({required bool videos, required bool photos}) {
    if (videos && photos) return '$_video OR $_photo';
    if (videos) return _video;
    if (photos) return _photo;
    return null;
  }

  /// The wanted items, one per hash, newest taken first (falling back to
  /// when the row was added). One statement however large the library.
  Future<List<KeepCandidate>> wanted({
    required bool videos,
    required bool photos,
    required String storeId,
    required String deviceId,
  }) async {
    final types = _typeFilter(videos: videos, photos: photos);
    if (types == null) return const [];
    final rows = await _db
        .customSelect(
          '''
      WITH eligible AS (${_eligible(types)}),
      ranked AS (
        SELECT id, content_hash, file_type, taken_at, created_at,
          -- The store key's extension comes from the filename; a row with
          -- none borrows another row's, as identical bytes share a format.
          COALESCE(original_filename,
            MAX(original_filename) OVER (PARTITION BY content_hash))
            AS fname,
          COALESCE(local_path, MAX(local_path) OVER (PARTITION BY content_hash))
            AS lpath,
          ROW_NUMBER() OVER (
            PARTITION BY content_hash
            ORDER BY COALESCE(taken_at, created_at) DESC, created_at DESC, id
          ) AS rn,
          MAX(remote_uploaded_at) OVER (PARTITION BY content_hash) AS up,
          MAX(remote_compressed_uploaded_at)
            OVER (PARTITION BY content_hash) AS cup,
          MAX(remote_thumb_uploaded_at) OVER (PARTITION BY content_hash) AS tup,
          MAX(content_size_bytes) OVER (PARTITION BY content_hash) AS osize,
          MAX(compressed_size_bytes) OVER (PARTITION BY content_hash) AS csize
        FROM eligible
      )
      SELECT * FROM ranked WHERE rn = 1
      ORDER BY COALESCE(taken_at, created_at) DESC, created_at DESC, id''',
          variables: [
            Variable.withString(storeId),
            Variable.withString(deviceId),
          ],
          readsFrom: {_db.media},
        )
        .get();
    return [
      for (final row in rows)
        () {
          final up = row.readNullable<int>('up');
          final stamp = up ?? row.readNullable<int>('cup');
          return KeepCandidate(
            mediaId: row.read<String>('id'),
            contentHash: row.read<String>('content_hash'),
            type: parseMediaType(row.read<String>('file_type')),
            rendition: up == null,
            storeStamp: stamp == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(stamp),
            hasThumb: row.readNullable<int>('tup') != null,
            thumbStamp: row.readNullable<int>('tup'),
            originalFilename: row.readNullable<String>('fname'),
            localPath: row.readNullable<String>('lpath'),
            sizeBytes: row.readNullable<int>(up == null ? 'csize' : 'osize'),
          );
        }(),
    ];
  }

  /// The hashes a kept copy may stay for: a photo or video of a kept type
  /// that some row still names and this device does not hold itself,
  /// whichever store stamped it, if any. Copies leave only when the item is
  /// gone, became local, or its type was switched off, never because the
  /// attached store changed (a diver moving to another account keeps every
  /// copy that still plays).
  ///
  /// Iterates newest first (by the hash's newest row, as [wanted] orders),
  /// which is the order the storage limit keeps them in.
  Future<Set<String>> keepable({
    required bool videos,
    required bool photos,
    required String deviceId,
  }) async => {
    for (final item in await keepableNewestFirst(
      videos: videos,
      photos: photos,
      deviceId: deviceId,
    ))
      item.hash,
  };

  /// [keepable]'s hashes newest first, each with its newest row's date
  /// (`taken_at`, else when the row was added). `taken_at` is stored as
  /// wall-clock-as-UTC, as the row mapper reads it, so it comes back as a
  /// UTC [DateTime] whose fields are the time the camera showed.
  Future<List<({String hash, DateTime at})>> keepableNewestFirst({
    required bool videos,
    required bool photos,
    required String deviceId,
  }) async {
    final types = _typeFilter(videos: videos, photos: photos);
    if (types == null) return const [];
    final rows = await _db
        .customSelect(
          '''
      SELECT m.content_hash AS hash,
        MAX(COALESCE(m.taken_at, m.created_at)) AS at,
        MAX(m.taken_at) AS taken
      FROM media m
      WHERE m.content_hash IS NOT NULL
        AND ($types)
        AND m.content_hash NOT IN (
          SELECT content_hash FROM media
          WHERE content_hash IS NOT NULL AND ${_localToMeAt(1)})
      GROUP BY m.content_hash
      ORDER BY at DESC, MAX(m.created_at) DESC, m.content_hash''',
          variables: [Variable.withString(deviceId)],
          readsFrom: {_db.media},
        )
        .get();
    return [
      for (final row in rows)
        () {
          final at = row.read<int>('at');
          // The newest row's own taken time is wall clock; a created time
          // (no row of the hash has a taken time) is a true instant.
          final fromTaken = row.readNullable<int>('taken') == at;
          return (
            hash: row.read<String>('hash'),
            at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: fromTaken),
          );
        }(),
    ];
  }

  /// Each hash's media type, for every photo and video with a hash: the
  /// page's counts, and which copies a switch turned off removes.
  Future<Map<String, MediaType>> typesOfHashes() async {
    final rows = await _db
        .customSelect(
          '''
      SELECT m.content_hash AS hash, MAX($_video) AS is_video FROM media m
      WHERE m.content_hash IS NOT NULL AND ($_video OR $_photo)
      GROUP BY m.content_hash''',
          readsFrom: {_db.media},
        )
        .get();
    return {
      for (final row in rows)
        row.read<String>('hash'): row.read<int>('is_video') == 1
            ? MediaType.video
            : MediaType.photo,
    };
  }

  /// The distinct videos and photos wanted with both switches on, by hash:
  /// the page counts how many of them are kept.
  Future<({Set<String> videos, Set<String> photos})> eligibleHashes({
    required String storeId,
    required String deviceId,
  }) async {
    final rows = await _db
        .customSelect(
          '''
      WITH eligible AS (${_eligible('$_video OR $_photo')})
      SELECT DISTINCT content_hash AS hash, file_type = 'video' AS is_video
      FROM eligible''',
          variables: [
            Variable.withString(storeId),
            Variable.withString(deviceId),
          ],
          readsFrom: {_db.media},
        )
        .get();
    final videos = <String>{};
    final photos = <String>{};
    for (final row in rows) {
      (row.read<int>('is_video') == 1 ? videos : photos).add(
        row.read<String>('hash'),
      );
    }
    return (videos: videos, photos: photos);
  }

  /// Emits when the eligible set may have changed: a cheap signature of the
  /// hashed rows (count, latest stamps and latest edit, which moves when a
  /// row is relinked to this device), not every row.
  Stream<void> changes() => _db
      .customSelect(
        '''
      SELECT COUNT(*) AS n, MAX(remote_uploaded_at) AS up,
        MAX(remote_compressed_uploaded_at) AS cup, MAX(created_at) AS created,
        MAX(remote_thumb_uploaded_at) AS tup, COUNT(remote_thumb_uploaded_at)
          AS thumbs,
        MAX(remote_store_id) AS store, SUM(is_orphaned) AS orphans,
        MAX(updated_at) AS edited
      FROM media WHERE content_hash IS NOT NULL''',
        readsFrom: {_db.media},
      )
      .watchSingle()
      .map((row) => row.data.toString())
      .distinct()
      .map((_) {});
}
