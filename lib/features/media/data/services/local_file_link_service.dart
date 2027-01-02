import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/document_import_service.dart';
import 'package:submersion/features/media/data/services/media_file_types.dart';
import 'package:submersion/features/media/data/services/local_file_handle_factory.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_metadata.dart';
import 'package:submersion/features/media/domain/value_objects/taken_at_source.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/demo_mode/domain/demo_sealed_feature.dart';

/// Reads capture metadata for a file about to be linked. Null when the file
/// cannot be read; the link still happens, with the caller's fallbacks.
typedef LocalFileMetadataReader =
    Future<MediaSourceMetadata?> Function(File file);

/// Links a file on this device to a dive as a `localFile` media row that
/// references the file in place.
///
/// Nothing is copied: the row stores the [LocalFileHandle] the factory
/// mints, so the photo lives wherever the user keeps it and Submersion
/// never touches the original. This is the import wizard's counterpart to
/// the Files tab's persistence, built on the same handle factory so the
/// two cannot drift.
class LocalFileLinkService {
  LocalFileLinkService({
    required MediaRepository mediaRepository,
    required LocalFileHandleFactory handles,
    required LocalFileMetadataReader readMetadata,
    this.onMediaCreated,
  }) : _mediaRepository = mediaRepository,
       _handles = handles,
       _readMetadata = readMetadata;

  final MediaRepository _mediaRepository;
  final LocalFileHandleFactory _handles;
  final LocalFileMetadataReader _readMetadata;
  final _log = LoggerService.forClass(LocalFileLinkService);

  /// Invoked after every successful createMedia so the media store can
  /// enqueue an upload. Null when no store is configured.
  final void Function(String mediaId)? onMediaCreated;

  /// The local paths already linked to [diveId], the dedupe key for
  /// [linkFileForDive]. Fetch once per dive and pass the same set to every
  /// link for that dive; the service adds each new path to it.
  ///
  /// iOS rows carry only a bookmark, no path, so they are invisible here.
  /// That is fine while the wizard's Photos step is desktop-only; a mobile
  /// Photos step would need a bookmark-aware dedupe before shipping.
  Future<Set<String>> linkedPathsForDive(String diveId) =>
      _mediaRepository.getLinkedLocalPathsForDive(diveId);

  /// Video extensions the app can hold. Only consulted when the metadata
  /// read gave us no mime type to go on.
  static const _videoExtensions = {
    '.mp4',
    '.mov',
    '.m4v',
    '.avi',
    '.mkv',
    '.webm',
  };

  /// Photo or video, from the mime type when there is one and from the
  /// extension when there is not.
  ///
  /// Metadata extraction is what supplies the mime type, so an unreadable
  /// file leaves none. Defaulting that to a photo would give a video a row
  /// that never plays and never gets a thumbnail.
  static MediaType _mediaTypeFor(String path, MediaSourceMetadata? metadata) {
    final mimeType = metadata?.mimeType ?? '';
    if (mimeType.startsWith('video/')) return MediaType.video;
    if (mimeType.startsWith('image/')) return MediaType.photo;
    return _videoExtensions.contains(p.extension(path).toLowerCase())
        ? MediaType.video
        : MediaType.photo;
  }

  /// The metadata time, but only when it came from the file's own capture
  /// record.
  ///
  /// The extractor's cascade never yields null for a readable file: with
  /// no capture record it returns the file's modification time. For a
  /// photo just written out of an archive that is the moment of the copy,
  /// so taking it blindly would stamp today's date on a photo whose dive
  /// start is known and correct.
  static DateTime? _capturedAt(MediaSourceMetadata? metadata) {
    if (metadata == null) return null;
    return switch (metadata.takenAtSource) {
      TakenAtSource.nativeExif ||
      TakenAtSource.containerMetadata => metadata.takenAt,
      _ => null,
    };
  }

  /// Links [path] to [diveId], or returns null when [linkedPaths] already
  /// holds the path so a re-run of the same import never double-links.
  /// Throws a [FileSystemException] when nothing exists at [path].
  ///
  /// [takenAt] is a capture time the source asserted (a logbook's own
  /// offset from dive start); it wins over the file's own capture record,
  /// which wins over [fallbackTakenAt] (typically the dive start), which
  /// wins over a filesystem timestamp, which wins over now. [latitude] and
  /// [longitude] follow the same rule against EXIF.
  Future<MediaItem?> linkFileForDive({
    required String path,
    required String diveId,
    required Set<String> linkedPaths,
    DateTime? takenAt,
    DateTime? fallbackTakenAt,
    double? latitude,
    double? longitude,
    String? caption,
  }) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.mediaImport);
    if (linkedPaths.contains(path)) {
      _log.info('Skipping already-linked "$path" for dive $diveId');
      return null;
    }
    // Fail fast rather than write a row that is broken from birth: a file
    // can vanish between the wizard resolving it and the import committing,
    // and the attach loop counts a thrown link as a failure it can report.
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('Photo not found', path);
    }

    MediaSourceMetadata? metadata;
    try {
      metadata = await _readMetadata(file);
    } catch (e) {
      // Metadata is a nicety; the link itself must not depend on a
      // readable EXIF block.
      _log.warning('Could not read metadata for "$path": $e');
    }

    final handle = await _handles.create(path);
    final now = DateTime.now();
    final item = MediaItem(
      // Empty id triggers UUID generation in MediaRepository.createMedia.
      id: '',
      diveId: diveId,
      mediaType: _mediaTypeFor(path, metadata),
      sourceType: MediaSourceType.localFile,
      originalFilename: p.basename(path),
      localPath: handle.localPath,
      bookmarkRef: handle.bookmarkRef,
      caption: caption,
      takenAt:
          takenAt ??
          _capturedAt(metadata) ??
          fallbackTakenAt ??
          metadata?.takenAt ??
          now,
      latitude: latitude ?? metadata?.latitude,
      longitude: longitude ?? metadata?.longitude,
      width: metadata?.width,
      height: metadata?.height,
      durationSeconds: metadata?.durationSeconds,
      createdAt: now,
      updatedAt: now,
    );

    final saved = await _mediaRepository.createMedia(item);
    linkedPaths.add(path);
    onMediaCreated?.call(saved.id);
    return saved;
  }

  /// The local paths already linked to [siteId], the dedupe key for
  /// [linkFileForOwner] on a site (#5944).
  ///
  /// Bookmark-only iOS rows are invisible here, as for [linkedPathsForDive]:
  /// fine while the Photos step that feeds [linkFileForOwner] is
  /// desktop-only (macOS keeps the path beside its bookmark). A mobile
  /// Photos step needs a bookmark-aware dedupe for dives, sites and gear
  /// alike before it ships.
  Future<Set<String>> linkedPathsForSite(String siteId) =>
      _mediaRepository.getLinkedLocalPathsForSite(siteId);

  /// The local paths already linked to [equipmentId], the dedupe key for
  /// [linkFileForOwner] on a piece of gear (#5944). The same desktop-only
  /// condition as [linkedPathsForSite] applies.
  Future<Set<String>> linkedPathsForEquipment(String equipmentId) =>
      _mediaRepository.getLinkedLocalPathsForEquipment(equipmentId);

  /// Whether [path] is one of the formats the app attaches as a document,
  /// the list the document picker offers, so the two cannot drift.
  static bool _isDocumentPath(String path) => DocumentImportService
      .allowedExtensions
      .contains(p.extension(path).toLowerCase().replaceFirst('.', ''));

  /// A site or gear file's type: a photo or video only when its mime type
  /// or a known photo or video extension says so, otherwise a document,
  /// which the app opens externally rather than trying to draw it.
  static MediaType _ownerMediaTypeFor(
    String path,
    MediaSourceMetadata? metadata,
  ) {
    final mimeType = metadata?.mimeType ?? '';
    if (mimeType.startsWith('video/')) return MediaType.video;
    if (mimeType.startsWith('image/')) return MediaType.photo;
    final extension = p.extension(path).toLowerCase();
    if (_videoExtensions.contains(extension)) return MediaType.video;
    if (linkableMediaExtensions.contains(extension)) return MediaType.photo;
    return MediaType.document;
  }

  /// Links [path] in place to a site or a piece of gear, exactly one of
  /// [siteId] and [equipmentId] (#5944). A logbook's site and gear pictures
  /// are photos, and its gear files are often manuals, receipts or tracks:
  /// anything that is not a photo or a video is linked as a document, which
  /// the app opens rather than shows.
  ///
  /// Returns null when [linkedPaths] already holds the path, and throws a
  /// [FileSystemException] when nothing exists at [path], as
  /// [linkFileForDive] does.
  Future<MediaItem?> linkFileForOwner({
    required String path,
    String? siteId,
    String? equipmentId,
    required Set<String> linkedPaths,
    String? caption,
  }) async {
    if ((siteId == null) == (equipmentId == null)) {
      throw ArgumentError(
        'linkFileForOwner needs exactly one of siteId and equipmentId',
      );
    }
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.mediaImport);
    if (linkedPaths.contains(path)) {
      _log.info('Skipping already-linked "$path"');
      return null;
    }
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('File not found', path);
    }

    final isDocument = _isDocumentPath(path);
    MediaSourceMetadata? metadata;
    if (!isDocument) {
      try {
        metadata = await _readMetadata(file);
      } catch (e) {
        _log.warning('Could not read metadata for "$path": $e');
      }
    }

    final handle = await _handles.create(path);
    final now = DateTime.now();
    final item = MediaItem(
      // Empty id triggers UUID generation in MediaRepository.createMedia.
      id: '',
      siteId: siteId,
      equipmentId: equipmentId,
      mediaType: isDocument
          ? MediaType.document
          : _ownerMediaTypeFor(path, metadata),
      sourceType: MediaSourceType.localFile,
      originalFilename: p.basename(path),
      localPath: handle.localPath,
      bookmarkRef: handle.bookmarkRef,
      caption: caption,
      takenAt: _capturedAt(metadata) ?? metadata?.takenAt ?? now,
      latitude: metadata?.latitude,
      longitude: metadata?.longitude,
      width: metadata?.width,
      height: metadata?.height,
      durationSeconds: metadata?.durationSeconds,
      createdAt: now,
      updatedAt: now,
    );

    final saved = await _mediaRepository.createMedia(item);
    linkedPaths.add(path);
    onMediaCreated?.call(saved.id);
    return saved;
  }

  /// Links the photo at [path] in place with no owner, kept in the library:
  /// the picture a species cover is made from (issue #5694). Finding one the
  /// diver already has is the caller's to do first.
  ///
  /// Never calls [onMediaCreated]. A photo kept with no place is uploaded
  /// only once it is a cover, which the caller makes it next.
  ///
  /// Throws a [FileSystemException] when nothing exists at [path].
  Future<MediaItem> linkFileUnplaced(String path) async {
    DemoModeGate.instance.ensureNotDemo(DemoSealedFeature.mediaImport);
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('File not found', path);
    }

    MediaSourceMetadata? metadata;
    try {
      metadata = await _readMetadata(file);
    } catch (e) {
      _log.warning('Could not read metadata for "$path": $e');
    }

    final handle = await _handles.create(path);
    final now = DateTime.now();
    return _mediaRepository.createMedia(
      MediaItem(
        // Empty id triggers UUID generation in MediaRepository.createMedia.
        id: '',
        mediaType: _mediaTypeFor(path, metadata),
        sourceType: MediaSourceType.localFile,
        originalFilename: p.basename(path),
        localPath: handle.localPath,
        bookmarkRef: handle.bookmarkRef,
        retainInLibrary: true,
        takenAt: _capturedAt(metadata) ?? metadata?.takenAt ?? now,
        latitude: metadata?.latitude,
        longitude: metadata?.longitude,
        width: metadata?.width,
        height: metadata?.height,
        durationSeconds: metadata?.durationSeconds,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Lets this device reopen the file at [path], which row [mediaId] already
  /// links, after a restart. A bookmark is kept per device, so a row synced
  /// from another one, or restored from a backup, names one missing here. A
  /// row linked by its path alone names none, and is given one.
  ///
  /// Best effort: the file opens now either way.
  Future<void> keepReadable(String mediaId, String path) async {
    try {
      final item = await _mediaRepository.getMediaById(mediaId);
      if (item == null) return;
      if (item.bookmarkRef case final ref?) {
        await _handles.ensureBookmark(ref, path);
        return;
      }
      final ref = (await _handles.create(path)).bookmarkRef;
      if (ref == null) return;
      await _mediaRepository.updateMedia(item.copyWith(bookmarkRef: ref));
    } catch (e, stackTrace) {
      _log.warning(
        'Could not keep access to the file of media $mediaId',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
