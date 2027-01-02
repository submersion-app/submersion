import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/services/dive_profile_matcher.dart';

import '../../../../helpers/profile_match_fixtures.dart';

void main() {
  const matcher = DiveProfileMatcher();
  DepthTrace trace(List<DepthReading> readings) => DepthTrace.of(readings)!;
  final reef = trace(recordDive(reefDive));

  ProfileFit fitOf(double error) => ProfileFit(
    offsetSeconds: 0,
    depthError: error,
    recordedDepthError: error,
    meanDepthDifference: error,
    allowedError: 0.6,
    depthSpread: 6,
  );

  group('DepthTrace', () {
    test('a very short recording is no trace', () {
      expect(
        DepthTrace.of(recordDive(const [(0, 0), (2, 8), (6, 8), (8, 0)])),
        isNull,
      );
    });

    test('no profile, one reading and a dry recording are no trace', () {
      expect(DepthTrace.of(const []), isNull);
      expect(DepthTrace.of(const [(seconds: 0, depth: 10)]), isNull);
      expect(
        DepthTrace.of([
          for (var t = 0; t < 3600; t += 10) (seconds: t, depth: 0.5),
        ]),
        isNull,
      );
    });

    test('unsorted and non-finite readings are tolerated', () {
      final readings = [
        ...recordDive(reefDive).reversed,
        (seconds: 600, depth: double.nan),
      ];
      final fit = matcher.fit(reef, trace(readings))!;
      expect(fit.depthError, closeTo(0, 1e-9));
    });

    test('a timestamp days off does not build a giant grid', () {
      expect(
        DepthTrace.of([...recordDive(reefDive), (seconds: 1 << 40, depth: 0)]),
        isNull,
      );
    });
  });

  group('fit', () {
    test('another computer on the same dive matches', () {
      final other = trace(
        recordDive(reefDive, interval: 4, ripple: 0.3, scale: 1.03),
      );
      final fit = matcher.fit(reef, other)!;
      expect(fit.isMatch, isTrue);
      expect(fit.offsetSeconds.abs(), lessThanOrEqualTo(10));
      expect(fit.score, inInclusiveRange(0.75, 1));
    });

    test('a computer that started at the surface earlier is shifted', () {
      final other = trace(recordDive(reefDive, ripple: 0.2, lead: 900));
      expect(matcher.fit(reef, other)!.offsetSeconds, closeTo(-900, 10));
      expect(matcher.fit(other, reef)!.offsetSeconds, closeTo(900, 10));
      expect(matcher.fit(reef, other)!.isMatch, isTrue);
    });

    test('a different dive of the same depth and length does not match', () {
      final fit = matcher.fit(reef, trace(recordDive(wallDive)));
      expect(fit?.isMatch ?? false, isFalse);
    });

    test('a recording of only the first half does not match', () {
      final half = [
        for (final r in recordDive(reefDive))
          if (r.seconds <= 20 * 60) r,
      ];
      expect(matcher.fit(reef, trace(half)), isNull);
    });

    test('flat dives lie close together and still do not match', () {
      final a = trace(recordDive(const [(0, 0), (1, 4), (39, 4), (40, 0)]));
      final b = trace(
        recordDive(const [(0, 0), (1, 4), (39, 4), (40, 0)], ripple: 0.7),
      );
      final fit = matcher.fit(a, b)!;
      expect(fit.depthError, lessThan(fit.allowedError * 1.5));
      expect(fit.isMatch, isFalse);
    });

    test('time at the surface gives two flat dives no shape', () {
      const pool = [
        (0.0, 0.0),
        (2.0, 0.0),
        (3.0, 4.0),
        (42.0, 4.0),
        (43.0, 0.0),
        (45.0, 0.0),
      ];
      final fit = matcher.fit(
        trace(recordDive(pool, ripple: 0.15)),
        trace(recordDive(pool, ripple: -0.15)),
      )!;
      expect(fit.depthError, lessThan(fit.allowedError));
      expect(fit.isMatch, isFalse);
    });

    test('sensors further apart than fresh and salt water do not match', () {
      final other = trace(recordDive(reefDive, scale: 1.15));
      expect(matcher.fit(reef, other)!.isMatch, isFalse);
    });
  });

  group('pick', () {
    test('takes the one distinctly better fit', () {
      expect(matcher.pick({'a': fitOf(0.2), 'b': fitOf(0.9)})!.key, 'a');
    });

    test('takes none of two equally good fits', () {
      expect(matcher.pick({'a': fitOf(0.2), 'b': fitOf(0.25)}), isNull);
    });

    test('takes none when the best is no match, or there is none', () {
      expect(matcher.pick({'a': fitOf(0.7)}), isNull);
      expect(matcher.pick(const <String, ProfileFit>{}), isNull);
    });
  });
}
