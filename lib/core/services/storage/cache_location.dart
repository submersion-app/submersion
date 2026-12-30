import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/services/logger_service.dart';

const _log = LoggerService('cacheLocation');

const _appDir = 'Submersion';
const _mediaCacheDir = 'media_cache';
const _mediaPoolDirs = ['thumbs', 'originals', 'renditions'];
const _videoThumbnailsDir = 'video_thumbnails';
const _pdfThumbnailsDir = 'pdf_thumbnails';
const _networkVideosDir = 'network_videos';
const _scanVideosDir = 'scan_videos';
const _mediaKeptDir = 'media_kept';
const _lakeTilesDir = 'lake_tiles';
const _lakeOfflineDir = 'lake_offline';
const _lakePackDir = 'lake_pack';

/// Where this device keeps what it can make or fetch again, as against what
/// it is still working on.
///
/// On iOS and Android the regenerable caches live in the OS cache directory
/// (issue #3341), so Android's "Clear cache" removes them, iOS can reclaim them
/// when short of space, and neither goes into a device backup. On desktop there
/// is no system "clear cache", so everything stays in application support,
/// where users would look.
///
/// The media cache's staging and transcode scratch stays in application support
/// everywhere: an upload in flight, or a finished video transcode waiting on a
/// retry, must not be left to the OS to delete. Both directories share a volume
/// on a phone, so a staged file still moves into a pool with a rename.
class CacheLocation {
  const CacheLocation({
    required Directory regenerableBase,
    required Directory supportBase,
    required this.osManagesCaches,
  }) : _regenerableBase = regenerableBase,
       _supportBase = supportBase;

  final Directory _regenerableBase;
  final Directory _supportBase;

  /// Whether the OS may empty the regenerable caches on its own.
  final bool osManagesCaches;

  /// Holds the thumbnail, original and rendition pools.
  Directory get mediaPools => _in(_regenerableBase, _mediaCacheDir);

  /// Holds the media cache's staging and transcode directories.
  Directory get mediaScratch => _in(_supportBase, _mediaCacheDir);

  Directory get mediaStaging => _in(mediaScratch, 'staging');

  Directory get mediaTranscode => _in(mediaScratch, 'transcode');

  Directory get videoThumbnails => _in(_regenerableBase, _videoThumbnailsDir);

  Directory get pdfThumbnails => _in(_regenerableBase, _pdfThumbnailsDir);

  /// Videos downloaded from a network source (a shared album, a video link)
  /// so the player can open them as files: a player cannot send the
  /// session a share wants. Regenerable, and bounded by its own cache.
  Directory get networkVideos => _in(_regenerableBase, _networkVideosDir);

  /// Videos a species scan downloaded from a photo service (an Immich
  /// video) to read frames from. Regenerable, and emptied by each run.
  Directory get scanVideos => _in(_regenerableBase, _scanVideosDir);

  /// Offline copies the diver asked this device to keep (issue #5443).
  ///
  /// In application support on every platform, never in the OS cache
  /// directory: the OS may empty that, and these copies are what plays with
  /// no connection. Excluded from device backups by the kept copy store.
  Directory get mediaKept => _in(_supportBase, _mediaKeptDir);

  /// Lake pack tiles fetched over the network (issue #1511): regenerable,
  /// bounded by the tile cache's own budget.
  Directory get lakeTiles => _in(_regenerableBase, _lakeTilesDir);

  /// Whole lake archives the diver downloaded for offline use (issue #1511):
  /// in application support, so the OS does not empty them, and excluded
  /// from device backups by the offline store.
  Directory get lakeOffline => _in(_supportBase, _lakeOfflineDir);

  /// The lake pack's manifest and outlines as last fetched (issue #1511), so
  /// its coverage is known at once on the next launch: in application
  /// support, where the OS does not empty it, and excluded from device
  /// backups by the store's provider. 15 MB in December 2026.
  Directory get lakePack => _in(_supportBase, _lakePackDir);

  Directory _in(Directory base, String name) =>
      Directory(p.join(base.path, name));

  /// Each regenerable directory's place in application support, paired with
  /// where it lives now.
  Iterable<(Directory, Directory)> get _moves sync* {
    for (final pool in _mediaPoolDirs) {
      yield (
        Directory(p.join(mediaScratch.path, pool)),
        Directory(p.join(mediaPools.path, pool)),
      );
    }
    yield (_in(_supportBase, _videoThumbnailsDir), videoThumbnails);
    yield (_in(_supportBase, _pdfThumbnailsDir), pdfThumbnails);
  }
}

/// The location for a platform where the OS does or does not manage caches.
Future<CacheLocation> resolveCacheLocation({
  required bool osManagesCaches,
  required Future<Directory> Function() cacheDirectory,
  required Future<Directory> Function() supportDirectory,
}) async {
  final support = Directory(p.join((await supportDirectory()).path, _appDir));
  return CacheLocation(
    regenerableBase: osManagesCaches
        ? Directory(p.join((await cacheDirectory()).path, _appDir))
        : support,
    supportBase: support,
    osManagesCaches: osManagesCaches,
  );
}

/// Moves regenerable caches out of application support, where every build
/// before issue #3341 kept them, and returns those it could not move.
///
/// A rename rather than a delete, since it costs one call per directory and
/// spares the diver regenerating thumbnails or downloading originals again. The
/// index stays valid because its paths are relative to the pool root.
///
/// Finds nothing to do on every launch after the first.
Future<List<Directory>> moveCachesToOsDirectory(CacheLocation location) async {
  if (!location.osManagesCaches) return const [];
  final leftovers = <Directory>[];
  for (final (from, to) in location._moves) {
    try {
      if (!await from.exists()) continue;
      await to.parent.create(recursive: true);
      await from.rename(to.path);
    } on FileSystemException catch (e) {
      _log.warning('Could not move "${from.path}"', error: e);
      leftovers.add(from);
    }
  }
  return leftovers;
}

/// Deletes caches that could not be moved. Everything in them can be made
/// again, and left in place they would go on being backed up.
///
/// Never throws. A directory that survives is found again next launch.
Future<void> deleteLeftoverCaches(List<Directory> leftovers) async {
  for (final directory in leftovers) {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException catch (e) {
      _log.warning('Could not delete "${directory.path}"', error: e);
    }
  }
}

/// How a [cacheLocation] lookup ended: a location, or what went wrong.
typedef _Lookup = ({
  CacheLocation? location,
  Object? error,
  StackTrace? stackTrace,
});

Future<_Lookup>? _lookup;

/// This platform's [CacheLocation], with any old caches already moved.
///
/// The move happens here so it finishes before any caller has a path, which
/// means nothing can write to the new location first. Leftovers are deleted
/// without waiting, because a recursive delete of a large pool is slow and a
/// grid tile may be waiting on this lookup.
///
/// Memoized for the process. Several call sites resolve this, each one a
/// platform channel round trip for a path that does not change while the
/// process lives. A failed lookup is deliberately not cached, so the next
/// caller retries rather than inheriting a permanent failure from one bad
/// moment at boot.
///
/// The lookup runs in the root zone because the memo outlives whoever asked
/// first. A grid tile in a widget test can be that caller, and a test can end
/// with the answer on its way: tied to that test's fake zone, the future would
/// never complete and every later caller in the isolate would hang.
///
/// A failure comes back as a value and is rethrown here, in the caller's zone,
/// because a rejected future does not cross into another error zone: it would
/// surface as an uncaught error instead of reaching the caller.
Future<CacheLocation> cacheLocation() async {
  final lookup = await (_lookup ??= Zone.root.run<Future<_Lookup>>(
    _lookUpOnce,
  ));
  final location = lookup.location;
  if (location != null) return location;
  Error.throwWithStackTrace(lookup.error!, lookup.stackTrace!);
}

Future<_Lookup> _lookUpOnce() async {
  try {
    return (location: await _resolveAndMove(), error: null, stackTrace: null);
  } catch (error, stackTrace) {
    _lookup = null;
    return (location: null, error: error, stackTrace: stackTrace);
  }
}

Future<CacheLocation> _resolveAndMove() async {
  final location = await resolveCacheLocation(
    osManagesCaches: HostPlatform.isIOS || HostPlatform.isAndroid,
    cacheDirectory: getApplicationCacheDirectory,
    supportDirectory: getApplicationSupportDirectory,
  );
  unawaited(deleteLeftoverCaches(await moveCachesToOsDirectory(location)));
  return location;
}

/// Drops the memoized [cacheLocation], so a test that overrides the
/// path_provider platform channel is not served another test's directory.
@visibleForTesting
void resetCacheLocationForTesting() => _lookup = null;
