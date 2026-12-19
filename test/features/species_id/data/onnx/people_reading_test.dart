import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/species_id/data/engines/onnx/pipeline/detector_reading.dart';

/// The sigmoid of [logit] as a 32-bit float, as both engines keep scores.
double _score(double logit) =>
    (Float32List(1)..[0] = 1 / (1 + math.exp(-logit)))[0];

/// A query: its centre, size and logits, one per class.
typedef _Query = ({
  double cx,
  double cy,
  double w,
  double h,
  List<double> logits,
});

List<PipelineBox> _read(
  List<_Query> queries, {
  int classIndex = 1,
  double scoreThreshold = 0.5,
  double suppressIoU = 0.7,
  int maxBoxes = 12,
}) {
  final classes = queries.first.logits.length;
  return readPeople(
    boxes: Float32List.fromList([
      for (final q in queries) ...[q.cx, q.cy, q.w, q.h],
    ]),
    logits: Float32List.fromList([for (final q in queries) ...q.logits]),
    queries: queries.length,
    classes: classes,
    classIndex: classIndex,
    scoreThreshold: scoreThreshold,
    suppressIoU: suppressIoU,
    maxBoxes: maxBoxes,
  );
}

void main() {
  group('readPeople (issue #5887)', () {
    test('scores the chosen class, not the best one', () {
      const query = (
        cx: 0.5,
        cy: 0.5,
        w: 0.2,
        h: 0.2,
        logits: [5.0, -2.0, 4.0],
      );

      expect(_read([query]), isEmpty);
      final kept = _read([query], classIndex: 0);
      expect(kept.single.score, _score(5));
    });

    test('keeps a box at exactly the threshold', () {
      const query = (cx: 0.5, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 0.0]);

      expect(_read([query], scoreThreshold: _score(0)), hasLength(1));
      expect(_read([query], scoreThreshold: 0.51), isEmpty);
    });

    test('clamps to the image and drops an empty box', () {
      final boxes = _read([
        (cx: 0.95, cy: 0.05, w: 0.2, h: 0.2, logits: [0.0, 3.0]),
        (cx: 1.5, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 3.0]),
      ]);

      expect(boxes, hasLength(1));
      expect(boxes.single.x, closeTo(0.85, 1e-6));
      expect(boxes.single.y, 0);
      expect(boxes.single.w, closeTo(0.15, 1e-6));
      expect(boxes.single.h, closeTo(0.15, 1e-6));
    });

    test(
      'drops the weaker of two boxes overlapping at or over suppressIoU',
      () {
        // The second is the first shifted a tenth of its width: an IoU of
        // 0.9 / 1.1, about 0.818.
        const queries = [
          (cx: 0.5, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 3.0]),
          (cx: 0.52, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 2.0]),
        ];

        final suppressed = _read(queries);
        expect(suppressed.single.score, _score(3));
        expect(_read(queries, suppressIoU: 0.82), hasLength(2));
      },
    );

    test('suppresses before it caps', () {
      final boxes = _read([
        (cx: 0.3, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 4.0]),
        (cx: 0.31, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 3.0]),
        (cx: 0.8, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 2.0]),
      ], maxBoxes: 2);

      expect(boxes.map((b) => b.score), [_score(4), _score(2)]);
    });

    test('a NaN logit drops only that query', () {
      final boxes = _read([
        (cx: 0.3, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, double.nan]),
        (cx: 0.8, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 3.0]),
      ]);

      expect(boxes.single.score, _score(3));
    });

    test('an out-of-range classIndex throws RangeError', () {
      const query = (cx: 0.5, cy: 0.5, w: 0.2, h: 0.2, logits: [0.0, 3.0]);

      expect(() => _read([query], classIndex: 2), throwsRangeError);
      expect(() => _read([query], classIndex: -1), throwsRangeError);
    });

    test('readRfdetr still takes the best class', () {
      final boxes = readRfdetr(
        boxes: Float32List.fromList([0.5, 0.5, 0.2, 0.2]),
        logits: Float32List.fromList([5.0, -2.0, 4.0]),
        queries: 1,
        classes: 3,
        scoreThreshold: 0.5,
        maxBoxes: 8,
      );

      expect(boxes.single.score, _score(5));
    });
  });
}
