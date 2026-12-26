import 'dart:io';

import 'package:path/path.dart' as p;

/// File extensions the media importer links as photos or videos.
///
/// Images plus the video containers whose `mvhd` creation time the
/// capture-time reader understands, so every file admitted here can be
/// matched to a dive by date.
const linkableMediaExtensions = {
  '.jpg',
  '.jpeg',
  '.heic',
  '.heif',
  '.png',
  '.webp',
  '.gif',
  ..._linkableVideoExtensions,
};

const _linkableVideoExtensions = {'.mp4', '.mov', '.m4v'};

/// Upper bound on the files one folder scan returns, to bound memory and the
/// metadata read that follows.
const maxScannedMediaFiles = 5000;

/// Whether [path] names a photo or video the media importer can link.
bool isLinkableMediaPath(String path) =>
    linkableMediaExtensions.contains(p.extension(path).toLowerCase());

/// Whether [path] names a photo, not a video, the media importer can link.
bool isLinkablePhotoPath(String path) =>
    isLinkableMediaPath(path) &&
    !_linkableVideoExtensions.contains(p.extension(path).toLowerCase());

/// Recursively lists the photos and videos under [rootPath], sorted, up to
/// [maxScannedMediaFiles]. A folder that does not exist yields nothing, and
/// one that may not be opened throws a [FileSystemException]. A subfolder that
/// may not be opened is skipped, such as the Photos library inside a Mac's
/// Pictures.
///
/// Hidden files and folders are skipped, the way the dive-log folder scan
/// skips them. Camera cards formatted exFAT and read on macOS carry an
/// AppleDouble `._<name>.jpg` beside every photo: the photo's extension but
/// no image, so it would otherwise be staged as a junk photo dated by its
/// mtime. The test is on the path below [rootPath], so a root that is itself
/// inside a hidden folder still scans.
///
/// Top-level so it can run on a `compute` isolate.
Future<List<String>> scanFolderForMediaFiles(String rootPath) async {
  final results = <String>[];
  final dir = Directory(rootPath);
  if (!dir.existsSync()) return results;
  // Opened once by itself, which throws when it may not be. Below, an error's
  // path cannot tell this folder from one inside it: Windows adds `\*` to it.
  await dir.list(followLinks: false).isEmpty;
  final entities = dir
      .list(recursive: true, followLinks: false)
      .handleError((Object _) {}, test: (e) => e is FileSystemException);
  await for (final entity in entities) {
    if (entity is! File || !isLinkableMediaPath(entity.path)) continue;
    final relative = p.split(p.relative(entity.path, from: rootPath));
    if (relative.any((segment) => segment.startsWith('.'))) continue;
    results.add(entity.path);
    if (results.length >= maxScannedMediaFiles) break;
  }
  results.sort();
  return results;
}
