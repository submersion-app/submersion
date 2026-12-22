import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/presentation/widgets/profile_decimator.dart';

void main() {
  group('decimateProfileIndices', () {
    test('no-op when at or under target', () {
      final depths = List<double>.generate(50, (i) => i.toDouble());
      final r = decimateProfileIndices(
        depths: depths,
        bands: List.filled(50, 0),
        decoTypes: List.filled(50, -1),
        targetPoints: 2000,
      );
      expect(r, List<int>.generate(50, (i) => i));
    });

    test('keeps endpoints, ascends, stays in range, reduces count', () {
      const n = 6000;
      final depths = List<double>.generate(n, (i) => 30 + 5 * (i % 7));
      final r = decimateProfileIndices(
        depths: depths,
        bands: List.filled(n, 0),
        decoTypes: List.filled(n, -1),
        targetPoints: 2000,
      );
      expect(r.first, 0);
      expect(r.last, n - 1);
      for (var i = 1; i < r.length; i++) {
        expect(r[i] > r[i - 1], isTrue); // strictly ascending, in-range
      }
      expect(r.length, lessThan(n));
    });

    test('always keeps the global max-depth spike', () {
      const n = 5000;
      final depths = List<double>.filled(n, 10.0);
      depths[3777] = 42.0; // lone deep spike
      final r = decimateProfileIndices(
        depths: depths,
        bands: List.filled(n, 0),
        decoTypes: List.filled(n, -1),
        targetPoints: 500,
      );
      expect(r.contains(3777), isTrue);
    });

    test('keeps ascent-rate band crossings (no fabricated-safe ascent)', () {
      const n = 5000;
      final depths = List<double>.filled(n, 20.0);
      final bands = List<int>.filled(n, 0); // green
      for (var i = 2500; i < 2520; i++) {
        bands[i] = 2; // brief red excursion
      }
      final r = decimateProfileIndices(
        depths: depths,
        bands: bands,
        decoTypes: List.filled(n, -1),
        targetPoints: 400,
      );
      expect(r.contains(2500), isTrue); // entry crossing kept
      expect(r.contains(2520), isTrue); // exit crossing kept
    });

    test('keeps decoType transitions', () {
      const n = 5000;
      final deco = List<int>.filled(n, 0); // NDL
      for (var i = 4000; i < n; i++) {
        deco[i] = 2; // enters deco
      }
      final r = decimateProfileIndices(
        depths: List<double>.filled(n, 15.0),
        bands: List.filled(n, 0),
        decoTypes: deco,
        targetPoints: 400,
      );
      expect(r.contains(4000), isTrue);
    });
  });

  group('decimateGappedSeriesIndices', () {
    test('returns only the present samples when under budget', () {
      final curve = <int?>[5, null, 7, 8, null, null, 9];

      expect(decimateGappedSeriesIndices(curve), [0, 2, 3, 6]);
    });

    test('keeps the samples either side of every gap above the budget '
        '(#5299)', () {
      // A 1 s logger over 100 minutes, with ten minutes of NDL missing and
      // a value that wanders, so bucket extremes fall inside the runs.
      final curve = <int?>[
        for (var i = 0; i < 6000; i++)
          i >= 3000 && i < 3600 ? null : 600 + (i * 37) % 101,
      ];

      final kept = decimateGappedSeriesIndices(curve, targetPoints: 2000);

      expect(kept, contains(2999));
      expect(kept, contains(3600));
      expect(kept.where((i) => i > 2999 && i < 3600), isEmpty);
      expect(kept.length, lessThan(2100));
      expect(kept, orderedEquals([...kept]..sort()));
    });

    test('stays within [start, end)', () {
      final curve = <int?>[for (var i = 0; i < 5000; i++) i.isEven ? i : null];

      final kept = decimateGappedSeriesIndices(
        curve,
        start: 1000,
        end: 1010,
        targetPoints: 2000,
      );

      expect(kept, [1000, 1002, 1004, 1006, 1008]);
    });

    test('is empty when nothing is present', () {
      expect(decimateGappedSeriesIndices(<int?>[null, null]), isEmpty);
    });
  });
}
