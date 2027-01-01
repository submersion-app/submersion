import 'dart:ui' as ui;

import 'package:drift/drift.dart';
import 'package:flutter/rendering.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';

/// Service for capturing, storing, and retrieving a dive's signatures
class SignatureStorageService {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _links = MediaOwnerLinkRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(SignatureStorageService);

  static const String _signatureFileType = 'instructor_signature';

  /// The file type of every signature that is not an instructor's, the
  /// diver's own included (issue #6303). `parseMediaType` reads a file type
  /// it does not know as a photo, so a type of its own would put
  /// self-signatures among the dive photos on a synced device that runs an
  /// older version.
  static const String _buddySignatureFileType = 'buddy_signature';

  /// The `signature_type` values found by that column alone: an old
  /// instructor row may have none, and is found by its file type.
  static final List<String> _nonInstructorTypes = [
    SignatureType.buddy.value,
    SignatureType.self.value,
  ];

  /// `media.file_path` is NOT NULL, but a signature has no file behind it:
  /// the strokes live in the row's `image_data` BLOB. The empty string is the
  /// schema's existing "no file" sentinel -- the v72 `source_type` backfill
  /// tests `file_path != ''` before classifying a row as a local file, and
  /// `SignatureResolver` only falls back to the path when it is non-empty.
  ///
  /// Omitting it entirely is what broke signature capture (issue #1358):
  /// Drift rejects the companion in `validateIntegrity` before any SQL runs,
  /// so every save threw and no signature ever reached the database.
  static const String _signatureFilePath = '';

  /// Signature rows resolve through `SignatureResolver`, never through the
  /// gallery or local-file resolvers, so they carry the matching source type
  /// rather than the column's `platformGallery` default.
  static const String _signatureSourceType = 'signature';

  /// How long writes must be quiet before [watchSignatureChanges] tells of
  /// them: a sync applies its changes in many small transactions.
  static const _changeDebounce = Duration(milliseconds: 300);

  /// Emits when a table the reads here use changes, so that a signature a
  /// sync brings or takes away reaches an open dive (issue #6303).
  Stream<void> watchSignatureChanges() => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([_db.media, _db.mediaOwnerLinks]),
      )
      .debounce(_changeDebounce);

  /// Save a signature image and create media record
  ///
  /// [diveId] - The dive this signature belongs to
  /// [imageBytes] - PNG bytes of the signature
  /// [signerName] - Name of the instructor signing
  /// [signerId] - Optional buddy ID if instructor is in system
  /// [signedAt] - When it was signed, if before now (a sitting saved later)
  Future<Signature> saveSignature({
    required String diveId,
    required Uint8List imageBytes,
    required String signerName,
    String? signerId,
    DateTime? signedAt,
  }) => _save(
    type: SignatureType.instructor,
    diveId: diveId,
    imageBytes: imageBytes,
    signerName: signerName,
    signerId: signerId,
    signedAt: signedAt,
  );

  /// Get signature for a specific dive
  Future<Signature?> getSignatureForDive(String diveId) async {
    try {
      final query = _db.select(_db.media)
        ..where((t) => _onDive(diveId) & t.fileType.equals(_signatureFileType))
        ..orderBy([(t) => OrderingTerm.desc(t.takenAt)])
        ..limit(1);

      final row = await query.getSingleOrNull();

      if (row == null) return null;

      return _mapRowToSignature(row, diveId);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get signature for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all signatures for a course (via linked dives)
  Future<List<Signature>> getSignaturesForCourse(String courseId) async {
    try {
      final results = await _db
          .customSelect(
            '''
        SELECT m.id, ol.dive_id AS dive_id, m.image_data, m.signer_id,
          m.signer_name, m.taken_at FROM media m
        INNER JOIN media_owner_links ol ON ol.media_id = m.id
        INNER JOIN dive_courses dc ON dc.dive_id = ol.dive_id
        WHERE dc.course_id = ? AND m.file_type = ?
        ORDER BY m.taken_at DESC
      ''',
            variables: [
              Variable.withString(courseId),
              Variable.withString(_signatureFileType),
            ],
          )
          .get();

      return results.map(_mapQueryRowToSignature).toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get signatures for course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete a signature
  Future<void> deleteSignature(String signatureId) async {
    try {
      _log.info('Deleting signature: $signatureId');

      // Delete the media record (no file cleanup needed - data is in DB)
      await (_db.delete(
        _db.media,
      )..where((t) => t.id.equals(signatureId))).go();

      await _syncRepository.logDeletion(
        entityType: 'media',
        recordId: signatureId,
      );
      SyncEventBus.notifyLocalChange();

      _log.info('Deleted signature: $signatureId');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete signature: $signatureId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Check if a dive has a signature
  Future<bool> hasSignature(String diveId) async {
    try {
      final query = _db.select(_db.media)
        ..where((t) => _onDive(diveId) & t.fileType.equals(_signatureFileType))
        ..limit(1);

      final row = await query.getSingleOrNull();
      return row != null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to check signature for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Save a buddy signature for a dive
  Future<Signature> saveBuddySignature({
    required String diveId,
    required Uint8List imageBytes,
    required String buddyId,
    required String buddyName,
    required String role,
    DateTime? signedAt,
  }) => _save(
    type: SignatureType.buddy,
    diveId: diveId,
    imageBytes: imageBytes,
    signerName: buddyName,
    signerId: buddyId,
    role: role,
    signedAt: signedAt,
  );

  /// Save the diver's signature on their own dive (issue #6303)
  Future<Signature> saveSelfSignature({
    required String diveId,
    required Uint8List imageBytes,
    required String signerName,
    DateTime? signedAt,
  }) => _save(
    type: SignatureType.self,
    diveId: diveId,
    imageBytes: imageBytes,
    signerName: signerName,
    signedAt: signedAt,
  );

  /// Get all buddy signatures for a dive
  Future<List<Signature>> getBuddySignaturesForDive(String diveId) =>
      _signaturesOfType(diveId, SignatureType.buddy);

  /// The diver's own signatures on a dive, newest first. One is the rule; a
  /// merge or a sync can leave more.
  Future<List<Signature>> getSelfSignaturesForDive(String diveId) =>
      _signaturesOfType(diveId, SignatureType.self);

  Future<List<Signature>> _signaturesOfType(
    String diveId,
    SignatureType type,
  ) async {
    try {
      final query = _db.select(_db.media)
        ..where((t) => _onDive(diveId) & t.signatureType.equals(type.value))
        ..orderBy([(t) => OrderingTerm.desc(t.takenAt)]);

      final rows = await query.get();
      return [for (final row in rows) _mapRowToSignature(row, diveId)];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get ${type.value} signatures for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get all signatures (instructor, buddy and the diver's own) for a dive
  Future<List<Signature>> getAllSignaturesForDive(String diveId) async {
    try {
      final query = _db.select(_db.media)
        ..where(
          (t) =>
              _onDive(diveId) &
              (t.fileType.equals(_signatureFileType) |
                  t.signatureType.isIn(_nonInstructorTypes)),
        )
        ..orderBy([(t) => OrderingTerm.desc(t.takenAt)]);

      final rows = await query.get();
      return [for (final row in rows) _mapRowToSignature(row, diveId)];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get all signatures for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// [getAllSignaturesForDive] for many dives at once, keyed by dive id,
  /// newest first within a dive; a dive with no signature is absent. One
  /// statement per chunk of ids instead of one per dive, for the logbook
  /// and course PDFs (issue #1867).
  Future<Map<String, List<Signature>>> getSignaturesForDives(
    List<String> diveIds,
  ) async {
    if (diveIds.isEmpty) return {};
    try {
      final byDive = <String, List<Signature>>{};
      for (final chunk in seriesIdChunks(diveIds)) {
        final m = _db.media;
        final l = _db.mediaOwnerLinks;
        final rows =
            await (_db.select(m).join([innerJoin(l, l.mediaId.equalsExp(m.id))])
                  ..where(
                    l.diveId.isIn(chunk) &
                        (m.fileType.equals(_signatureFileType) |
                            m.signatureType.isIn(_nonInstructorTypes)),
                  )
                  ..orderBy([OrderingTerm.desc(m.takenAt)]))
                .get();
        for (final row in rows) {
          final diveId = row.readTable(l).diveId!;
          byDive
              .putIfAbsent(diveId, () => [])
              .add(_mapRowToSignature(row.readTable(m), diveId));
        }
      }
      return byDive;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get signatures for ${diveIds.length} dives',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Check if a specific buddy has signed this dive
  Future<bool> hasBuddySigned(String diveId, String buddyId) async {
    try {
      final query = _db.select(_db.media)
        ..where(
          (t) =>
              _onDive(diveId) &
              t.signerId.equals(buddyId) &
              t.signatureType.equals('buddy'),
        )
        ..limit(1);

      final row = await query.getSingleOrNull();
      return row != null;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to check if buddy signed dive: $diveId, $buddyId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Convert stroke data to PNG bytes using a Picture recorder
  ///
  /// [strokes] - List of strokes, each stroke is a list of offsets
  /// [width] - Canvas width
  /// [height] - Canvas height
  /// [strokeColor] - Color of the signature stroke
  /// [strokeWidth] - Width of the signature stroke
  /// [backgroundColor] - Optional background color (null for transparent)
  static Future<Uint8List> strokesToPng({
    required List<List<ui.Offset>> strokes,
    required double width,
    required double height,
    required Color strokeColor,
    required double strokeWidth,
    Color? backgroundColor,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // The output is a whole number of pixels, rounded up, because the size
    // comes from layout constraints and is routinely fractional on a scaled
    // display: a stroke may sit at x = 607.8 on a 607.5-wide canvas, and
    // truncating would drop that last column and crop the signature again,
    // in miniature.
    //
    // Everything painted below is measured against these dimensions rather
    // than the fractional request, so the background reaches the edge of the
    // image it is filling. Filling only to 607.5 of a 608px-wide bitmap
    // leaves a transparent strip down the right of an otherwise opaque
    // signature.
    final pixelWidth = width.ceil();
    final pixelHeight = height.ceil();

    // Draw background if specified
    if (backgroundColor != null) {
      final bgPaint = Paint()..color = backgroundColor;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, pixelWidth.toDouble(), pixelHeight.toDouble()),
        bgPaint,
      );
    }

    // Draw strokes
    final paint = Paint()
      ..color = strokeColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length < 2) continue;

      final path = Path();
      path.moveTo(stroke.first.dx, stroke.first.dy);

      for (int i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }

      canvas.drawPath(path, paint);
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(pixelWidth, pixelHeight);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);

    return byteData!.buffer.asUint8List();
  }

  /// Writes a signature of [type] and its link to [diveId].
  Future<Signature> _save({
    required SignatureType type,
    required String diveId,
    required Uint8List imageBytes,
    required String signerName,
    String? signerId,
    String? role,
    DateTime? signedAt,
  }) async {
    try {
      _log.info('Saving ${type.value} signature for dive: $diveId');

      final id = _uuid.v4();
      final now = DateTime.now();

      // Store signature bytes directly in database
      await _db
          .into(_db.media)
          .insert(
            MediaCompanion(
              id: Value(id),
              imageData: Value(imageBytes),
              filePath: const Value(_signatureFilePath),
              fileType: Value(
                type == SignatureType.instructor
                    ? _signatureFileType
                    : _buddySignatureFileType,
              ),
              sourceType: const Value(_signatureSourceType),
              signatureType: Value(type.value),
              takenAt: Value((signedAt ?? now).millisecondsSinceEpoch),
              signerId: Value(signerId),
              signerName: Value(signerName),
              createdAt: Value(now.millisecondsSinceEpoch),
              updatedAt: Value(now.millisecondsSinceEpoch),
            ),
          );

      // A signature belongs to its one dive for good (issue #5272).
      await _links.addAll(
        id,
        MediaOwners([MediaOwnerRef(MediaOwnerKind.dive, diveId)]),
      );
      await _syncRepository.markRecordPending(
        entityType: 'media',
        recordId: id,
        localUpdatedAt: now.millisecondsSinceEpoch,
      );
      SyncEventBus.notifyLocalChange();

      _log.info('Saved ${type.value} signature with id: $id');

      return Signature(
        id: id,
        diveId: diveId,
        imageData: imageBytes,
        signerId: signerId,
        signerName: signerName,
        signedAt: signedAt ?? now,
        type: type,
        role: role,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save ${type.value} signature for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  // Private mapping methods

  /// The dive [row] was read for: a signature's one dive link.
  Expression<bool> _onDive(String diveId) =>
      MediaOwnerLinkRepository.ownedBy(_db, MediaOwnerKind.dive, diveId);

  Signature _mapRowToSignature(MediaData row, String diveId) {
    return Signature(
      id: row.id,
      diveId: diveId,
      imageData: row.imageData,
      signerId: row.signerId,
      signerName: row.signerName ?? 'Unknown',
      signedAt: DateTime.fromMillisecondsSinceEpoch(row.takenAt ?? 0),
      type: SignatureType.fromString(row.signatureType),
      role: null, // Role is inferred from DiveBuddies table when needed
    );
  }

  Signature _mapQueryRowToSignature(QueryRow row) {
    return Signature(
      id: row.data['id'] as String,
      diveId: row.data['dive_id'] as String,
      imageData: row.data['image_data'] as Uint8List?,
      signerId: row.data['signer_id'] as String?,
      signerName: (row.data['signer_name'] as String?) ?? 'Unknown',
      signedAt: DateTime.fromMillisecondsSinceEpoch(
        (row.data['taken_at'] as int?) ?? 0,
      ),
    );
  }
}
