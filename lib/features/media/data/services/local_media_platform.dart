import 'package:flutter/services.dart';

import 'package:submersion/core/platform/host_platform.dart';

/// Result of a successful bookmark resolution. The [bookmarkRef] is a
/// session-local key that callers must pass to [LocalMediaPlatform.releaseBookmark]
/// when done reading the file.
class ResolvedBookmark {
  final String bookmarkRef;
  final String filePath;
  final bool stale;

  /// A fresh bookmark for [filePath], minted while access was held, when
  /// the stored one resolved [stale] (issue #5502). The caller stores it in
  /// place of the old one; null when the bookmark was not stale or the
  /// native side could not mint one.
  final Uint8List? refreshedBookmark;

  const ResolvedBookmark({
    required this.bookmarkRef,
    required this.filePath,
    required this.stale,
    this.refreshedBookmark,
  });
}

/// A bookmarked file's bytes, read in one native call, and a fresh bookmark
/// when the stored one resolved stale (issue #5502): see
/// [ResolvedBookmark.refreshedBookmark].
class BookmarkedBytes {
  const BookmarkedBytes(this.bytes, {this.refreshedBookmark});

  final Uint8List bytes;
  final Uint8List? refreshedBookmark;
}

/// A bookmarked file that resolved but did not read, carrying the fresh
/// bookmark the native side minted for it when the stored one was stale, so
/// a failed read still repairs the link (issue #5502).
class BookmarkReadFailure implements Exception {
  const BookmarkReadFailure(this.cause, {this.refreshedBookmark});

  final Object cause;
  final Uint8List? refreshedBookmark;

  @override
  String toString() => 'BookmarkReadFailure: $cause';
}

/// Dart wrapper around the platform-channel for security-scoped bookmarks
/// (iOS / macOS) and persistable URI permissions (Android).
///
/// Used by Phase 2's `LocalFileResolver` to round-trip filesystem media
/// references that would otherwise become inaccessible after the app
/// relaunches (iOS sandbox) or the user revokes permissions (Android).
class LocalMediaPlatform {
  static const _channel = MethodChannel('com.submersion.app/local_media');

  /// iOS / macOS only. Creates a security-scoped bookmark for [filePath]
  /// and returns the raw bookmark blob. Callers store this in the keychain
  /// (via flutter_secure_storage) and pass it back to [resolveBookmark]
  /// when they need to read the file.
  Future<Uint8List> createBookmark(String filePath) async {
    if (!HostPlatform.isIOS && !HostPlatform.isMacOS) {
      throw UnsupportedError('createBookmark is only supported on iOS / macOS');
    }
    // coverage:ignore-start
    final result = await _channel.invokeMethod<Uint8List>('createBookmark', {
      'filePath': filePath,
    });
    if (result == null) {
      throw StateError('createBookmark returned null');
    }
    return result;
    // coverage:ignore-end
  }

  /// iOS / macOS only. Starts security-scoped resource access for the given
  /// bookmark blob and returns a [ResolvedBookmark] containing the session
  /// ref + the resolved file path. Callers MUST invoke [releaseBookmark]
  /// when done.
  ///
  /// [mayMount] false resolves without mounting the volume the file is on
  /// (macOS): a bookmark to a file on an unmounted network share then fails
  /// rather than mounting the share. For reads the diver did not ask for
  /// (issue #5546); opening a video they chose may mount it.
  Future<ResolvedBookmark> resolveBookmark(
    Uint8List blob, {
    bool mayMount = true,
  }) async {
    if (!HostPlatform.isIOS && !HostPlatform.isMacOS) {
      throw UnsupportedError(
        'resolveBookmark is only supported on iOS / macOS',
      );
    }
    // coverage:ignore-start
    final r = await _channel.invokeMapMethod<String, dynamic>(
      'resolveBookmark',
      {'bookmarkBlob': blob, 'mayMount': mayMount},
    );
    if (r == null) throw StateError('resolveBookmark returned null');
    return ResolvedBookmark(
      bookmarkRef: r['bookmarkRef'] as String,
      filePath: r['filePath'] as String,
      stale: (r['stale'] as bool?) ?? false,
      refreshedBookmark: r['refreshedBookmark'] as Uint8List?,
    );
    // coverage:ignore-end
  }

  /// Releases the security-scoped resource access started by [resolveBookmark].
  /// Safe to call on any platform; no-ops on Android.
  Future<void> releaseBookmark(String bookmarkRef) async {
    if (!HostPlatform.isIOS && !HostPlatform.isMacOS) return;
    // coverage:ignore-start
    await _channel.invokeMethod<void>('releaseBookmark', {
      'bookmarkRef': bookmarkRef,
    });
    // coverage:ignore-end
  }

  /// iOS / macOS only. Releases every security-scoped URL the native handler
  /// is currently holding. Use on logout / app-teardown flows so dangling
  /// `startAccessingSecurityScopedResource()` calls don't leak for the rest
  /// of the process lifetime.
  Future<void> releaseAllBookmarks() async {
    if (!HostPlatform.isIOS && !HostPlatform.isMacOS) return;
    // coverage:ignore-line
    await _channel.invokeMethod<void>('releaseAllBookmarks');
  }

  /// Whether [ref] is an Android SAF content URI — the only kind of
  /// reference [takePersistableUri] can persist.
  ///
  /// Worth a named predicate because the obvious candidate is wrong:
  /// file_picker's `PlatformFile.path` on Android is a copy the plugin made
  /// under `<cacheDir>/file_picker/`, and passing it to
  /// `takePersistableUriPermission` throws PERMISSION_DENIED (issue #1002).
  /// The content URI arrives separately, in `PlatformFile.identifier`.
  static bool isPersistableUri(String? ref) =>
      ref != null && ref.startsWith('content://');

  /// Android only. Calls `ContentResolver.takePersistableUriPermission` and
  /// returns the URI string itself (which becomes the bookmarkRef stored in
  /// the [MediaItem.bookmarkRef] column).
  Future<String> takePersistableUri(String uri) async {
    if (!HostPlatform.isAndroid) {
      throw UnsupportedError('takePersistableUri is only supported on Android');
    }
    // coverage:ignore-start
    final r = await _channel.invokeMethod<String>('takePersistableUri', {
      'uri': uri,
    });
    if (r == null) throw StateError('takePersistableUri returned null');
    return r;
    // coverage:ignore-end
  }

  /// Android only. Releases a previously persistable URI permission.
  Future<void> releasePersistableUri(String uri) async {
    if (!HostPlatform.isAndroid) return;
    // coverage:ignore-start
    await _channel.invokeMethod<void>(
      'releaseBookmark', // Android-side handler reuses this method name
      {'bookmarkRef': uri},
    );
    // coverage:ignore-end
  }

  /// Android only. Lists all persisted URI permissions (used by the Settings
  /// page to show the user's URI budget — Android caps at 128 per app).
  Future<List<String>> listPersistedUris() async {
    if (!HostPlatform.isAndroid) return const [];
    // coverage:ignore-start
    final r = await _channel.invokeListMethod<String>('listPersistedUris');
    return r ?? const [];
    // coverage:ignore-end
  }

  /// iOS / macOS only. Reads the bytes of a previously-stored bookmark.
  ///
  /// [bookmarkBlob] is the raw bookmark data — callers retrieve it from
  /// `LocalBookmarkStorage`. The native side resolves the bookmark, starts
  /// security-scoped resource access, reads the file, releases access, and
  /// returns the bytes, with a fresh bookmark when the stored one resolved
  /// stale.
  ///
  /// On Android use [readUriBytes] instead — Android URIs don't go through
  /// the bookmark API.
  Future<BookmarkedBytes> readBookmarkBytes(Uint8List bookmarkBlob) async {
    if (!HostPlatform.isIOS && !HostPlatform.isMacOS) {
      // coverage:ignore-start
      // UnsupportedError throw — exercised by
      // local_media_platform_linux_test.dart on Linux CI hosts; on the
      // macOS dev host this branch is unreachable.
      throw UnsupportedError(
        'readBookmarkBytes is only supported on iOS / macOS',
      );
      // coverage:ignore-end
    }
    // coverage:ignore-start
    final Map<String, dynamic>? result;
    try {
      result = await _channel.invokeMapMethod<String, dynamic>(
        'readBookmarkBytes',
        {'bookmarkBlob': bookmarkBlob},
      );
    } on PlatformException catch (e) {
      // A stale bookmark that resolved but did not read still comes back
      // with its fresh replacement, in the error's details.
      final details = e.details;
      final refreshed = details is Map ? details['refreshedBookmark'] : null;
      if (refreshed is Uint8List) {
        throw BookmarkReadFailure(e, refreshedBookmark: refreshed);
      }
      rethrow;
    }
    final bytes = result?['bytes'] as Uint8List?;
    if (bytes == null) throw StateError('readBookmarkBytes returned no bytes');
    return BookmarkedBytes(
      bytes,
      refreshedBookmark: result?['refreshedBookmark'] as Uint8List?,
    );
    // coverage:ignore-end
  }

  /// iOS / macOS only. Completes when the bookmarked file is there and may be
  /// read, and throws as [readBookmarkBytes] does when not. Opens and closes
  /// the file without reading it, and never mounts its volume.
  Future<void> checkBookmark(Uint8List bookmarkBlob) async {
    if (!HostPlatform.isIOS && !HostPlatform.isMacOS) {
      throw UnsupportedError('checkBookmark is only supported on iOS / macOS');
    }
    // coverage:ignore-start
    await _channel.invokeMethod<void>('checkBookmark', {
      'bookmarkBlob': bookmarkBlob,
    });
    // coverage:ignore-end
  }

  /// Android only. Reads the bytes of a persisted content URI via
  /// `ContentResolver.openInputStream`.
  ///
  /// On iOS / macOS use [readBookmarkBytes] instead — those platforms use
  /// the security-scoped bookmark API.
  Future<Uint8List> readUriBytes(String uri) async {
    if (!HostPlatform.isAndroid) {
      throw UnsupportedError('readUriBytes is only supported on Android');
    }
    // coverage:ignore-start
    final result = await _channel.invokeMethod<Uint8List>('readUriBytes', {
      'uri': uri,
    });
    if (result == null) throw StateError('readUriBytes returned null');
    return result;
    // coverage:ignore-end
  }

  /// Android only. Completes when the content URI is there and may be read,
  /// and throws as [readUriBytes] does when not. Opens and closes it without
  /// reading, and only on the device's own storage: opening a cloud
  /// provider's document would download it.
  Future<void> checkUri(String uri) async {
    if (!HostPlatform.isAndroid) {
      throw UnsupportedError('checkUri is only supported on Android');
    }
    // coverage:ignore-start
    await _channel.invokeMethod<void>('checkUri', {'uri': uri});
    // coverage:ignore-end
  }

  /// Desktop only (macOS / Windows / Linux). Asks the OS to generate a poster
  /// frame for a local video and returns encoded image bytes (JPEG/PNG), or
  /// null when the platform has no implementation, the native side fails, or
  /// no thumbnailer is available.
  ///
  /// Pass [path] for non-sandboxed platforms (Windows/Linux) and
  /// [bookmarkBlob] for sandboxed macOS (the native side resolves the bookmark
  /// and manages security-scoped access). Passing both is safe; the handler
  /// uses whichever it needs.
  Future<Uint8List?> generateVideoThumbnail({
    String? path,
    Uint8List? bookmarkBlob,
    required int maxDimension,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('generateVideoThumbnail', {
        'path': path,
        'bookmarkBlob': bookmarkBlob,
        'maxDimension': maxDimension,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
