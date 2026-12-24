import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/species_id/presentation/providers/video_diver_providers.dart';

/// A diver in view from 1 s to 4 s, drifting right.
DiverTrack _track(String id) => DiverTrack(
  id: id,
  mediaId: 'v1',
  startMs: 1000,
  endMs: 4000,
  score: 0.8,
  path: [
    for (var k = 0; k <= 12; k++)
      TrackSample(
        ms: 1000 + k * 250,
        box: IdentificationBox(
          x: 0.1 + k * 0.01,
          y: 0.2,
          width: 0.2,
          height: 0.5,
        ),
      ),
  ],
);

MediaPersonTag _tag(String id, {required double x, required int atMs}) =>
    MediaPersonTag(
      id: id,
      mediaId: 'v1',
      buddyId: 'b-$id',
      box: FaceBox(x: x, y: 0.2, width: 0.2, height: 0.5),
      videoPosition: Duration(milliseconds: atMs),
      createdAt: DateTime.utc(2026, 12, 21),
      updatedAt: DateTime.utc(2026, 12, 21),
    );

VideoDiversShown _shown(List<MediaPersonTag> tags) {
  final tracks = [_track('a')];
  return VideoDiversShown(
    tracks: {for (final t in tracks) t.id: t},
    names: tagsNamingTracks(tracks, tags),
  );
}

void main() {
  group('pillTagIdsAt (issue #5887)', () {
    test('a tag drawn as a pill gives way to it', () {
      final shown = _shown([_tag('t1', x: 0.14, atMs: 2000)]);

      expect(shown.pillTagIdsAt(2000), {'t1'});
    });

    test('of two tags at one moment on one diver, only the drawn one', () {
      // Two people tagged on one merged box: one pill shows, so the other
      // tag keeps its box rather than showing nowhere.
      final shown = _shown([
        _tag('t1', x: 0.14, atMs: 2000),
        _tag('t2', x: 0.16, atMs: 2000),
      ]);

      expect(shown.names['a'], hasLength(2));
      expect(shown.pillTagIdsAt(2000), {'t1'});
    });

    test('none once the diver is out of view', () {
      final shown = _shown([_tag('t1', x: 0.215, atMs: 3900)]);

      expect(shown.pillTagIdsAt(3900), {'t1'});
      expect(shown.pillTagIdsAt(4400), isEmpty);
    });
  });
}
