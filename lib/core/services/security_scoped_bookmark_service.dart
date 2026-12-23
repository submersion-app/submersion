import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/host_platform.dart';

/// Service for managing security-scoped bookmarks on macOS and iOS.
///
/// Security-scoped bookmarks allow sandboxed apps to persist access
/// to user-selected folders across app restarts. Without these bookmarks,
/// the sandbox revokes folder access when the app quits.
///
/// On iOS, this is essential for accessing iCloud Drive folders or other
/// document provider locations that the user has selected.
///
/// This service is a no-op on non-Apple platforms.
class SecurityScopedBookmarkService {
  static const _channel = MethodChannel(
    'app.submersion/security_scoped_bookmark',
  );

  /// Test seam overriding the platform-support check. Production leaves null
  /// so the real `Platform` check is used. Mirrors
  /// `BackupBookmarkService.debugSupportedOverride`.
  ///
  /// Without it a test of the bookmark path passes on a developer's Mac and
  /// fails on the Linux CI shards, where every method here is a no-op.
  @visibleForTesting
  static bool? debugSupportedOverride;

  /// Whether security-scoped bookmarks are supported on this platform
  static bool get isSupported =>
      debugSupportedOverride ?? (HostPlatform.isMacOS || HostPlatform.isIOS);

  /// Creates a security-scoped bookmark for the given folder path.
  ///
  /// Returns the bookmark data as bytes that can be stored persistently.
  /// Returns null if bookmark creation fails or platform is not supported.
  static Future<Uint8List?> createBookmark(String path) async {
    if (!isSupported) return null;

    try {
      final result = await _channel.invokeMethod<Uint8List>('createBookmark', {
        'path': path,
      });
      return result;
    } on PlatformException catch (e) {
      debugPrint('Failed to create bookmark: ${e.message}');
      return null;
    }
  }

  /// Resolves a security-scoped bookmark and returns the path.
  ///
  /// This also starts accessing the security-scoped resource automatically.
  /// Returns a [BookmarkResolveResult] with the path and stale status,
  /// or null if resolution fails.
  ///
  /// A stale bookmark (folder was moved/renamed) still resolves; the caller
  /// re-creates it from the returned path while access is held, as
  /// `DatabaseLocationService.resolveStoredBookmark` does (issue #5502).
  static Future<BookmarkResolveResult?> resolveBookmark(
    Uint8List bookmarkData,
  ) async {
    if (!isSupported) return null;

    try {
      final result = await _channel.invokeMethod<Map>('resolveBookmark', {
        'bookmarkData': bookmarkData,
      });

      if (result == null) return null;

      return BookmarkResolveResult(
        path: result['path'] as String,
        isStale: result['isStale'] as bool? ?? false,
      );
    } on PlatformException catch (e) {
      debugPrint('Failed to resolve bookmark: ${e.message}');
      return null;
    }
  }

  /// The folder [bookmarkData] leads to now, or null when it leads nowhere.
  ///
  /// Only looks: unlike [resolveBookmark] it starts no access, ends none that
  /// is running and mounts no network volume. macOS only.
  static Future<String?> locateBookmark(Uint8List bookmarkData) async {
    if (!(debugSupportedOverride ?? HostPlatform.isMacOS)) return null;

    try {
      return await _channel.invokeMethod<String>('locateBookmark', {
        'bookmarkData': bookmarkData,
      });
    } on PlatformException catch (e) {
      debugPrint('Failed to locate bookmark: ${e.message}');
      return null;
    }
  }

  /// Manually starts accessing a security-scoped resource.
  ///
  /// This is typically called automatically by [resolveBookmark], but can
  /// be used if you need to start access separately.
  /// Returns true if access was granted.
  static Future<bool> startAccessingSecurityScopedResource(String path) async {
    if (!isSupported) return false;

    try {
      final result = await _channel.invokeMethod<bool>(
        'startAccessingSecurityScopedResource',
        {'path': path},
      );
      return result ?? false;
    } on PlatformException catch (e) {
      debugPrint('Failed to start accessing resource: ${e.message}');
      return false;
    }
  }

  /// Stops accessing the currently active security-scoped resource.
  ///
  /// Call this when you no longer need access to the resource.
  /// On macOS/iOS, there's a system limit on active security-scoped resources.
  static Future<void> stopAccessingSecurityScopedResource() async {
    if (!isSupported) return;

    try {
      await _channel.invokeMethod<void>('stopAccessingSecurityScopedResource');
    } on PlatformException catch (e) {
      debugPrint('Failed to stop accessing resource: ${e.message}');
    }
  }

  /// Verifies write access to a folder using security-scoped resource access.
  ///
  /// This is specifically for iOS where standard Dart file operations don't work
  /// with security-scoped URLs. The native code starts security-scoped access,
  /// attempts to write a test file, and cleans up.
  ///
  /// Returns true if write access is verified, false otherwise.
  /// On non-iOS platforms, returns null (caller should use standard file check).
  static Future<bool?> verifyWriteAccess(String path) async {
    // This method is only needed on iOS
    if (!HostPlatform.isIOS) return null;

    try {
      final result = await _channel.invokeMethod<bool>('verifyWriteAccess', {
        'path': path,
      });
      return result ?? false;
    } on PlatformException catch (e) {
      debugPrint('Failed to verify write access: ${e.message}');
      return false;
    }
  }

  /// Picks a folder on iOS using native UIDocumentPicker and immediately
  /// captures the security-scoped URL, creates a bookmark, and verifies access.
  ///
  /// This is required on iOS because file_picker returns a path string that
  /// loses the security scope. By handling the picker natively, we can:
  /// 1. Capture the security-scoped URL directly
  /// 2. Immediately call startAccessingSecurityScopedResource()
  /// 3. Create a bookmark while we have access
  /// 4. Verify write permissions
  ///
  /// Returns a [FolderPickResult] with path and bookmark data, or null if cancelled.
  /// Only works on iOS - returns null on other platforms.
  static Future<FolderPickResult?> pickFolderWithSecurityScope() async {
    if (!HostPlatform.isIOS) return null;

    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'pickFolderWithSecurityScope',
      );

      if (result == null) return null;

      final path = result['path'] as String?;
      final bookmarkData = result['bookmarkData'] as Uint8List?;

      if (path == null) return null;

      return FolderPickResult(path: path, bookmarkData: bookmarkData);
    } on PlatformException catch (e) {
      debugPrint('Failed to pick folder: ${e.message}');
      rethrow;
    }
  }

  /// Whether the file at [path] is in iCloud, and if so whether its contents
  /// are on this device (issue #2177).
  ///
  /// Asked of the bookmark handler rather than a channel of its own because
  /// the answer is only readable inside the security scope that handler
  /// holds for the chosen folder.
  ///
  /// Null whenever the answer is not known: off Apple platforms, when the
  /// native side cannot read the file's resource values, or on a build whose
  /// native side predates the method. Callers treat null as "carry on as
  /// before", so an unknown can never read as "not downloaded".
  static Future<ICloudItemStatus?> iCloudDownloadStatus(String path) async {
    if (!isSupported) return null;

    try {
      final status = await _channel.invokeMethod<String>(
        'iCloudDownloadStatus',
        {'path': path},
      );
      return switch (status) {
        'notUbiquitous' => ICloudItemStatus.notInICloud,
        'downloaded' => ICloudItemStatus.downloaded,
        'notDownloaded' => ICloudItemStatus.notDownloaded,
        _ => null,
      };
    } on PlatformException catch (e) {
      debugPrint('Failed to read iCloud status: ${e.message}');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Asks iCloud to bring the contents of the file at [path] onto this
  /// device, and reports whether they arrived within [timeout].
  ///
  /// The native side gives up after [timeout] itself. Dart gives up a little
  /// later as well, because this runs under the startup splash, and a native
  /// side that never replied would otherwise leave the diver there with no
  /// way out.
  static Future<bool> downloadICloudItem(
    String path, {
    required Duration timeout,
  }) async {
    if (!isSupported) return false;

    try {
      final downloaded = await _channel
          .invokeMethod<bool>('downloadICloudItem', {
            'path': path,
            'timeoutSeconds': timeout.inSeconds,
          })
          .timeout(timeout + _nativeReplyGrace, onTimeout: () => false);
      return downloaded ?? false;
    } on PlatformException catch (e) {
      debugPrint('Failed to download from iCloud: ${e.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// How long past its own timeout the native download may take to reply.
  static const _nativeReplyGrace = Duration(seconds: 10);
}

/// Where a file stands with iCloud, as far as this device can tell.
enum ICloudItemStatus {
  /// The file is not an iCloud item at all.
  notInICloud,

  /// The file is in iCloud and a copy of its contents is on this device.
  downloaded,

  /// The file is in iCloud, but its contents are not on this device.
  notDownloaded,
}

/// Result of picking a folder with security scope on iOS.
class FolderPickResult {
  /// The folder path
  final String path;

  /// The bookmark data for persistent access (iOS only)
  final Uint8List? bookmarkData;

  const FolderPickResult({required this.path, this.bookmarkData});
}

/// Result of resolving a security-scoped bookmark.
class BookmarkResolveResult {
  /// The resolved file path
  final String path;

  /// Whether the bookmark is stale and needs to be recreated.
  ///
  /// A bookmark becomes stale if the folder was moved, renamed, or
  /// if system conditions have changed. When stale, the path may still
  /// be valid, but a new bookmark should be created for future use.
  final bool isStale;

  const BookmarkResolveResult({required this.path, required this.isStale});

  @override
  String toString() => 'BookmarkResolveResult(path: $path, isStale: $isStale)';
}

/// Reads a file's iCloud state. Null means unknown.
typedef ICloudStatusReader = Future<ICloudItemStatus?> Function(String path);

/// The hidden placeholder iCloud leaves in place of [path] once it has evicted
/// the file's contents: `.submersion.db.icloud` beside `submersion.db`.
///
/// iOS and macOS before Sonoma evict this way, and the file itself is then
/// absent, which reads exactly like a folder that has never held one. macOS
/// Sonoma and later evict in place instead and keep the name, so a missing
/// placeholder proves nothing on its own (issue #2177).
String iCloudPlaceholderPath(String path) =>
    p.join(p.dirname(path), '.${p.basename(path)}.icloud');

/// Whether iCloud holds the file at [path] but its contents are not on this
/// device, by either shape of eviction (issue #2177).
///
/// The one rule every startup check applies, so they cannot drift apart.
/// Only ever true on Apple platforms: elsewhere nothing can download the
/// file, and a `.icloud` file beside it is a stale copy from a Mac folder,
/// not a placeholder. An unknown iCloud state is never "only in iCloud".
///
/// [readStatus] and [iCloudSupported] are seams for tests.
Future<bool> isOnlyInICloud(
  String path, {
  ICloudStatusReader? readStatus,
  bool? iCloudSupported,
}) async {
  if (!(iCloudSupported ?? SecurityScopedBookmarkService.isSupported)) {
    return false;
  }
  if (await FileSystemEntity.type(path) == FileSystemEntityType.notFound) {
    return File(iCloudPlaceholderPath(path)).exists();
  }
  final status =
      await (readStatus ?? SecurityScopedBookmarkService.iCloudDownloadStatus)(
        path,
      );
  return status == ICloudItemStatus.notDownloaded;
}
