import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/capture_match.dart';

/// Finds the gallery asset a linked row stands for on this device. Production
/// passes [AssetResolutionService.resolveAssetId].
typedef LinkedAssetResolver = Future<ResolutionResult> Function(MediaItem item);

/// Answers "is this gallery asset already linked?" on the device asking.
///
/// A row's synced `platformAssetId` is the PhotoKit local identifier of the
/// device that linked it, and Apple gives every device its own identifier for
/// the same photo, even within one iCloud Photo Library. Comparing gallery
/// assets against the synced id alone misses every photo linked on another
/// device, so each gallery scan or pick offered them again and importing
/// created duplicate rows (issue #885). This class also counts the id each
/// row resolves to here, through the same [AssetResolutionService] tiers and
/// per-device cache that display the row.
class LinkedGalleryAssets {
  /// A null [resolve] consults nothing on this device: only synced ids count,
  /// and the burst rule never applies. [titles] gives the name of a
  /// candidate that came without one, and [accountIds] the accounts still in
  /// the library; without it every connector's row counts.
  const LinkedGalleryAssets({
    LinkedAssetResolver? resolve,
    GalleryTitleLookup? titles,
    Future<Set<String>> Function()? accountIds,
  }) : _resolve = resolve,
       _titles = titles,
       _accountIds = accountIds;

  final LinkedAssetResolver? _resolve;
  final GalleryTitleLookup? _titles;
  final Future<Set<String>> Function()? _accountIds;

  static final _log = LoggerService.forClass(LinkedGalleryAssets);

  /// Every gallery asset id on this device that [linked] rows already stand
  /// for: each row's synced id, plus the id it resolves to here.
  ///
  /// For surfaces that mark linked assets before the candidates are known
  /// (the photo picker, the trip scan). Without candidates there is nothing
  /// to skip resolution for and no burst rule to apply, so every row is
  /// resolved; the import itself still goes through [withoutLinked].
  Future<Set<String>> idsOnThisDevice(Iterable<MediaItem> linked) async {
    final ids = <String>{};
    for (final row in linked) {
      final syncedId = row.platformAssetId;
      if (syncedId == null) continue;
      ids.add(syncedId);
      final localId = _resolvedId(await _tryResolve(row));
      if (localId != null) ids.add(localId);
    }
    return ids;
  }

  /// [candidates] minus every asset that [linked] rows already stand for.
  ///
  /// A row whose synced id is itself a candidate needs no lookup, which is
  /// every row on the device that linked it. Only the rest are resolved, and
  /// only until every candidate is accounted for.
  ///
  /// Rows the gallery was consulted for but that did not land on a candidate
  /// then go through the burst rule: see [_claimBursts].
  ///
  /// A row a connector holds names no gallery asset, so it claims the
  /// candidates that are surely its photo by name and capture second (issue
  /// #6293): the photo is often still on the phone it was backed up from. See
  /// [idsOnConnector].
  Future<List<AssetInfo>> withoutLinked({
    required List<AssetInfo> candidates,
    required Iterable<MediaItem> linked,
  }) async {
    final candidateIds = {for (final c in candidates) c.id};
    final claimed = <String>{};
    final notYetMatched = <MediaItem>[];
    for (final row in linked) {
      final syncedId = row.platformAssetId;
      if (syncedId == null) continue;
      if (candidateIds.contains(syncedId)) {
        claimed.add(syncedId);
      } else {
        notYetMatched.add(row);
      }
    }

    final onConnector = await idsOnConnector(
      candidates: candidates.where((c) => !claimed.contains(c.id)),
      linked: linked,
    );
    final open = candidateIds.difference(claimed).difference(onConnector);

    final burstPool = <MediaItem>[];
    for (final row in notYetMatched) {
      if (open.isEmpty) break;
      final result = await _tryResolve(row);
      final localId = _resolvedId(result);
      if (localId != null && candidateIds.contains(localId)) {
        claimed.add(localId);
        open.remove(localId);
      } else if (localId != null ||
          result?.status == ResolutionStatus.unavailable) {
        // The gallery was consulted and either found no unique match (a
        // burst, typically), or the row maps to an asset this scan did not
        // return. The resolver trusts its cache without re-proving it, so
        // the latter can be a stale id for a photo that is right here.
        burstPool.add(row);
      }
      // Otherwise nothing was learned: no resolver, the resolver failed, or
      // the gallery could not be consulted. A row nobody looked at must not
      // hide a photo.
    }

    // With the frames a connector holds: a gallery row may stand for one of
    // those as well, and must not be counted towards its neighbour.
    final remaining = candidates.where((c) => !claimed.contains(c.id)).toList();
    claimed
      ..addAll(_claimBursts(remaining, burstPool))
      ..addAll(onConnector);
    return candidates.where((c) => !claimed.contains(c.id)).toList();
  }

  /// The [candidates] that are surely the photo of a row in [linked] that a
  /// connector holds, by name and capture second (issue #6293), give or take
  /// a time zone ([matchLibraryCapture]). A scan that reads a photo's own
  /// time after [withoutLinked] asks again with that time: the library's may
  /// be when the file was copied.
  ///
  /// An Apple photo comes without its name, so the library is asked for it
  /// where the name can decide. A row of an account that was removed keeps
  /// nothing out: its photo can no longer be read from there.
  ///
  /// A file picked in a file dialog (Windows, Linux) is the diver's own
  /// choice and never one of them.
  Future<Set<String>> idsOnConnector({
    required Iterable<AssetInfo> candidates,
    required Iterable<MediaItem> linked,
  }) async {
    // A row without a name is never surely the photo.
    final onConnector = [
      for (final row in await _heldByConnector(linked))
        if (captureOf(row) case final capture when capture.name != null)
          capture,
    ];
    if (onConnector.isEmpty) return const {};
    final ids = <String>{};
    for (final candidate in candidates) {
      if (candidate.filePath?.isNotEmpty ?? false) continue;
      if (await _isOneOf(onConnector, candidate)) ids.add(candidate.id);
    }
    return ids;
  }

  Future<List<MediaItem>> _heldByConnector(Iterable<MediaItem> linked) async {
    final rows = [
      for (final row in linked)
        if (row.platformAssetId == null &&
            row.sourceType == MediaSourceType.serviceConnector)
          row,
    ];
    if (rows.isEmpty) return rows;
    final accounts = await _accountIds?.call();
    if (accounts == null) return rows;
    return [
      for (final row in rows)
        // A row from before accounts names none.
        if (row.connectorAccountId == null ||
            accounts.contains(row.connectorAccountId))
          row,
    ];
  }

  Future<bool> _isOneOf(List<Capture> captures, AssetInfo candidate) async {
    final capture = _captureOfAsset(candidate);
    if (capture.name != null) {
      return captures.any(
        (c) => matchLibraryCapture(c, capture) == CaptureMatch.same,
      );
    }
    final likely = [
      for (final c in captures)
        if (matchLibraryCapture(c, capture) == CaptureMatch.possible) c,
    ];
    if (likely.isEmpty) return false;
    final title = await _titles?.titleOf(candidate.id);
    if (title == null) return false;
    final named = _captureOfAsset(candidate.copyWith(filename: title));
    return likely.any(
      (c) => matchLibraryCapture(c, named) == CaptureMatch.same,
    );
  }

  /// The burst rule, for rows the gallery was consulted for that did not
  /// resolve to a candidate.
  ///
  /// Frames shot in the same second at the same size cannot be told apart by
  /// capture time and dimensions, so the resolver refuses to bind any of
  /// them. What can still be decided is whether they are all linked already:
  /// when at least as many such rows match a frame (second + size) as
  /// there are candidates for it, every candidate is accounted for. With
  /// fewer rows than candidates at least one frame is new and there is no
  /// telling which, so all of them are offered.
  ///
  /// A row whose two readings of its stored time (see
  /// [AssetResolutionService.captureSecondsOf]) land on two different frames
  /// is counted towards neither.
  static Set<String> _claimBursts(
    List<AssetInfo> remaining,
    List<MediaItem> rows,
  ) {
    if (remaining.isEmpty || rows.isEmpty) return const {};

    final byFrame = <(int, int, int), List<AssetInfo>>{};
    for (final c in remaining) {
      byFrame.putIfAbsent(_frameOf(c), () => []).add(c);
    }

    final rowsPerFrame = <(int, int, int), int>{};
    for (final row in rows) {
      final width = row.width;
      final height = row.height;
      if (width == null || height == null) continue;
      // Looked up by key rather than tested against every frame: a trip scan
      // can return thousands of candidates.
      final frames = [
        for (final second in AssetResolutionService.captureSecondsOf(row))
          if (byFrame.containsKey((second, width, height)))
            (second, width, height),
      ];
      if (frames.length == 1) {
        rowsPerFrame.update(frames.single, (n) => n + 1, ifAbsent: () => 1);
      }
    }

    return {
      for (final MapEntry(key: frame, value: rows) in rowsPerFrame.entries)
        if (rows >= byFrame[frame]!.length)
          for (final c in byFrame[frame]!) c.id,
    };
  }

  /// A candidate's frame: capture second and pixel size, in the same terms
  /// as [AssetResolutionService.captureSecondsOf]. photo_manager reports
  /// whole seconds, so the division drops nothing.
  static (int, int, int) _frameOf(AssetInfo c) =>
      (c.createDateTime.millisecondsSinceEpoch ~/ 1000, c.width, c.height);

  /// The library dates an asset on this device's clock; rows keep the wall
  /// clock as UTC.
  static Capture _captureOfAsset(AssetInfo asset) => Capture(
    isVideo: asset.isVideo,
    takenAt: asWallClockUtc(asset.createDateTime),
    fileName: asset.filename,
    width: asset.width,
    height: asset.height,
  );

  static String? _resolvedId(ResolutionResult? result) =>
      result?.status == ResolutionStatus.resolved ? result?.localAssetId : null;

  /// Resolves [row], or returns null when there is no resolver or it fails.
  /// A failure only costs this row its local id; it must not abort a scan or
  /// an import that is otherwise fine.
  Future<ResolutionResult?> _tryResolve(MediaItem row) async {
    final resolve = _resolve;
    if (resolve == null) return null;
    try {
      return await resolve(row);
    } catch (e, stackTrace) {
      _log.warning(
        'Could not resolve linked media ${row.id} on this device',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}
