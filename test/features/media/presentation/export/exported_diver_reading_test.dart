import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/presentation/export/exported_diver_reading.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';

/// A diver followed from 1 s for 3 s, every 250 ms, at [x].
DiverTrack _track(String id, {double x = 0.1}) => DiverTrack(
  id: id,
  mediaId: 'v1',
  startMs: 1000,
  endMs: 4000,
  score: 0.8,
  path: [
    for (var k = 0; k <= 12; k++)
      TrackSample(
        ms: 1000 + k * 250,
        box: IdentificationBox(x: x, y: 0.2, width: 0.2, height: 0.5),
      ),
  ],
);

MediaPersonChip _chip(
  String id, {
  double x = 0.1,
  int? atMs,
  bool me = false,
  String? name = 'Sam',
  bool boxed = true,
}) => MediaPersonChip(
  tag: MediaPersonTag(
    id: id,
    mediaId: 'v1',
    buddyId: me ? null : 'b-$id',
    diverId: me ? 'me' : null,
    box: boxed ? FaceBox(x: x, y: 0.2, width: 0.2, height: 0.5) : null,
    videoPosition: atMs == null ? null : Duration(milliseconds: atMs),
    createdAt: DateTime.utc(2026, 12, 23),
    updatedAt: DateTime.utc(2026, 12, 23),
  ),
  buddyName: me ? null : name,
);

DetectedBox _mark(double x) => DetectedBox(
  box: IdentificationBox(x: x, y: 0.2, width: 0.2, height: 0.5),
  score: 0.9,
);

/// The named divers an export carries (issue #5887).
void main() {
  group('exportedDiverTracks', () {
    test('a tag names the track it covers, by buddy or as me', () {
      final buddy = exportedDiverTracks(
        [_track('t')],
        [_chip('c', atMs: 2000)],
        me: 'Me',
      );
      expect(buddy, hasLength(1));
      expect(buddy.single.trackId, 't');
      expect(buddy.single.nameAt(2000), 'Sam');
      final mine = exportedDiverTracks(
        [_track('t')],
        [_chip('c', atMs: 2000, me: true)],
        me: 'Me',
      );
      expect(mine.single.nameAt(2000), 'Me');
    });

    test('an unnamed track carries nothing', () {
      expect(exportedDiverTracks([_track('t')], const [], me: 'Me'), isEmpty);
    });

    test('a tag covering no track names nobody', () {
      expect(
        exportedDiverTracks(
          [_track('t')],
          [_chip('c', x: 0.6, atMs: 2000)],
          me: 'Me',
        ),
        isEmpty,
      );
    });

    test('a frozen tag with no moment names nobody', () {
      expect(
        exportedDiverTracks([_track('t')], [_chip('c')], me: 'Me'),
        isEmpty,
      );
    });

    test('two tags on one track switch names at their midpoint', () {
      final found = exportedDiverTracks(
        [_track('t')],
        [
          _chip('a', atMs: 1000, name: 'Sam'),
          _chip('b', atMs: 3000, name: 'Alex'),
        ],
        me: 'Me',
      );
      expect(found, hasLength(1));
      expect(found.single.names, hasLength(2));
      expect(found.single.nameAt(1900), 'Sam');
      expect(found.single.nameAt(2000), 'Sam');
      expect(found.single.nameAt(2100), 'Alex');
    });

    test('a tag whose name is empty is left out', () {
      expect(
        exportedDiverTracks(
          [_track('t')],
          [_chip('c', atMs: 2000, name: '')],
          me: 'Me',
        ),
        isEmpty,
      );
    });

    test('a name of only spaces is left out, a padded one trimmed', () {
      expect(
        exportedDiverTracks(
          [_track('t')],
          [_chip('c', atMs: 2000, name: '   ')],
          me: 'Me',
        ),
        isEmpty,
      );
      expect(
        exportedDiverTracks(
          [_track('t')],
          [_chip('c', atMs: 2000, name: ' Sam ')],
          me: 'Me',
        ).single.nameAt(2000),
        'Sam',
      );
      expect(
        exportedDiverMarks([_mark(0.1)], [_chip('c', name: ' ')], me: 'Me'),
        isEmpty,
      );
    });
  });

  group('exportedDiverMarks', () {
    test('a mark a tag covers carries its box and name', () {
      final found = exportedDiverMarks(
        [_mark(0.1), _mark(0.6)],
        [_chip('c', x: 0.6)],
        me: 'Me',
      );
      expect(found, hasLength(1));
      expect(found.single.box, _mark(0.6).box);
      expect(found.single.name, 'Sam');
    });

    test('a tag covering no mark names nobody', () {
      expect(
        exportedDiverMarks([_mark(0.1)], [_chip('c', x: 0.7)], me: 'Me'),
        isEmpty,
      );
    });

    test('a tag with no box is ignored', () {
      expect(
        exportedDiverMarks([_mark(0.1)], [_chip('c', boxed: false)], me: 'Me'),
        isEmpty,
      );
    });

    test('the diver\'s own tag is named me', () {
      expect(
        exportedDiverMarks(
          [_mark(0.1)],
          [_chip('c', me: true)],
          me: 'Me',
        ).single.name,
        'Me',
      );
    });
  });

  group('readExportedDivers', () {
    Future<ExportedDiverRead> read({
      bool video = true,
      bool shown = true,
      String? detector = 'people.mlmodelc',
      List<MediaPersonChip> chips = const [],
      Future<List<DiverTrack>?> Function()? tracks,
      Future<List<DetectedBox>?> Function()? marks,
    }) => readExportedDivers(
      video: video,
      shown: shown,
      peopleDetectorPath: () async => detector,
      chips: () async => chips,
      tracks: tracks ?? () async => [_track('t')],
      marks: marks ?? () async => [_mark(0.1)],
      me: 'Me',
    );

    test('a video\'s named track, from saved tags', () async {
      final found = await read(chips: [_chip('c', atMs: 2000)]);
      expect(found.tracks.single.trackId, 't');
      expect(found.marks, isEmpty);
    });

    test('a photo\'s named mark', () async {
      final found = await read(video: false, chips: [_chip('c')]);
      expect(found.marks.single.name, 'Sam');
      expect(found.tracks, isEmpty);
    });

    test(
      'with no diver model a video carries none, a photo still does',
      () async {
        final video = await read(
          detector: null,
          chips: [_chip('c', atMs: 2000)],
          tracks: () async => fail('not read without a diver model'),
        );
        expect(video.tracks, isEmpty);
        final photo = await read(
          video: false,
          detector: null,
          chips: [_chip('c')],
        );
        expect(photo.marks, hasLength(1));
      },
    );

    test('with diver names not shown nothing is read', () async {
      final found = await read(
        shown: false,
        chips: [_chip('c', atMs: 2000)],
        tracks: () async => fail('not read'),
      );
      expect(found.tracks, isEmpty);
      expect(found.marks, isEmpty);
    });

    test('a read that fails carries none, and does not throw', () async {
      final found = await read(
        chips: [_chip('c', atMs: 2000)],
        tracks: () async => throw StateError('cache closed'),
      );
      expect(found.tracks, isEmpty);
    });
  });
}
