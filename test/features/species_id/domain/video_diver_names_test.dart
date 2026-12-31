import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';

/// A diver followed from [startMs] for 3 s, every 250 ms, drifting right
/// by 0.01 a sample from [x].
DiverTrack _track(String id, {double x = 0.1, int startMs = 1000}) =>
    DiverTrack(
      id: id,
      mediaId: 'v1',
      startMs: startMs,
      endMs: startMs + 3000,
      score: 0.8,
      path: [
        for (var k = 0; k <= 12; k++)
          TrackSample(
            ms: startMs + k * 250,
            box: IdentificationBox(
              x: x + k * 0.01,
              y: 0.2,
              width: 0.2,
              height: 0.5,
            ),
          ),
      ],
    );

MediaPersonTag _tag(
  String id, {
  required double x,
  required int atMs,
  double width = 0.2,
}) => MediaPersonTag(
  id: id,
  mediaId: 'v1',
  buddyId: 'b-$id',
  box: FaceBox(x: x, y: 0.2, width: width, height: 0.5),
  videoPosition: Duration(milliseconds: atMs),
  createdAt: DateTime.utc(2026, 12, 21),
  updatedAt: DateTime.utc(2026, 12, 21),
);

DiverDismissal _dismissal(IdentificationBox box, {int? atMs}) => DiverDismissal(
  id: 'd',
  mediaId: 'v1',
  box: box,
  videoPosition: atMs == null ? null : Duration(milliseconds: atMs),
);

void main() {
  group('names on diver tracks (issue #5887)', () {
    test('a tag names the track it covers at its moment', () {
      final near = _track('near');
      final far = _track('far', x: 0.6);
      // At 2000 ms the near diver's box is at x 0.14.
      final named = tagsNamingTracks(
        [near, far],
        [_tag('t1', x: 0.14, atMs: 2000)],
      );
      expect(named.keys, ['near']);
      expect(named['near']!.single.id, 't1');
    });

    test('tag on another diver names nothing', () {
      final named = tagsNamingTracks(
        [_track('near')],
        [_tag('t1', x: 0.7, atMs: 2000)],
      );
      expect(named, isEmpty);
    });

    test('a tag between samples uses the interpolated box', () {
      // At 2125 ms, halfway between samples at x 0.14 and 0.15.
      final box = pathBoxAt(_track('near').path, 2125)!;
      expect(box.x, closeTo(0.145, 1e-9));
      final named = tagsNamingTracks(
        [_track('near')],
        [_tag('t1', x: 0.145, atMs: 2125)],
      );
      expect(named.keys, ['near']);
    });

    test('a tag outside a track\'s time names nothing', () {
      final named = tagsNamingTracks(
        [_track('near')],
        [_tag('t1', x: 0.14, atMs: 9000)],
      );
      expect(named, isEmpty);
    });

    test('two tags on one track show the nearer in time', () {
      final early = _tag('early', x: 0.11, atMs: 1250);
      final late = _tag('late', x: 0.21, atMs: 3500);
      expect(nameAt([early, late], 1500)!.id, 'early');
      expect(nameAt([early, late], 3200)!.id, 'late');
      expect(nameAt([early, late], 2375)!.id, 'early');
      expect(nameAt(const [], 2000), isNull);
    });
  });

  group('dismissed diver tracks (issue #5887)', () {
    final track = _track('t');
    // At 2000 ms the track's box is x 0.14, width 0.2.
    test('a dismissal at an IoU of 0.5 hides its track', () {
      // Shifted right by a third of the width: IoU 0.5.
      const box = IdentificationBox(
        x: 0.14 + 0.2 / 3,
        y: 0.2,
        width: 0.2,
        height: 0.5,
      );
      expect(dismissedTracks([track], [_dismissal(box, atMs: 2000)]), {'t'});
    });

    test('a dismissal at an IoU under 0.5 does not', () {
      const box = IdentificationBox(
        x: 0.14 + 0.2 / 3 + 0.002,
        y: 0.2,
        width: 0.2,
        height: 0.5,
      );
      expect(dismissedTracks([track], [_dismissal(box, atMs: 2000)]), isEmpty);
    });

    test('a later piece is not hidden', () {
      const box = IdentificationBox(x: 0.14, y: 0.2, width: 0.2, height: 0.5);
      final later = _track('later', x: 0.14, startMs: 8000);
      expect(dismissedTracks([track, later], [_dismissal(box, atMs: 2000)]), {
        't',
      });
    });

    test('a dismissal hides only the diver it matches best', () {
      // Two divers side by side, a quarter of a box apart: IoU 0.6, both
      // over the threshold. Dismissing one by its own box keeps the other.
      const box = IdentificationBox(x: 0.14, y: 0.2, width: 0.2, height: 0.5);
      final beside = _track('beside', x: 0.15);
      expect(dismissedTracks([track, beside], [_dismissal(box, atMs: 2000)]), {
        't',
      });
    });

    test('a photo dismissal hides no track', () {
      const box = IdentificationBox(x: 0.14, y: 0.2, width: 0.2, height: 0.5);
      expect(dismissedTracks([track], [_dismissal(box)]), isEmpty);
    });
  });

  group('strict naming (issue #5887)', () {
    test('a face tag inside a diver names nothing', () {
      // A face box well inside the diver's box at 2 s: it covers the
      // diver's box by most of its own area, but overlaps it by IoU far
      // under 0.5, so it may be someone the detector missed behind them.
      final named = tagsNamingTracks(
        [_track('near')],
        [_tag('face', x: 0.18, atMs: 2000, width: 0.05)],
      );
      expect(named, isEmpty);
    });

    test('a tag overlapping a diver by half or more names them', () {
      final named = tagsNamingTracks(
        [_track('near')],
        [_tag('t1', x: 0.14 + 0.2 / 3, atMs: 2000)],
      );
      expect(named.keys, ['near']);
    });
  });

  group('diverLabelsAt (issue #5887)', () {
    test('each track in view gets its box and its name, if any', () {
      final near = _track('near');
      final far = _track('far', x: 0.6);
      final tag = _tag('t1', x: 0.14, atMs: 2000);
      final labels = diverLabelsAt(
        [near, far],
        names: {
          'near': [tag],
        },
        dismissed: const {},
        ms: 1500,
      );
      expect(labels.map((l) => l.trackId), ['near', 'far']);
      expect(labels.first.tag, tag);
      expect(labels.last.tag, isNull);
      expect(labels.first.box.x, closeTo(0.12, 1e-6));
    });

    test('a dismissed track and one out of view get none', () {
      final labels = diverLabelsAt(
        [_track('a'), _track('b', startMs: 9000)],
        names: const {},
        dismissed: const {'a'},
        ms: 1500,
      );
      expect(labels, isEmpty);
    });
  });

  group('a name beats a dismissal (issue #5887)', () {
    test('a named track that is also dismissed keeps its name', () {
      final tag = _tag('t1', x: 0.14, atMs: 2000);
      final labels = diverLabelsAt(
        [_track('a')],
        names: {
          'a': [tag],
        },
        dismissed: const {'a'},
        ms: 1500,
      );
      expect(labels.single.tag, tag);
    });
  });

  group('nearestInTime (issue #5887)', () {
    int? msOf(int? v) => v;

    test('picks the nearer moment', () {
      expect(nearestInTime<int?>([1000, 3000], msOf, 2400), 3000);
    });

    test('takes the earlier on a tie', () {
      expect(nearestInTime<int?>([3000, 1000], msOf, 2000), 1000);
    });

    test('skips an item with no moment, and has none from none', () {
      expect(nearestInTime<int?>([null, 5000], msOf, 0), 5000);
      expect(nearestInTime<int?>(const [], msOf, 0), isNull);
    });
  });
}
