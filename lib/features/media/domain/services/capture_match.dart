import 'package:submersion/features/media/domain/entities/media_item.dart';

/// What a picture is known by, whatever holds it (the photo library, a file,
/// a photo server). [takenAt] is the wall clock stored as UTC.
class Capture {
  Capture({
    required this.isVideo,
    required this.takenAt,
    required String? fileName,
    this.width,
    this.height,
  }) : name = _baseName(fileName);

  final bool isVideo;
  final DateTime takenAt;

  /// The file name without its folders, in lower case; null without one.
  /// Worked out once: a trip's scan compares millions of pairs.
  final String? name;
  final int? width;
  final int? height;
}

/// How surely two captures are one picture.
enum CaptureMatch {
  /// Two pictures, as far as anyone can tell.
  none,

  /// Could be one picture; only the diver can say.
  possible,

  /// The same file name, taken in the same second.
  same,
}

/// Compares two captures from the same dive (issue #6293). A photo server's
/// hash is of another kind than ours, and the original is often gone, so the
/// file name and the capture second decide:
///
/// - both agree, and the pixel size does not speak against it: [same];
/// - the name agrees but the time does not (a camera clock or time zone put
///   right on one side, a video dated by its end), or the size does not (a
///   smaller copy): [possible];
/// - the time agrees and a side has no name: [possible], unless the sizes
///   differ;
/// - two different names are two pictures, even in one second (a burst, a
///   raw file beside its JPEG).
CaptureMatch matchCaptures(Capture a, Capture b) {
  if (a.isVideo != b.isVideo) return CaptureMatch.none;
  final nameA = a.name;
  final nameB = b.name;
  if (nameA != null && nameB != null && nameA != nameB) {
    return CaptureMatch.none;
  }
  // Under a second apart: a library keeps whole seconds, a server fractions.
  final sameSecond =
      a.takenAt.difference(b.takenAt).abs() < const Duration(seconds: 1);
  final sizesDiffer = _sizesDiffer(a, b);
  if (nameA == null || nameB == null) {
    return sameSecond && !sizesDiffer
        ? CaptureMatch.possible
        : CaptureMatch.none;
  }
  return sameSecond && !sizesDiffer ? CaptureMatch.same : CaptureMatch.possible;
}

/// [item] as a capture. A row that kept no name is known by its file's.
Capture captureOf(MediaItem item) => Capture(
  isVideo: item.isVideo,
  takenAt: item.takenAt,
  fileName: _baseName(item.originalFilename) == null
      ? item.localPath ?? item.filePath
      : item.originalFilename,
  width: item.width,
  height: item.height,
);

/// The last part of [path] under either separator, in lower case; null when
/// there is none. Paths sync, so a Mac reads rows a Windows machine wrote.
String? _baseName(String? path) {
  if (path == null) return null;
  final name = path
      .substring(path.lastIndexOf(RegExp(r'[/\\]')) + 1)
      .trim()
      .toLowerCase();
  return name.isEmpty ? null : name;
}

/// Whether both pixel sizes are known and differ, either way round: one side
/// may record a photo as the sensor saw it and the other as it is shown.
bool _sizesDiffer(Capture a, Capture b) {
  final (aw, ah, bw, bh) = (a.width, a.height, b.width, b.height);
  if (aw == null || ah == null || bw == null || bh == null) return false;
  if (aw <= 0 || ah <= 0 || bw <= 0 || bh <= 0) return false;
  return !((aw == bw && ah == bh) || (aw == bh && ah == bw));
}
