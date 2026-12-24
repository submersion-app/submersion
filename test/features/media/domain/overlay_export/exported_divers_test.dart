import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';

const _box = IdentificationBox(x: 0.1, y: 0.2, width: 0.3, height: 0.4);

/// The named divers an export carries (issue #5887).
void main() {
  group('ExportedDiverTrack', () {
    const track = ExportedDiverTrack(
      trackId: 't',
      path: [TrackSample(ms: 0, box: _box)],
      names: [DiverNameMoment(ms: 0, name: 'Sam')],
    );

    test('a track with no names has no name to show', () {
      expect(track.copyWith(names: const []).nameAt(0), isNull);
      expect(track.nameAt(0), 'Sam');
    });

    test('copies with changes, the rest kept', () {
      final copy = track.copyWith(trackId: 'u');
      expect(copy.trackId, 'u');
      expect(copy.path, track.path);
      expect(copy.names, track.names);
      expect(track.copyWith(), track);
      expect(track.copyWith(path: const []).path, isEmpty);
    });
  });

  test('DiverNameMoment copies with changes', () {
    const moment = DiverNameMoment(ms: 100, name: 'Sam');
    expect(
      moment.copyWith(name: 'Alex'),
      const DiverNameMoment(ms: 100, name: 'Alex'),
    );
    expect(moment.copyWith(ms: 5), const DiverNameMoment(ms: 5, name: 'Sam'));
  });

  test('ExportedDiverMark copies with changes', () {
    const mark = ExportedDiverMark(box: _box, name: 'Me');
    expect(mark.copyWith(name: 'Sam').box, _box);
    expect(mark.copyWith(name: 'Sam').name, 'Sam');
    expect(mark.copyWith(), mark);
  });
}
