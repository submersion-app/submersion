import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/schedule_policy.dart';
import 'package:submersion/features/planner/domain/services/ascent_line_folding.dart';

List<AscentLeg> _spans(List<(double, double, int)> spans) => [
  for (final (from, to, seconds) in spans)
    (fromDepth: from, toDepth: to, seconds: seconds),
];

void main() {
  group('foldShortSpans', () {
    test('a span shorter than the minimum shares its neighbour\'s line', () {
      expect(
        foldShortSpans(_spans([(50, 21, 190), (21, 18, 20)]), minSeconds: 60),
        _spans([(50, 18, 210)]),
      );
    });

    test('spans that each last the minimum keep a line each', () {
      final spans = _spans([(50, 36, 90), (36, 18, 120)]);
      expect(foldShortSpans(spans, minSeconds: 60), spans);
    });
  });

  group('foldTravelSpans', () {
    List<AscentLeg> fold(
      List<(double, double, int)> spans, {
      required int start,
      required int printed,
      int minSeconds = 1,
    }) => foldTravelSpans(
      _spans(spans),
      minSeconds: minSeconds,
      startSeconds: start,
      previousMinutes: printed,
    );

    test('two lines of a leg that has one minute left to print are one', () {
      // Four minutes from 20:00, after a line already printed at 23.
      const spans = [(50.0, 36.0, 120), (36.0, 18.0, 120)];
      expect(
        fold(spans, start: 1200, printed: 23, minSeconds: 60),
        _spans([(50, 18, 240)]),
      );
      expect(
        fold(spans, start: 1200, printed: 20, minSeconds: 60),
        hasLength(2),
      );
    });

    test('joins spans until the table ends on the leg\'s own minute', () {
      // From 12:00 to 14:00: two lines fit, four would print 16.
      expect(
        fold(
          [(18, 9, 60), (9, 6, 20), (6, 3, 20), (3, 0, 20)],
          start: 720,
          printed: 12,
        ),
        _spans([(18, 9, 60), (9, 0, 60)]),
      );
    });

    test('keeps a line per span while each has a minute to print', () {
      const spans = [(30.0, 21.0, 90), (21.0, 9.0, 120), (9.0, 0.0, 90)];
      expect(fold(spans, start: 1200, printed: 20), _spans(spans));
    });

    test('a leg of under a minute is one line, however often it is cut', () {
      expect(
        fold([(3, 2, 7), (2, 1, 7), (1, 0, 6)], start: 1200, printed: 20),
        _spans([(3, 0, 20)]),
      );
    });

    test('a span rounded away to no time prints no line', () {
      expect(
        fold([(6, 5.999, 0), (5.999, 0, 40)], start: 1200, printed: 20),
        _spans([(5.999, 0, 40)]),
      );
    });

    test('one span stays as it is', () {
      expect(
        fold([(6, 0, 40)], start: 1200, printed: 20),
        _spans([(6, 0, 40)]),
      );
    });
  });
}
