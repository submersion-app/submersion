import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/domain/contour_label_placement.dart';

typedef Line = ({List<Offset> points, String text, bool isMajor});

Size measure(String text) => const Size(60, 14);
const viewport = Size(1200, 800);

List<PlacedLabel> place(List<Line> lines) =>
    placeContourLabels(lines: lines, measure: measure, viewport: viewport);

Line line(List<Offset> points, {String text = '10 m', bool isMajor = false}) =>
    (points: points, text: text, isMajor: isMajor);

Rect boxOf(PlacedLabel l) {
  final s = measure(l.text);
  final c = math.cos(l.angle).abs();
  final n = math.sin(l.angle).abs();
  return Rect.fromCenter(
    center: l.center,
    width: s.width * c + s.height * n,
    height: s.width * n + s.height * c,
  );
}

void main() {
  test('a long straight line gets a label every 280 px that fits', () {
    final labels = place([
      line([const Offset(100, 400), const Offset(1100, 400)]),
    ]);
    // At 140, 420 and 700 px along; the fourth, at 980, would run off the
    // line's end.
    expect(labels, hasLength(3));
    for (final (i, x) in [240.0, 520.0, 800.0].indexed) {
      expect(labels[i].center.dx, closeTo(x, 1e-9));
    }
    expect(labels.every((l) => l.center.dy == 400), isTrue);
    expect(labels.every((l) => l.text == '10 m'), isTrue);
  });

  test('text is never upside down', () {
    final leftward = place([
      line([const Offset(1100, 400), const Offset(100, 400)]),
    ]);
    expect(leftward.first.angle, closeTo(0, 1e-9));

    final steep = place([
      line([const Offset(600, 50), const Offset(400, 750)]),
    ]);
    for (final label in steep) {
      expect(label.angle, greaterThan(-math.pi / 2));
      expect(label.angle, lessThanOrEqualTo(math.pi / 2));
    }
  });

  test('labels of crossing lines never overlap', () {
    final labels = place([
      line([const Offset(100, 400), const Offset(1100, 400)]),
      line([const Offset(600, 0), const Offset(600, 800)], text: '20 m'),
      line([const Offset(100, 100), const Offset(1100, 700)], text: '30 m'),
    ]);
    for (var i = 0; i < labels.length; i++) {
      for (var j = i + 1; j < labels.length; j++) {
        expect(
          boxOf(labels[i]).overlaps(boxOf(labels[j])),
          isFalse,
          reason: '${labels[i].text} and ${labels[j].text}',
        );
      }
    }
  });

  test('where a major and a minor line compete, the major wins', () {
    final labels = place([
      line([const Offset(100, 400), const Offset(1100, 400)], text: '20 m'),
      line(
        [const Offset(100, 405), const Offset(1100, 405)],
        text: '25 m',
        isMajor: true,
      ),
    ]);
    expect(labels.map((l) => l.text).toSet(), {'25 m'});
  });

  test('a line too short to hold its label gets none', () {
    expect(
      place([
        line([const Offset(500, 400), const Offset(540, 400)]),
      ]),
      isEmpty,
    );
  });

  test('a sharp bend is not labelled across its corner', () {
    // A hairpin: up 200 px then straight back down beside itself.
    final labels = place([
      line([
        const Offset(500, 600),
        const Offset(500, 460),
        const Offset(505, 460),
        const Offset(505, 600),
      ]),
    ]);
    for (final label in labels) {
      expect(label.center.dy, isNot(closeTo(460, 20)));
    }
  });

  test('labels stay inside the viewport', () {
    final labels = place([
      line([const Offset(-500, 10), const Offset(1700, 10)]),
    ]);
    for (final label in labels) {
      final box = boxOf(label);
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.left, greaterThanOrEqualTo(0));
      expect(box.right, lessThanOrEqualTo(viewport.width));
    }
  });
}
