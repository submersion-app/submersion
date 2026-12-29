/// A stretch of a clip over which the dive computer readout (or the mini
/// profile) does not change (issue #5143): one image drawn for it, at
/// [elapsedSecond] of the dive.
class FaceRun {
  const FaceRun({
    required this.startMs,
    required this.endMs,
    required this.elapsedSecond,
  });

  final int startMs;
  final int endMs;
  final int elapsedSecond;
}

/// The runs for a clip [clipMs] long whose first frame is
/// [baseElapsedSeconds] into the dive, a second at a time as the viewer
/// steps its readout (the dive second at a moment is the base plus the
/// whole seconds of playback). [keyAt] says what a second shows: seconds
/// side by side with equal keys share one run, and a second whose key is
/// null shows nothing. A photo ([clipMs] 0) is one run at its own second.
List<FaceRun> faceSecondRuns({
  required int clipMs,
  required int baseElapsedSeconds,
  required Object? Function(int elapsedSecond) keyAt,
}) {
  final seconds = clipMs <= 0 ? 1 : (clipMs + 999) ~/ 1000;
  final runs = <FaceRun>[];
  Object? openKey;
  int? openStart;
  int? openSecond;

  void close(int endSecond) {
    final start = openStart;
    final second = openSecond;
    if (start != null && second != null) {
      runs.add(
        FaceRun(
          startMs: start * 1000,
          endMs: endSecond * 1000,
          elapsedSecond: second,
        ),
      );
    }
    openKey = null;
    openStart = null;
    openSecond = null;
  }

  for (var s = 0; s < seconds; s++) {
    final elapsed = baseElapsedSeconds + s;
    final key = keyAt(elapsed);
    if (key == null) {
      close(s);
      continue;
    }
    if (openStart != null && key == openKey) continue;
    close(s);
    openKey = key;
    openStart = s;
    openSecond = elapsed;
  }
  close(seconds);
  return runs;
}
