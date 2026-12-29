part of 'offline_copies_keeper.dart';

// The keeper's pure helpers: names, keys and rules that read nothing but
// their arguments (issue #5443).

/// The partial download's name: the hash and which object it holds (the
/// original, or the rendition by its upload stamp), so a resume never
/// appends one object's bytes to another's.
String _partialName(KeepCandidate c) => c.rendition
    ? '${c.contentHash}.r${c.storeStamp?.millisecondsSinceEpoch ?? 0}'
    : '${c.contentHash}.o';

/// The hash a partial download belongs to.
String _hashOfPartial(String name) {
  final dot = name.indexOf('.');
  return dot < 0 ? name : name.substring(0, dot);
}

/// Whether [c] needs downloading: nothing kept, a kept rendition where the
/// store now has the original, or a kept rendition older than the store's.
/// A kept original (no source version) is never fetched again.
bool _needsFetch(KeepCandidate c, Map<String, int?> versions) {
  if (!versions.containsKey(c.contentHash)) return true;
  final version = versions[c.contentHash];
  if (version == null) return false;
  if (!c.rendition) return true;
  final stamp = c.storeStamp?.millisecondsSinceEpoch;
  return stamp != null && version < stamp;
}

/// Whether [c]'s kept poster is the one the store holds: kept, and of an
/// upload no older than [c]'s. A poster uploaded again is fetched anew.
bool _thumbCurrent(KeepCandidate c, Map<String, int?> thumbs) {
  if (!thumbs.containsKey(c.contentHash)) return false;
  final stamp = c.thumbStamp;
  if (stamp == null) return true;
  final version = thumbs[c.contentHash];
  return version != null && version >= stamp;
}

String _objectKey(KeepCandidate c) => c.rendition
    ? StoreKeys.renditionKey(
        c.contentHash,
        ext: StoreKeys.renditionExtension(isVideo: c.type == MediaType.video),
      )
    : StoreKeys.objectKey(
        c.contentHash,
        extension: StoreKeys.extensionFor(c.originalFilename),
      );

final _extPattern = RegExp(r'^[a-z0-9]{1,8}$');

/// The kept file's extension: AVFoundation opens a video by its name, so
/// an unknown store extension falls back to the uploader's path, then to
/// mp4, as the cached original's does.
String _keptExtension(KeepCandidate c) {
  final isVideo = c.type == MediaType.video;
  if (c.rendition) return StoreKeys.renditionExtension(isVideo: isVideo);
  final ext = StoreKeys.extensionFor(c.originalFilename);
  if (ext != StoreKeys.unknownExtension || !isVideo) return ext;
  final path = c.localPath ?? '';
  final dot = path.lastIndexOf('.');
  if (dot >= 0 && dot < path.length - 1) {
    final fromPath = path.substring(dot + 1).toLowerCase();
    if (_extPattern.hasMatch(fromPath)) return fromPath;
  }
  return 'mp4';
}

bool _isNoSpace(Object e) {
  Object? error = e;
  for (var depth = 0; depth < 3 && error != null; depth++) {
    if (error is FileSystemException) {
      final code = error.osError?.errorCode;
      return code == 28 || code == 112;
    }
    error = error is MediaStoreException ? error.cause : null;
  }
  return false;
}

/// [file]'s length, or 0 when it is missing or cannot be read.
Future<int> _lengthOf(File file) async {
  try {
    return await file.exists() ? await file.length() : 0;
  } on FileSystemException {
    return 0;
  }
}

/// The free space the kept volume keeps: max(2 GiB, 5% of the volume).
int _floorOf(int total) => max(2 * _gib, total ~/ 20);

/// Which thumbnail a miss was for: the store and the thumbnail's upload.
String _thumbVersion(KeeperRuntime runtime, KeepCandidate c) =>
    '${runtime.storeId}|${c.thumbStamp ?? ''}';
