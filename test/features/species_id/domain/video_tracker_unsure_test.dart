import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/video_tracker.dart';

FrameDetections _frame(int ms, List<IdentificationBox> boxes) =>
    FrameDetections(
      ms: ms,
      boxes: [for (final b in boxes) DetectedBox(box: b, score: 0.9)],
    );

IdentificationBox _diver(double x) =>
    IdentificationBox(x: x, y: 0.3, width: 0.2, height: 0.4);

/// Two divers swimming towards each other, passing at frame 8 (their boxes
/// at the same place), then apart.
List<FrameDetections> _crossing() => [
  for (var k = 0; k <= 16; k++)
    _frame(k * 250, [_diver(0.10 + 0.025 * k), _diver(0.50 - 0.025 * k)]),
];

/// Every track the tracker made: those it closed while fed, then the rest.
List<TrackedAnimal> _all(VideoTracker tracker, List<FrameDetections> frames) =>
    [for (final f in frames) ...tracker.add(f), ...tracker.closeAll()];

void main() {
  group('diver tracks end where a link is unsure (issue #5887)', () {
    test('two divers side by side keep their tracks', () {
      final tracker = VideoTracker(unsureMargin: diverUnsureMargin);
      for (var k = 0; k < 8; k++) {
        final closed = tracker.add(
          _frame(k * 250, [_diver(0.10 + 0.01 * k), _diver(0.40 + 0.01 * k)]),
        );
        expect(closed, isEmpty);
      }
      expect(tracker.openTracks, hasLength(2));
      expect(tracker.openTracks.map((t) => t.points.length), [8, 8]);
    });

    test('two divers crossing end both tracks', () {
      final tracks = _all(
        VideoTracker(unsureMargin: diverUnsureMargin),
        _crossing(),
      );
      // The divers pass at 2000 ms: no track runs through it, so no track
      // can carry one diver's name onto the other.
      for (final t in tracks) {
        expect(
          t.startMs < 2000 && t.endMs > 2000,
          isFalse,
          reason: 'a track from ${t.startMs} to ${t.endMs}',
        );
      }
      expect(tracks.where((t) => t.endMs < 2000), hasLength(2));
    });

    test('a merged box ends both tracks', () {
      final tracker = VideoTracker(unsureMargin: diverUnsureMargin);
      for (var k = 0; k < 3; k++) {
        tracker.add(_frame(k * 250, [_diver(0.2), _diver(0.4)]));
      }
      final closed = tracker.add(_frame(750, [_diver(0.3)]));

      expect(closed, hasLength(2));
      expect(tracker.openTracks, hasLength(1));
      expect(tracker.openTracks.single.points, hasLength(1));
    });

    test('a merge both tracks are rejected from ends both tracks', () {
      // Two divers 0.15 wide at 0.20 and 0.40 merge into one detection at
      // 0.30 at 750 ms, then show apart again. Either could be either on
      // the far side, so no track runs through the merge.
      IdentificationBox narrow(double x) =>
          IdentificationBox(x: x, y: 0.3, width: 0.15, height: 0.4);
      final frames = [
        for (var k = 0; k < 3; k++)
          _frame(k * 250, [narrow(0.20), narrow(0.40)]),
        _frame(750, [narrow(0.30)]),
        for (var k = 4; k < 8; k++)
          _frame(k * 250, [narrow(0.20), narrow(0.40)]),
      ];
      final tracks = _all(
        VideoTracker(unsureMargin: diverUnsureMargin),
        frames,
      );

      for (final t in tracks) {
        expect(
          t.startMs < 750 && t.endMs > 750,
          isFalse,
          reason: 'a track from ${t.startMs} to ${t.endMs}',
        );
      }
    });

    test('a merge two lost tracks are rejected from ends both tracks', () {
      // Two divers 0.15 wide at 0.20 and 0.40 go out of sight for longer
      // than the live gap, come back merged at 0.30, then one shows at
      // 0.48: either diver could have swum there, so no track runs
      // through the merge.
      IdentificationBox narrow(double x) =>
          IdentificationBox(x: x, y: 0.3, width: 0.15, height: 0.4);
      final frames = [
        for (var k = 0; k < 3; k++)
          _frame(k * 250, [narrow(0.20), narrow(0.40)]),
        for (var k = 3; k < 6; k++) _frame(k * 250, []),
        _frame(1500, [narrow(0.30)]),
        for (var k = 7; k < 10; k++) _frame(k * 250, []),
        for (var k = 10; k < 14; k++) _frame(k * 250, [narrow(0.48)]),
      ];
      final tracks = _all(
        VideoTracker(unsureMargin: diverUnsureMargin),
        frames,
      );

      for (final t in tracks) {
        expect(
          t.startMs < 1500 && t.endMs > 1500,
          isFalse,
          reason: 'a track from ${t.startMs} to ${t.endMs}',
        );
      }
    });

    test('fish tracking is unchanged', () {
      List<List<int>> spans(VideoTracker tracker) => [
        for (final t in _all(tracker, _crossing())) [t.startMs, t.endMs],
      ];
      expect(spans(VideoTracker(unsureMargin: null)), spans(VideoTracker()));
      // Today's tracker follows both fish straight through the crossing.
      expect(spans(VideoTracker()), hasLength(2));
    });
  });
}
