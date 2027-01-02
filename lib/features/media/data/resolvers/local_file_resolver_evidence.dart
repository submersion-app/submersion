part of 'local_file_resolver.dart';

/// How hard to look at a row's original.
enum _Look {
  /// Hand back the file, reading it whole where only a read reaches it.
  read,

  /// Settle whether it is there and opens, through every pointer the row
  /// has, reading nothing.
  check,

  /// A stat and an open by its path at most. What only a bookmark or content
  /// URI could reach is left unsettled.
  glance,
}

/// What each of a row's pointers said when it failed (issue #5589).
class _Evidence {
  ({String path, LocalFailure failure})? path;
  LocalFailure? uriFailure;

  /// `again` opens the file once more through the bookmark, without reading.
  ({
    LocalFailure failure,
    BookmarkPlace? place,
    Future<LocalFailure?> Function() again,
  })?
  bookmark;
}

/// The one place that decides what a failed look at a local file means: the
/// tile, the viewer, `verify` and `probe` all end here, so they cannot
/// disagree about a file.
extension _FileEvidence on LocalFileResolver {
  /// The error opening [path] gives, or null when it opens.
  Future<FileSystemException?> _openError(String path) async {
    try {
      await _openFile(path);
      return null;
    } on FileSystemException catch (e) {
      return e;
    }
  }

  Future<LocalFailure?> _pathFailure(String path) async {
    final error = await _openError(path);
    return error == null ? null : localFailureOf(error);
  }

  Future<LocalFailure?> _bookmarkFailure(Uint8List blob) async {
    try {
      await _platform.checkBookmark(blob);
      return null;
    } on Object catch (e) {
      return localFailureOf(e);
    }
  }

  /// What a row reads as once every pointer it has failed.
  ///
  /// `notFound` only when each of them says there is no such file and that is
  /// confirmed: it is the one answer that marks the row missing, and the mark
  /// syncs. A pointer that failed any other way settles it as inconclusive,
  /// so nothing is confirmed that could not change the answer.
  ///
  /// A row with no pointer left at all (its bookmark is gone from secure
  /// storage) is `notFound` too: only relinking brings it back, and the
  /// Missing view is where that is offered.
  Future<UnavailableData> _conclude(_Evidence evidence) async {
    final failures = {
      ?evidence.path?.failure,
      ?evidence.uriFailure,
      ?evidence.bookmark?.failure,
    };
    if (_volumeAway(evidence.bookmark?.place)) {
      return const UnavailableData(kind: UnavailableKind.volumeOffline);
    }
    if (failures.contains(LocalFailure.denied)) {
      return const UnavailableData(
        kind: UnavailableKind.accessDenied,
        deniedFile: true,
      );
    }
    if (failures.contains(LocalFailure.other)) {
      return const UnavailableData(kind: UnavailableKind.networkError);
    }
    final path = await _confirmPath(evidence);
    if (path != UnavailableKind.notFound) return UnavailableData(kind: path);
    return UnavailableData(kind: await _confirmBookmark(evidence));
  }

  bool _volumeAway(BookmarkPlace? place) =>
      place != null &&
      place.mounted == false &&
      !place.onSystemVolume(isIOS: HostPlatform.isIOS);

  Future<UnavailableKind> _confirmPath(_Evidence evidence) async {
    final path = evidence.path?.path;
    if (path == null) return UnavailableKind.notFound;
    final root = _volumes.volumeRootOf(path);
    final place = evidence.bookmark?.place;
    return _missingCheck.confirm(
      path,
      root: root,
      // The bookmark's word on the volume holds for the path on it.
      rootMounted: place != null && place.volumePath == root
          ? place.mounted
          : null,
      again: () => _pathFailure(path),
    );
  }

  Future<UnavailableKind> _confirmBookmark(_Evidence evidence) async {
    final bookmark = evidence.bookmark;
    if (bookmark == null) return UnavailableKind.notFound;
    final place = bookmark.place;
    if (place != null && place.onSystemVolume(isIOS: HostPlatform.isIOS)) {
      return UnavailableKind.notFound;
    }
    final path = place?.path;
    final root =
        place?.volumePath ??
        (path == null ? null : _volumes.volumeRootOf(path));
    // It does not say where the file was, so nothing can be asked.
    if (path == null || root == null) return UnavailableKind.networkError;
    return _missingCheck.confirm(
      path,
      root: root,
      rootMounted: place?.mounted,
      again: bookmark.again,
    );
  }

  /// [kind] as a [VerifyResult]. Only `notFound` there marks a row missing.
  VerifyResult _verdictFor(MediaItem item, UnavailableKind kind) {
    final path = item.localPath ?? item.filePath;
    return switch (kind) {
      UnavailableKind.notFound => VerifyResult.notFound,
      UnavailableKind.volumeOffline => VerifyResult.volumeOffline,
      // Only the photo library gives it.
      UnavailableKind.keptAsThumbnail => VerifyResult.keptAsThumbnail,
      // Another device's file: a reachability fact about this device, not a
      // finding about the bytes.
      UnavailableKind.fromOtherDevice => VerifyResult.fromOtherDevice,
      // A file at a path that will not open is there, and a new grant brings
      // it back. A lost read grant on a content URI or a bookmark says less.
      UnavailableKind.accessDenied =>
        path != null && path.isNotEmpty
            ? VerifyResult.transientError
            : VerifyResult.accessDenied,
      // "Still fetching" is about time, not about whether the file is there:
      // a share that was slow during a sweep must not mark its library
      // missing. A connection problem says as little.
      UnavailableKind.stillFetching ||
      UnavailableKind.networkError ||
      UnavailableKind.unauthenticated ||
      UnavailableKind.signInRequired => VerifyResult.transientError,
    };
  }
}
