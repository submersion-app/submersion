import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/overlay_export/face_second_runs.dart';

/// The seconds of a clip the export draws one readout image for (issue
/// #5143).
void main() {
  test('one run a second when every second differs', () {
    final runs = faceSecondRuns(
      clipMs: 3000,
      baseElapsedSeconds: 100,
      keyAt: (s) => s,
    );
    expect(runs.map((r) => (r.startMs, r.endMs, r.elapsedSecond)), [
      (0, 1000, 100),
      (1000, 2000, 101),
      (2000, 3000, 102),
    ]);
  });

  test('equal seconds side by side share one run', () {
    final runs = faceSecondRuns(
      clipMs: 4000,
      baseElapsedSeconds: 0,
      keyAt: (s) => s ~/ 2,
    );
    expect(runs.map((r) => (r.startMs, r.endMs, r.elapsedSecond)), [
      (0, 2000, 0),
      (2000, 4000, 2),
    ]);
  });

  test('a second with nothing to show gets no run', () {
    final runs = faceSecondRuns(
      clipMs: 4000,
      baseElapsedSeconds: -2,
      keyAt: (s) => s < 0 ? null : s,
    );
    expect(runs.map((r) => (r.startMs, r.elapsedSecond)), [
      (2000, 0),
      (3000, 1),
    ]);
  });

  test('the last run ends with the clip, past a part second', () {
    final runs = faceSecondRuns(
      clipMs: 2500,
      baseElapsedSeconds: 0,
      keyAt: (s) => s,
    );
    expect(runs.last.startMs, 2000);
    expect(runs.last.endMs, 3000);
  });

  test('a photo is one run at its own second', () {
    final runs = faceSecondRuns(
      clipMs: 0,
      baseElapsedSeconds: 42,
      keyAt: (s) => s,
    );
    expect(runs.map((r) => (r.startMs, r.endMs, r.elapsedSecond)), [
      (0, 1000, 42),
    ]);
  });
}
