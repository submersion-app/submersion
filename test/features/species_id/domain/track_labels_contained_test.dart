import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/track_labels.dart';

import '../data/identification_fixtures.dart';

/// A box on part of an animal inside a box on the whole animal, both named
/// the same, draws one label (issue #5165).
void main() {
  const whole = IdentificationBox(x: 0.2, y: 0.3, width: 0.5, height: 0.3);
  // The fish's front half: wholly inside, IoU 0.4, under sameAnimalOverlap.
  const front = IdentificationBox(x: 0.2, y: 0.3, width: 0.2, height: 0.3);

  MediaIdentification tagged(String id, IdentificationBox box) =>
      identification(
        id,
        decision: IdentificationDecision.accepted,
        decidedSpeciesId: 'sp_queen_parrotfish',
      ).copyWith(box: box);

  group('photoLabels', () {
    test('the boxes the issue reports overlap under sameAnimalOverlap', () {
      expect(whole.iou(front), lessThan(0.5));
    });

    test('a tagged box inside another tagged as the same species draws one '
        'label, on the outer box', () {
      final labels = photoLabels([tagged('part', front), tagged('all', whole)]);
      expect(labels, hasLength(1));
      expect(labels.single.identificationId, 'all');
      expect(labels.single.kind, TrackLabelKind.accepted);
    });

    test('a head and a tail stored before the whole fish draw one label, on '
        'the whole fish', () {
      const tail = IdentificationBox(x: 0.5, y: 0.3, width: 0.2, height: 0.3);
      final labels = photoLabels([
        tagged('head', front),
        tagged('tail', tail),
        tagged('all', whole),
      ]);
      expect(labels.map((l) => l.identificationId), ['all']);
    });

    test('two suggestions of the same species, one inside the other, draw '
        'one label', () {
      final labels = photoLabels([
        identification('part').copyWith(box: front, confident: true),
        identification('all').copyWith(box: whole, confident: true),
      ]);
      expect(labels.map((l) => l.identificationId), ['all']);
    });

    test('a box inside another with a different name keeps its own label: '
        'a cleaner fish on a grouper is two animals', () {
      final cleaner = identification(
        'cleaner',
        decision: IdentificationDecision.accepted,
        decidedSpeciesId: 'sp_cleaner',
      ).copyWith(box: front);
      final labels = photoLabels([cleaner, tagged('grouper', whole)]);
      expect(labels, hasLength(2));
    });

    test('of two boxes that overlap by sameAnimalOverlap, the first stored '
        'keeps the label even when the other is larger, so a video label '
        'never hops between them as their sizes change', () {
      const bigger = IdentificationBox(
        x: 0.2,
        y: 0.3,
        width: 0.55,
        height: 0.3,
      );
      expect(whole.iou(bigger), greaterThanOrEqualTo(0.5));
      final labels = photoLabels([tagged('first', whole), tagged('b', bigger)]);
      expect(labels.map((l) => l.identificationId), ['first']);
    });

    test('a box that only partly overlaps keeps its own label', () {
      const beside = IdentificationBox(
        x: 0.55,
        y: 0.3,
        width: 0.3,
        height: 0.3,
      );
      final labels = photoLabels([tagged('a', whole), tagged('b', beside)]);
      expect(labels, hasLength(2));
    });

    test('an unnamed dot inside a named box keeps its dot', () {
      final dot = identification('dot').copyWith(
        box: front,
        suggestable: false,
        confident: false,
        specific: true,
      );
      final labels = photoLabels([dot, tagged('all', whole)]);
      expect(labels, hasLength(2));
    });
  });

  group('labelsAt', () {
    MediaIdentification still(String id, IdentificationBox box) =>
        track(
          id,
          decision: IdentificationDecision.accepted,
          decidedSpeciesId: 'sp_queen_parrotfish',
        ).copyWith(
          path: [
            for (final ms in [1000, 1250, 1500, 1750, 2000])
              TrackSample(ms: ms, box: box),
          ],
        );

    test('a track inside another tagged as the same species draws one '
        'label over a video too', () {
      final labels = labelsAt(
        [still('part', front), still('all', whole)],
        1500,
        playing: false,
      );
      expect(labels.map((l) => l.identificationId), ['all']);
    });
  });
}
