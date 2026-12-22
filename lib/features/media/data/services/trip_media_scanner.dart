import 'dart:io';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/dive_gallery_lookup.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/services/dive_media_clock.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/dive_photo_matcher.dart';
import 'package:submersion/features/media/domain/value_objects/extracted_file.dart';
import 'package:submersion/features/media/domain/value_objects/matched_selection.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_metadata.dart';
import 'package:submersion/features/media/domain/value_objects/taken_at_source.dart';

/// Result of scanning the device gallery for trip photos.
///
/// Contains photos matched to specific dives, unmatched photos within the
/// trip date range, and a count of already linked photos that were filtered out.
class ScanResult {
  /// Photos matched to specific dives, keyed by dive.
  /// Each value is a list of [AssetInfo] objects from the device gallery.
  final Map<Dive, List<AssetInfo>> matchedByDive;

  /// Assets for photos within the trip date range but not matched to any dive.
  /// These may be surface interval shots, travel photos, etc.
  final List<AssetInfo> unmatched;

  /// Count of photos that were already linked and filtered out.
  final int alreadyLinkedCount;

  /// Photos stored on the trip itself (issue #1746) whose capture time now
  /// falls in a dive's window, keyed by that dive: offered to move there.
  final Map<Dive, List<MediaItem>> movable;

  /// Whether the trip has dives. With none, every photo found is off the
  /// dives, and the Scan does not tick them for the diver.
  final bool tripHasDives;

  const ScanResult({
    required this.matchedByDive,
    required this.unmatched,
    required this.alreadyLinkedCount,
    this.movable = const {},
    this.tripHasDives = true,
  });

  /// Total count of stored trip photos offered to move to a dive.
  int get totalMovable =>
      movable.values.fold(0, (sum, items) => sum + items.length);

  /// Total count of photos matched to dives.
  int get totalMatchedPhotos {
    int count = 0;
    for (final assets in matchedByDive.values) {
      count += assets.length;
    }
    return count;
  }

  /// Total count of new photos (matched + unmatched).
  int get totalNewPhotos => totalMatchedPhotos + unmatched.length;
}

/// Service for scanning the device photo gallery and matching photos to dives.
///
/// This service handles:
/// - Requesting photo library permissions
/// - Fetching photos within a trip date range
/// - Matching photos to dives based on timestamps (via [DivePhotoMatcher])
/// - Filtering out already linked photos
///
/// Time convention: Dive times use wall-clock-as-UTC (e.g. a 10:00 AM local
/// dive is stored as DateTime.utc(_, _, _, 10, 0)). Photo times from the
/// device gallery are local DateTimes. All comparisons normalise both sides
/// to wall-clock-as-UTC so that only the displayed hour/minute matter, not
/// the underlying epoch.
class TripMediaScanner {
  static final _log = LoggerService.forClass(TripMediaScanner);

  static const Duration _photoLibraryTimezoneSlack = Duration(days: 1);
  static final Set<Duration> _fallbackTimezoneOffsets = {
    for (var hours = -12; hours <= 14; hours += 1) Duration(hours: hours),
  };

  /// Default pre-dive buffer time in minutes (mirrors [DivePhotoMatcher.preBuffer]).
  static const int defaultPreBufferMinutes = 30;

  /// Default post-dive buffer time in minutes (mirrors [DivePhotoMatcher.postBuffer]).
  static const int defaultPostBufferMinutes = 60;

  /// Default buffer time in minutes before dive boundaries.
  ///
  /// Kept for API compatibility. For matching, the post-dive buffer is wider
  /// (60 min) — see [defaultPostBufferMinutes].
  static const int defaultBufferMinutes = defaultPreBufferMinutes;

  /// Match a photo timestamp to a dive from a list of dives.
  ///
  /// Returns the dive if the photo was taken:
  /// - During the dive (between entry and exit time), or
  /// - Within [bufferMinutes] of the dive boundaries (before entry or after exit)
  ///
  /// If the photo matches multiple dives, returns the one with the closest
  /// time boundary. Exact matches (during dive) are preferred over buffer matches.
  ///
  /// Falls back to [Dive.dateTime] + [Dive.duration] if entry/exit times are not set.
  ///
  /// Returns null if no dive matches.
  @Deprecated(
    'Use DivePhotoMatcher.match() instead. This static helper is retained '
    'only for legacy test coverage; its symmetric 30-minute buffer differs '
    'from DivePhotoMatcher\'s asymmetric 30 pre / 60 post (per spec).',
  )
  static Dive? matchPhotoToDive(
    DateTime photoTime,
    List<Dive> dives, {
    int bufferMinutes = defaultBufferMinutes,
  }) {
    if (dives.isEmpty) {
      return null;
    }

    // Normalise photo time to wall-clock-as-UTC so epoch comparisons
    // work correctly against dive times (which are wall-clock-as-UTC).
    final normalizedPhotoTime = toWallClockUtc(photoTime);

    final bufferDuration = Duration(minutes: bufferMinutes);
    Dive? bestMatch;
    Duration? bestDistance;
    bool bestIsExact = false;

    for (final dive in dives) {
      final (rawEntry, rawExit) = diveBounds(dive);
      final entryTime = toWallClockUtc(rawEntry);
      final exitTime = toWallClockUtc(rawExit);

      // Check if photo is during the dive (exact match)
      final isDuring =
          !normalizedPhotoTime.isBefore(entryTime) &&
          !normalizedPhotoTime.isAfter(exitTime);

      if (isDuring) {
        // Calculate distance to nearest boundary for ranking
        final distanceToEntry = normalizedPhotoTime.difference(entryTime).abs();
        final distanceToExit = exitTime.difference(normalizedPhotoTime).abs();
        final distance = distanceToEntry < distanceToExit
            ? distanceToEntry
            : distanceToExit;

        if (bestMatch == null || !bestIsExact || distance < bestDistance!) {
          bestMatch = dive;
          bestDistance = distance;
          bestIsExact = true;
        }
        continue;
      }

      // If we already have an exact match, skip buffer checks
      if (bestIsExact) {
        continue;
      }

      // Check if photo is within buffer zone before entry
      final bufferedEntry = entryTime.subtract(bufferDuration);
      final isBeforeBuffer =
          !normalizedPhotoTime.isBefore(bufferedEntry) &&
          normalizedPhotoTime.isBefore(entryTime);

      if (isBeforeBuffer) {
        final distance = entryTime.difference(normalizedPhotoTime);
        if (bestMatch == null || distance < bestDistance!) {
          bestMatch = dive;
          bestDistance = distance;
        }
        continue;
      }

      // Check if photo is within buffer zone after exit
      final bufferedExit = exitTime.add(bufferDuration);
      final isAfterBuffer =
          normalizedPhotoTime.isAfter(exitTime) &&
          !normalizedPhotoTime.isAfter(bufferedExit);

      if (isAfterBuffer) {
        final distance = normalizedPhotoTime.difference(exitTime);
        if (bestMatch == null || distance < bestDistance!) {
          bestMatch = dive;
          bestDistance = distance;
        }
      }
    }

    return bestMatch;
  }

  /// Scan the device gallery for photos within a trip date range.
  ///
  /// [dives] - List of dives in the trip to match photos against.
  /// [tripStartDate] - Start of the trip (inclusive).
  /// [tripEndDate] - End of the trip (inclusive).
  /// [linked] - The trip's already-linked media rows; the assets they stand
  /// for on this device (per [linkedGalleryAssets]) are filtered out.
  /// [photoPickerService] - Service for accessing the photo gallery.
  ///
  /// Matching is delegated to [DivePhotoMatcher], which applies a 30-minute
  /// pre-dive buffer and a 60-minute post-dive buffer.
  ///
  /// Returns a [ScanResult] with matched and unmatched photos.
  /// Returns null if permission is denied.
  static Future<ScanResult?> scanGalleryForTrip({
    required List<Dive> dives,
    required DateTime tripStartDate,
    required DateTime tripEndDate,
    required List<MediaItem> linked,
    required LinkedGalleryAssets linkedGalleryAssets,
    required PhotoPickerService photoPickerService,
    Future<MediaSourceMetadata?> Function(AssetInfo asset)?
    assetMetadataResolver,
  }) async {
    // Request permission
    final permission = await photoPickerService.requestPermission();
    if (permission != PhotoPermissionStatus.authorized &&
        permission != PhotoPermissionStatus.limited) {
      return null;
    }

    // Trip dates are date-only values. Query the full selected calendar days
    // so photos taken later on the trip's final day are not excluded.
    //
    // Convert from wall-clock-as-UTC to local for photo_manager, which filters
    // by local device time.
    final tripWindowStart = toWallClockUtc(_startOfDay(tripStartDate));
    final tripWindowEnd = toWallClockUtc(_endOfDay(tripEndDate));
    final queryStart = wallClockUtcToLocal(
      tripWindowStart.subtract(_photoLibraryTimezoneSlack),
    );
    final queryEnd = wallClockUtcToLocal(
      tripWindowEnd.add(_photoLibraryTimezoneSlack),
    );

    // Build DiveBounds from each dive (normalised to wall-clock-as-UTC).
    final bounds = [for (final dive in dives) _boundsOf(dive)];

    final assets = await _assetsForTrip(
      photoPickerService: photoPickerService,
      queryStart: queryStart,
      queryEnd: queryEnd,
      bounds: bounds,
    );

    // Build lookup and ExtractedFile list for the matcher.
    final assetById = {for (final a in assets) a.id: a};
    // Candidate-aware, like [scanGalleryForDive]: a row linked on another
    // device carries that device's asset id (#885), and burst frames only
    // resolve by count against the assets actually returned.
    final newAssets = await linkedGalleryAssets.withoutLinked(
      candidates: assets,
      linked: linked,
    );

    final primaryExtractedById = <String, ExtractedFile>{};
    for (final asset in newAssets) {
      final extracted = _toExtractedFile(asset);
      final takenAt = extracted.metadata.takenAt;
      if (takenAt != null &&
          _isInTripWindowOrDiveBuffer(
            takenAt,
            tripWindowStart,
            tripWindowEnd,
            bounds,
          )) {
        primaryExtractedById[asset.id] = extracted;
      }
    }

    const matcher = DivePhotoMatcher();
    final primarySelection = matcher.match(
      files: primaryExtractedById.values.toList(),
      dives: bounds,
    );

    final primaryMatchedAssetIds = _matchedAssetIds(primarySelection);
    final locationTimezoneOffsets = _likelyTripTimezoneOffsets(dives);
    final timezoneOffsets = locationTimezoneOffsets.isEmpty
        ? _fallbackTimezoneOffsets
        : locationTimezoneOffsets;
    final sourceTimezoneOffsets = _fallbackTimezoneOffsets;
    final fallbackCandidates = newAssets
        .where((asset) => !primaryMatchedAssetIds.contains(asset.id))
        .where(
          (asset) => _couldMatchWithTimezoneShift(
            asset.createDateTime,
            bounds,
            timezoneOffsets,
            sourceTimezoneOffsets,
          ),
        )
        .toList();
    final fallbackExtractedById = await _loadExifFallbacks(
      assets: fallbackCandidates,
      tripWindowStart: tripWindowStart,
      tripWindowEnd: tripWindowEnd,
      bounds: bounds,
      assetMetadataResolver:
          assetMetadataResolver ??
          (asset) => readGalleryAssetMetadata(asset, photoPickerService),
    );
    final fallbackSelection = matcher.match(
      files: fallbackExtractedById.values.toList(),
      dives: bounds,
    );

    final selection = _mergeSelections(
      primarySelection: primarySelection,
      fallbackSelection: fallbackSelection,
    );
    _log.debug(
      'Trip media scan assets=${assets.length} new=${newAssets.length} '
      'primary=${primaryExtractedById.length} '
      'exifFallback=${fallbackExtractedById.length} '
      'matched=${selection.matched.values.fold<int>(0, (sum, files) => sum + files.length)} '
      'unmatched=${selection.unmatched.length}',
    );

    // Round-trip matched files back to AssetInfo via sourcePath == asset.id.
    // A photo dated by its EXIF goes on with that time rather than this
    // device's digits, or it would be stored and placed on the profile hours
    // from where it matched (#259).
    AssetInfo assetFor(ExtractedFile file) {
      final asset = assetById[file.sourcePath]!;
      final exifTime = fallbackExtractedById[file.sourcePath]?.metadata.takenAt;
      if (exifTime == null) return asset;
      return asset.copyWith(createDateTime: wallClockUtcToLocal(exifTime));
    }

    final diveById = {for (final d in dives) d.id: d};
    final Map<Dive, List<AssetInfo>> matchedByDive = {};
    for (final entry in selection.matched.entries) {
      final dive = diveById[entry.key];
      if (dive == null) continue;
      matchedByDive[dive] = entry.value.map(assetFor).toList();
    }

    final List<AssetInfo> unmatched = selection.unmatched
        .map(assetFor)
        .toList();

    final alreadyLinkedCount =
        assets.length - newAssets.length; // already filtered before matching

    return ScanResult(
      matchedByDive: matchedByDive,
      unmatched: unmatched,
      alreadyLinkedCount: alreadyLinkedCount,
      movable: _movable(linked, dives, bounds),
      tripHasDives: dives.isNotEmpty,
    );
  }

  /// The [linked] rows on the trip itself (no dive) that [DivePhotoMatcher]
  /// gives to one of [dives]: a dive logged after they were kept on the trip
  /// (issue #1746).
  static Map<Dive, List<MediaItem>> _movable(
    List<MediaItem> linked,
    List<Dive> dives,
    List<DiveBounds> bounds,
  ) {
    final tripRows = {
      for (final m in linked)
        if (m.diveId == null && m.tripId != null) m.id: m,
    };
    if (tripRows.isEmpty || dives.isEmpty) return const {};
    final selection = const DivePhotoMatcher().match(
      files: [
        for (final m in tripRows.values)
          ExtractedFile(
            sourcePath: m.id,
            file: File(m.id),
            metadata: MediaSourceMetadata(
              takenAt: toWallClockUtc(m.takenAt),
              mimeType: 'image/jpeg',
            ),
          ),
      ],
      dives: bounds,
    );
    final diveById = {for (final d in dives) d.id: d};
    return {
      for (final entry in selection.matched.entries)
        ?diveById[entry.key]: [
          for (final file in entry.value) tripRows[file.sourcePath]!,
        ],
    };
  }

  /// The gallery assets a trip scan matches against: the trip's own range,
  /// plus the window of any dive that falls outside it.
  ///
  /// A dive's window is read on its camera's clock (see [diveBounds]), so a
  /// camera on the wrong date puts it days from the trip, where the trip's
  /// range never looks (issue #4539). Each such dive gets a query of its own
  /// rather than a wider trip range: a camera a decade out would otherwise
  /// pull the whole library.
  static Future<List<AssetInfo>> _assetsForTrip({
    required PhotoPickerService photoPickerService,
    required DateTime queryStart,
    required DateTime queryEnd,
    required List<DiveBounds> bounds,
  }) async {
    final assets = await photoPickerService.getAssetsInDateRange(
      queryStart,
      queryEnd,
    );
    final tripStart = toWallClockUtc(queryStart);
    final tripEnd = toWallClockUtc(queryEnd);
    final outside = [
      for (final dive in bounds)
        (
          start: dive.entryTime.subtract(DivePhotoMatcher.preBuffer),
          end: dive.exitTime.add(DivePhotoMatcher.postBuffer),
        ),
    ].where((w) => w.start.isBefore(tripStart) || w.end.isAfter(tripEnd));
    if (outside.isEmpty) return assets;

    final byId = {for (final asset in assets) asset.id: asset};
    for (final window in outside) {
      final found = await photoPickerService.getAssetsInDateRange(
        wallClockUtcToLocal(window.start),
        wallClockUtcToLocal(window.end),
      );
      for (final asset in found) {
        byId.putIfAbsent(asset.id, () => asset);
      }
    }
    return byId.values.toList();
  }

  /// Scan the device gallery for photos near a single dive.
  ///
  /// Uses the dive's entry/exit times with [DivePhotoMatcher.preBuffer] before
  /// entry and [DivePhotoMatcher.postBuffer] after exit as the dive window that
  /// [DiveGalleryLookup] searches. Filters out photos the [linked] rows
  /// already stand for.
  ///
  /// [neighbours] are the dives near this one (see [neighboursOf]). A dive
  /// half an hour after this one sits inside its 60-minute post-buffer, so
  /// the window alone would take that dive's photos too (issue #5355). Each
  /// photo found is matched against this dive and its neighbours the way a
  /// trip scan matches it, and only the ones this dive wins are offered.
  /// [linked] should hold the neighbours' rows as well, so a photo already
  /// on one of them is never linked a second time. A file dialog's picks
  /// (no gallery to browse) are the diver's choice for this dive and are all
  /// kept.
  ///
  /// Returns a list of new [AssetInfo] found, or null if permission is denied.
  static Future<List<AssetInfo>?> scanGalleryForDive({
    required Dive dive,
    required List<MediaItem> linked,
    required LinkedGalleryAssets linkedGalleryAssets,
    required PhotoPickerService photoPickerService,
    List<Dive> neighbours = const [],
  }) async {
    final permission = await photoPickerService.requestPermission();
    if (permission != PhotoPermissionStatus.authorized &&
        permission != PhotoPermissionStatus.limited) {
      return null;
    }

    final (entryTime, exitTime) = diveBounds(dive);
    final rangeStart = entryTime.subtract(DivePhotoMatcher.preBuffer);
    final rangeEnd = exitTime.add(DivePhotoMatcher.postBuffer);

    final found = await DiveGalleryLookup.find(
      windowStart: rangeStart,
      windowEnd: rangeEnd,
      photoPickerService: photoPickerService,
    );
    final assets = photoPickerService.supportsGalleryBrowsing
        ? _matchingDive(dive, found, neighbours)
        : found;

    // Not a synced-id comparison: a row linked on another device carries
    // that device's asset id, so it would never match and the photo would
    // be offered (and imported) a second time (#885).
    return linkedGalleryAssets.withoutLinked(
      candidates: assets,
      linked: linked,
    );
  }

  /// The dives in [candidates], other than [dive] itself, whose match window
  /// (`[entry - preBuffer, exit + postBuffer]` on the camera clock, see
  /// [diveBounds]) overlaps [dive]'s: the dives a photo found for [dive]
  /// could belong to instead.
  ///
  /// Only logged dives of [dive]'s own diver count. A plan is never where a
  /// photo was taken, and a buddy's dive at the same time would otherwise
  /// split this dive's photos with it.
  static List<Dive> neighboursOf(Dive dive, Iterable<Dive> candidates) {
    final (entry, exit) = _matchWindow(dive);
    return [
      for (final other in candidates)
        if (other.id != dive.id &&
            !other.isPlanned &&
            other.diverId == dive.diverId)
          if (_matchWindow(other) case (
            final otherEntry,
            final otherExit,
          ) when !otherEntry.isAfter(exit) && !otherExit.isBefore(entry))
            other,
    ];
  }

  /// [dive]'s match window in wall-clock-as-UTC.
  static (DateTime, DateTime) _matchWindow(Dive dive) {
    final (entry, exit) = diveBounds(dive);
    return (
      toWallClockUtc(entry).subtract(DivePhotoMatcher.preBuffer),
      toWallClockUtc(exit).add(DivePhotoMatcher.postBuffer),
    );
  }

  /// The [assets] that [DivePhotoMatcher] gives to [dive] rather than to one
  /// of [neighbours].
  static List<AssetInfo> _matchingDive(
    Dive dive,
    List<AssetInfo> assets,
    List<Dive> neighbours,
  ) {
    final others = [
      for (final other in neighbours)
        if (other.id != dive.id) other,
    ];
    if (others.isEmpty || assets.isEmpty) return assets;
    final selection = const DivePhotoMatcher().match(
      files: [for (final asset in assets) _toExtractedFile(asset)],
      dives: [
        for (final d in [dive, ...others]) _boundsOf(d),
      ],
    );
    final ours = {
      for (final file in selection.matched[dive.id] ?? const <ExtractedFile>[])
        file.sourcePath,
    };
    return [
      for (final asset in assets)
        if (ours.contains(asset.id)) asset,
    ];
  }

  /// [dive]'s [DiveBounds] in wall-clock-as-UTC, as the trip scan builds it.
  static DiveBounds _boundsOf(Dive dive) {
    final (entry, exit) = diveBounds(dive);
    return DiveBounds(
      diveId: dive.id,
      entryTime: toWallClockUtc(entry),
      exitTime: toWallClockUtc(exit),
    );
  }

  /// Get the effective entry and exit times for a dive.
  ///
  /// Falls back to dateTime and dateTime + duration if entry/exit times not set.
  ///
  /// The window is the dive's as its camera reads it: moved by the dive's
  /// media time shift, so media is matched on the clock it is later placed
  /// by (issue #4539).
  static (DateTime, DateTime) diveBounds(Dive dive) {
    final entryTime = dive.entryTime ?? dive.dateTime;
    final exitTime =
        dive.exitTime ??
        (dive.effectiveRuntime != null
            ? dive.dateTime.add(dive.effectiveRuntime!)
            : dive.dateTime.add(const Duration(minutes: 60)));
    return (
      DiveMediaClock.onCameraClock(dive, entryTime),
      DiveMediaClock.onCameraClock(dive, exitTime),
    );
  }

  /// Convert a local [DateTime] to wall-clock-as-UTC by preserving the
  /// year/month/day/hour/minute/second components and setting isUtc = true.
  ///
  /// If the value is already UTC it is returned unchanged.
  /// This is used to normalise photo timestamps (local) so they can be
  /// compared against dive times (wall-clock-as-UTC).
  static DateTime toWallClockUtc(DateTime dt) {
    if (dt.isUtc) return dt;
    return DateTime.utc(
      dt.year,
      dt.month,
      dt.day,
      dt.hour,
      dt.minute,
      dt.second,
      dt.millisecond,
      dt.microsecond,
    );
  }

  /// Convert a wall-clock-as-UTC [DateTime] to a local [DateTime] by
  /// preserving the year/month/day/hour/minute/second components.
  ///
  /// If the value is already local it is returned unchanged.
  /// This is used when passing dive time bounds to the photo gallery API,
  /// which expects local DateTimes.
  static DateTime wallClockUtcToLocal(DateTime dt) {
    if (!dt.isUtc) return dt;
    return DateTime(
      dt.year,
      dt.month,
      dt.day,
      dt.hour,
      dt.minute,
      dt.second,
      dt.millisecond,
      dt.microsecond,
    );
  }

  static DateTime _startOfDay(DateTime dt) => dt.isUtc
      ? DateTime.utc(dt.year, dt.month, dt.day)
      : DateTime(dt.year, dt.month, dt.day);

  static DateTime _endOfDay(DateTime dt) {
    final nextDay = dt.isUtc
        ? DateTime.utc(dt.year, dt.month, dt.day + 1)
        : DateTime(dt.year, dt.month, dt.day + 1);
    return nextDay.subtract(const Duration(microseconds: 1));
  }

  static bool _isInRange(DateTime value, DateTime start, DateTime end) =>
      !value.isBefore(start) && !value.isAfter(end);

  static bool _isInTripWindowOrDiveBuffer(
    DateTime value,
    DateTime tripWindowStart,
    DateTime tripWindowEnd,
    List<DiveBounds> bounds,
  ) {
    if (_isInRange(value, tripWindowStart, tripWindowEnd)) {
      return true;
    }
    return _isInAnyDiveBuffer(value, bounds);
  }

  static bool _isInAnyDiveBuffer(DateTime value, List<DiveBounds> bounds) {
    for (final dive in bounds) {
      final earliest = dive.entryTime.subtract(DivePhotoMatcher.preBuffer);
      final latest = dive.exitTime.add(DivePhotoMatcher.postBuffer);
      if (_isInRange(value, earliest, latest)) {
        return true;
      }
    }
    return false;
  }

  static bool _couldMatchWithTimezoneShift(
    DateTime assetTime,
    List<DiveBounds> bounds,
    Set<Duration> likelyTimezoneOffsets,
    Set<Duration> sourceTimezoneOffsets,
  ) {
    if (likelyTimezoneOffsets.isEmpty || sourceTimezoneOffsets.isEmpty) {
      return false;
    }

    final assetWallClock = toWallClockUtc(assetTime);
    for (final tripOffset in likelyTimezoneOffsets) {
      for (final sourceOffset in sourceTimezoneOffsets) {
        final shiftedAssetTime = assetWallClock.add(tripOffset - sourceOffset);
        if (_isInAnyDiveBuffer(shiftedAssetTime, bounds)) {
          return true;
        }
      }
    }
    return false;
  }

  static Set<Duration> _likelyTripTimezoneOffsets(List<Dive> dives) {
    final offsets = <Duration>{};
    for (final dive in dives) {
      final longitude =
          dive.entryLocation?.longitude ??
          dive.exitLocation?.longitude ??
          dive.site?.location?.longitude;
      if (longitude == null) continue;
      final hours = (longitude / 15).round().clamp(-12, 14).toInt();
      offsets.add(Duration(hours: hours));
    }
    return offsets;
  }

  static Set<String> _matchedAssetIds(MatchedSelection selection) => selection
      .matched
      .values
      .expand((files) => files)
      .map((file) => file.sourcePath)
      .toSet();

  static Future<Map<String, ExtractedFile>> _loadExifFallbacks({
    required List<AssetInfo> assets,
    required DateTime tripWindowStart,
    required DateTime tripWindowEnd,
    required List<DiveBounds> bounds,
    required Future<MediaSourceMetadata?> Function(AssetInfo asset)
    assetMetadataResolver,
  }) async {
    final extractedById = <String, ExtractedFile>{};
    for (final asset in assets) {
      final metadata = await assetMetadataResolver(asset);
      final takenAt = metadata?.takenAt;
      if (metadata == null ||
          takenAt == null ||
          metadata.takenAtSource == TakenAtSource.fileModifiedTime ||
          !_isInTripWindowOrDiveBuffer(
            takenAt,
            tripWindowStart,
            tripWindowEnd,
            bounds,
          )) {
        continue;
      }
      extractedById[asset.id] = ExtractedFile(
        sourcePath: asset.id,
        file: File(asset.id),
        metadata: MediaSourceMetadata(
          takenAt: takenAt,
          latitude: metadata.latitude ?? asset.latitude,
          longitude: metadata.longitude ?? asset.longitude,
          width: metadata.width ?? asset.width,
          height: metadata.height ?? asset.height,
          durationSeconds: metadata.durationSeconds ?? asset.durationSeconds,
          mimeType: metadata.mimeType,
        ),
      );
    }
    return extractedById;
  }

  static MatchedSelection _mergeSelections({
    required MatchedSelection primarySelection,
    required MatchedSelection fallbackSelection,
  }) {
    final fallbackMatchedAssetIds = _matchedAssetIds(fallbackSelection);
    final matched = <String, List<ExtractedFile>>{};
    for (final entry in primarySelection.matched.entries) {
      matched[entry.key] = [...entry.value];
    }
    for (final entry in fallbackSelection.matched.entries) {
      matched.putIfAbsent(entry.key, () => []).addAll(entry.value);
    }

    final unmatchedById = <String, ExtractedFile>{};
    for (final file in primarySelection.unmatched) {
      if (!fallbackMatchedAssetIds.contains(file.sourcePath)) {
        unmatchedById[file.sourcePath] = file;
      }
    }
    for (final file in fallbackSelection.unmatched) {
      unmatchedById.putIfAbsent(file.sourcePath, () => file);
    }

    return MatchedSelection(
      matched: matched,
      unmatched: unmatchedById.values.toList(),
    );
  }

  /// Convert an [AssetInfo] to an [ExtractedFile] for use with [DivePhotoMatcher].
  ///
  /// The [sourcePath] is set to [AssetInfo.id] so that the round-trip lookup
  /// works via [assetById]. The [File] handle is synthetic and not read by
  /// the matcher (only [metadata.takenAt] is consumed). The [createDateTime]
  /// is normalised to wall-clock-as-UTC so it compares correctly against dive
  /// times stored in the same convention.
  static ExtractedFile _toExtractedFile(AssetInfo asset) => ExtractedFile(
    sourcePath: asset.id,
    file: File(asset.id),
    metadata: MediaSourceMetadata(
      takenAt: toWallClockUtc(asset.createDateTime),
      latitude: asset.latitude,
      longitude: asset.longitude,
      width: asset.width,
      height: asset.height,
      durationSeconds: asset.durationSeconds,
      mimeType: 'image/jpeg',
    ),
  );
}
