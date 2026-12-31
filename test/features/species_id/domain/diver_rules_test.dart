import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/species_id/domain/entities/diver_check.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';

DiverCheck _check(String peopleDetectorId) => DiverCheck(
  mediaId: 'm1',
  peopleDetectorId: peopleDetectorId,
  checkedAt: DateTime.utc(2026, 12, 19),
  marks: const [],
);

void main() {
  group('needsDiverCheck (issue #5887)', () {
    test('a photo never checked needs one', () {
      expect(needsDiverCheck(check: null, peopleDetectorId: 'p1'), isTrue);
    });

    test('a check made with another diver model needs one again', () {
      expect(
        needsDiverCheck(check: _check('p0'), peopleDetectorId: 'p1'),
        isTrue,
      );
    });

    test('a check made with this diver model needs none', () {
      expect(
        needsDiverCheck(check: _check('p1'), peopleDetectorId: 'p1'),
        isFalse,
      );
    });

    test('no diver model installed needs none', () {
      expect(needsDiverCheck(check: null, peopleDetectorId: null), isFalse);
    });
  });

  group('visibleDiverMarks (issue #5887)', () {
    // A mark 0.2 wide and 0.5 tall at (0.2, 0.1).
    const mark = DetectedBox(
      box: IdentificationBox(x: 0.2, y: 0.1, width: 0.2, height: 0.5),
      score: 0.8,
    );

    test('a mark with no tag or dismissal shows', () {
      expect(
        visibleDiverMarks(const [mark], tags: const [], dismissals: const []),
        [mark],
      );
    });

    test('a tag covering most of the smaller box hides the mark', () {
      // Covers 0.6 of the mark's area (the smaller box).
      const tag = FaceBox(x: 0.2, y: 0.1, width: 0.12, height: 0.5);
      expect(
        visibleDiverMarks(
          const [mark],
          tags: const [tag],
          dismissals: const [],
        ),
        isEmpty,
      );
    });

    test('a tag sharing less than half of the smaller box does not', () {
      // A diver beside it: the same size, sharing 0.2 of either box.
      const tag = FaceBox(x: 0.36, y: 0.1, width: 0.2, height: 0.5);
      expect(
        visibleDiverMarks(
          const [mark],
          tags: const [tag],
          dismissals: const [],
        ),
        [mark],
      );
    });

    test('a small tag inside the mark hides it: most of the smaller box', () {
      // A face tag well inside the diver's box.
      const tag = FaceBox(x: 0.25, y: 0.15, width: 0.05, height: 0.05);
      expect(
        visibleDiverMarks(
          const [mark],
          tags: const [tag],
          dismissals: const [],
        ),
        isEmpty,
      );
    });

    group('two divers, one behind the other', () {
      // A near diver's mark, and a far diver's smaller mark inside it.
      const near = DetectedBox(
        box: IdentificationBox(x: 0.2, y: 0.2, width: 0.5, height: 0.6),
        score: 0.9,
      );
      const far = DetectedBox(
        box: IdentificationBox(x: 0.4, y: 0.3, width: 0.15, height: 0.2),
        score: 0.7,
      );
      // The tag naming the near diver from their dot: on their mark's box.
      const nearTag = FaceBox(x: 0.2, y: 0.2, width: 0.5, height: 0.6);

      test('naming the near diver leaves the far one to ask about', () {
        expect(
          visibleDiverMarks(
            const [near, far],
            tags: const [nearTag],
            dismissals: const [],
          ),
          [far],
        );
      });

      test('a face tag inside both goes to the box that fits it best', () {
        const face = FaceBox(x: 0.42, y: 0.32, width: 0.05, height: 0.05);
        expect(
          visibleDiverMarks(
            const [near, far],
            tags: const [face],
            dismissals: const [],
          ),
          [near],
        );
      });

      test('the far diver dismissed brings back the fish dot on them', () {
        expect(
          fishHidingDiverMarks(
            const [near, far],
            tags: const [nearTag],
            dismissals: [far.box],
          ),
          [near],
        );
      });
    });

    test('a dismissal at an IoU of 0.5 hides the mark', () {
      // The same height, shifted right: overlap 2/3 of the width, IoU 0.5.
      const dismissed = IdentificationBox(
        x: 0.2 + 0.2 / 3,
        y: 0.1,
        width: 0.2,
        height: 0.5,
      );
      expect(
        visibleDiverMarks(
          const [mark],
          tags: const [],
          dismissals: const [dismissed],
        ),
        isEmpty,
      );
    });

    test('a dismissal just under 0.5 does not', () {
      const dismissed = IdentificationBox(
        x: 0.2 + 0.2 / 3 + 0.002,
        y: 0.1,
        width: 0.2,
        height: 0.5,
      );
      expect(
        visibleDiverMarks(
          const [mark],
          tags: const [],
          dismissals: const [dismissed],
        ),
        [mark],
      );
    });

    test('a dismissal hides only the diver it matches best', () {
      // Two divers side by side, a quarter of a box apart: IoU 0.6, both
      // over the threshold. Dismissing one by its own box keeps the other.
      const beside = DetectedBox(
        box: IdentificationBox(x: 0.25, y: 0.1, width: 0.2, height: 0.5),
        score: 0.8,
      );
      final dismissal = mark.box;
      expect(
        visibleDiverMarks(
          const [mark, beside],
          tags: const [],
          dismissals: [dismissal],
        ),
        [beside],
      );
      expect(
        fishHidingDiverMarks(
          const [mark, beside],
          tags: const [],
          dismissals: [dismissal],
        ),
        [beside],
      );
    });

    test('an unnamed fish dot over a shown mark is hidden at IoU 0.5', () {
      const fish = IdentificationBox(
        x: 0.2 + 0.2 / 3,
        y: 0.1,
        width: 0.2,
        height: 0.5,
      );
      const beside = IdentificationBox(
        x: 0.2 + 0.2 / 3 + 0.002,
        y: 0.1,
        width: 0.2,
        height: 0.5,
      );
      expect(fishDotHiddenBy(fish, const [mark]), isTrue);
      expect(fishDotHiddenBy(beside, const [mark]), isFalse);
    });

    test('a named mark still hides fish dots; a dismissed one does not', () {
      const tag = FaceBox(x: 0.2, y: 0.1, width: 0.2, height: 0.5);
      const dismissal = IdentificationBox(
        x: 0.2,
        y: 0.1,
        width: 0.2,
        height: 0.5,
      );
      expect(
        fishHidingDiverMarks(const [mark], tags: const [tag], dismissals: []),
        [mark],
      );
      expect(
        fishHidingDiverMarks(
          const [mark],
          tags: const [],
          dismissals: const [dismissal],
        ),
        isEmpty,
      );
      expect(
        fishHidingDiverMarks(
          const [mark],
          tags: const [tag],
          dismissals: const [dismissal],
        ),
        [mark],
      );
    });
  });

  group('diverMarkNames (issue #5887)', () {
    const left = DetectedBox(
      box: IdentificationBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5),
      score: 0.9,
    );
    const right = DetectedBox(
      box: IdentificationBox(x: 0.6, y: 0.2, width: 0.2, height: 0.5),
      score: 0.7,
    );

    test('each tag names the found diver it covers, by index', () {
      expect(
        diverMarkNames(
          const [left, right],
          const [
            FaceBox(x: 0.6, y: 0.2, width: 0.2, height: 0.5),
            FaceBox(x: 0.12, y: 0.22, width: 0.1, height: 0.1),
          ],
        ),
        {0: 1, 1: 0},
      );
    });

    test('a tag on nobody found names nothing', () {
      expect(
        diverMarkNames(
          const [left, right],
          const [FaceBox(x: 0.4, y: 0.8, width: 0.1, height: 0.1)],
        ),
        isEmpty,
      );
    });
  });

  group('diverPillTags (issue #5887)', () {
    const left = DetectedBox(
      box: IdentificationBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5),
      score: 0.9,
    );

    test('a tag on the diver\'s own box becomes its pill', () {
      expect(
        diverPillTags(
          const [left],
          const [FaceBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5)],
        ),
        {0: 0},
      );
    });

    test('a face tag inside the diver does not', () {
      expect(
        diverPillTags(
          const [left],
          const [FaceBox(x: 0.12, y: 0.22, width: 0.1, height: 0.1)],
        ),
        isEmpty,
      );
    });

    test('of two tags on one diver only the best matching one does', () {
      expect(
        diverPillTags(
          const [left],
          const [
            FaceBox(x: 0.13, y: 0.2, width: 0.2, height: 0.5),
            FaceBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5),
          ],
        ),
        {0: 1},
      );
    });
  });
}
