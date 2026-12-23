import 'dart:io';

import 'package:flutter/services.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';

/// What a failed look at a local file says about the file (issue #5589).
///
/// Only [noSuchFile] can be evidence that the file is gone, and on a share or
/// an external drive not by itself: see `MissingFileCheck`.
enum LocalFailure {
  /// The system looked and has no such file.
  noSuchFile,

  /// The file may well be there; this app was refused it.
  denied,

  /// Anything else: a dropped connection, a timeout, an I/O error, an error
  /// that does not say. Nothing was learned about the file.
  other,
}

/// Where a bookmarked file was when its bookmark was made. The bookmark keeps
/// this, so it can be read while the file's volume is away.
class BookmarkPlace {
  const BookmarkPlace({
    this.path,
    this.volumePath,
    this.internal,
    this.local,
    this.mounted,
  });

  final String? path;
  final String? volumePath;
  final bool? internal;
  final bool? local;

  /// Whether the volume is mounted now. Null when the system did not say.
  final bool? mounted;

  /// Whether the file is on the volume the system itself runs from, which is
  /// always mounted. A volume nothing is known about is not.
  bool onSystemVolume({required bool isIOS}) =>
      volumePath == '/' || (isIOS && internal == true && local == true);
}

const int _posixNotPermitted = 1;
const int _posixNoEntry = 2;
const int _posixAccess = 13;
const int _posixNotDirectory = 20;

const int _windowsFileNotFound = 2;
const int _windowsPathNotFound = 3;
const int _windowsAccessDenied = 5;

const int _cocoaNoSuchFile = 4;
const int _cocoaReadNoPermission = 257;
const int _cocoaReadNoSuchFile = 260;
const int _cocoaWriteNoPermission = 513;

/// Classifies [error] by its code, never by its type: on Windows Dart raises
/// `PathNotFoundException` for an unreachable network path as well.
LocalFailure localFailureOf(Object error, {bool? isWindows}) {
  switch (error) {
    case BookmarkReadFailure(:final cause):
      return localFailureOf(cause, isWindows: isWindows);
    case FileSystemException(:final osError):
      final code = osError?.errorCode;
      return (isWindows ?? HostPlatform.isWindows)
          ? _fromWindows(code)
          : _fromPosix(code);
    case PlatformException(code: 'ACCESS_DENIED' || 'PERMISSION_DENIED'):
      return LocalFailure.denied;
    // Android: only the device's own storage is believed. A cloud provider
    // that is offline throws the same exception.
    case PlatformException(code: 'NOT_FOUND', :final details):
      return details is Map && details['deviceStorage'] == true
          ? LocalFailure.noSuchFile
          : LocalFailure.other;
    case PlatformException(:final Map<Object?, Object?> details):
      return _fromApple(details);
    default:
      return LocalFailure.other;
  }
}

/// Where the file of a failed bookmark read was, or null when [error] does
/// not say.
BookmarkPlace? bookmarkPlaceOf(Object error) {
  if (error is BookmarkReadFailure) return bookmarkPlaceOf(error.cause);
  if (error is! PlatformException) return null;
  final details = error.details;
  if (details is! Map) return null;
  final path = details['path'];
  if (path is! String) return null;
  T? read<T>(String key) => switch (details[key]) {
    final T value => value,
    _ => null,
  };
  return BookmarkPlace(
    path: path,
    volumePath: read<String>('volumePath'),
    internal: read<bool>('volumeIsInternal'),
    local: read<bool>('volumeIsLocal'),
    mounted: read<bool>('volumeIsMounted'),
  );
}

LocalFailure _fromPosix(int? code) => switch (code) {
  _posixNoEntry || _posixNotDirectory => LocalFailure.noSuchFile,
  _posixNotPermitted || _posixAccess => LocalFailure.denied,
  _ => LocalFailure.other,
};

LocalFailure _fromWindows(int? code) => switch (code) {
  _windowsFileNotFound || _windowsPathNotFound => LocalFailure.noSuchFile,
  _windowsAccessDenied => LocalFailure.denied,
  _ => LocalFailure.other,
};

/// The underlying POSIX code, when there is one, is the more exact answer:
/// Cocoa folds several into one.
LocalFailure _fromApple(Map<Object?, Object?> details) {
  final posix = details['posixCode'];
  if (posix is int) return _fromPosix(posix);
  final code = details['code'];
  if (code is! int) return LocalFailure.other;
  return switch (details['domain']) {
    'NSPOSIXErrorDomain' => _fromPosix(code),
    'NSCocoaErrorDomain' => switch (code) {
      _cocoaNoSuchFile || _cocoaReadNoSuchFile => LocalFailure.noSuchFile,
      // macOS answers with the write code for a refused open, too.
      _cocoaReadNoPermission || _cocoaWriteNoPermission => LocalFailure.denied,
      _ => LocalFailure.other,
    },
    _ => LocalFailure.other,
  };
}
