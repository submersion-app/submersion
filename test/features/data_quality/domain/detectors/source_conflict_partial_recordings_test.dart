import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/data_quality/domain/detectors/source_conflict_detector.dart';
import 'package:submersion/features/data_quality/domain/entities/dive_quality_context.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';

import '../../helpers/quality_test_helpers.dart';

/// Issues #5610 and #4574: the Conflicting sources check on recordings that
/// cover only part of the primary's window.
void main() {
  const det = SourceConflictDetector();
  final entry = DateTime.utc(2026, 7, 1, 10);

  // v3 retired the findings partial recordings raised (#5610); v4 retires
  // those a logbook spanning the primary raised (#5925).
  test('v4 retires the findings spanning logbooks raised', () {
    expect(det.version, 4);
  });

  // Issue #5610: recordings that cover only part of the primary's window.
  group('partial recordings', () {
    // A recording of its own, which shows the source was partial.
    const ownTrace = [QualitySample(t: 0, depth: 5)];

    DiveDataSource timed({
      required String id,
      required int startOffset,
      int? duration,
      int? exitOffset,
      bool primary = false,
      double? maxDepth,
      double? waterTemp,
      String? sourceFormat,
    }) => DiveDataSource(
      id: id,
      diveId: 'd1',
      isPrimary: primary,
      sourceFormat: sourceFormat,
      maxDepth: maxDepth,
      duration: duration,
      waterTemp: waterTemp,
      entryTime: entry.add(Duration(seconds: startOffset)),
      exitTime: exitOffset == null
          ? null
          : entry.add(Duration(seconds: exitOffset)),
      importedAt: entry,
      createdAt: entry,
    );

    test('a recording of unknown length but known times is a fragment', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 3000,
            maxDepth: 34,
            waterTemp: 7,
          ),
          timed(
            id: 's',
            startOffset: 600,
            exitOffset: 626,
            maxDepth: 1.8,
            waterTemp: 14,
          ),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a computer log inside a longer logbook runtime is no conflict', () {
      // The logbook counts a pre-dip, the pause and the main dive; the
      // computer recorded only the main dive.
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'log',
            primary: true,
            startOffset: 0,
            duration: 3134,
            maxDepth: 28.8,
          ),
          timed(id: 'dc', startOffset: 1620, duration: 1501, maxDepth: 28.8),
        ],
        sourceSamples: {'dc': ownTrace},
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a downloaded dip inside a long logbook runtime is no conflict '
        'even without linked samples', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(id: 'log', primary: true, startOffset: 0, duration: 10830),
          timed(
            id: 'dc',
            startOffset: 1598,
            duration: 118,
            sourceFormat: 'dive_computer',
          ),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    // Issue #4574: an old UDDF export wrote the bottom time as the dive
    // time. Such a source starts with the primary but has no recording of
    // its own to show it was partial, so its length is still judged.
    test('a source without its own samples is still compared on '
        'duration', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(id: 'p', primary: true, startOffset: 0, duration: 2880),
          timed(id: 'file', startOffset: 0, duration: 480),
        ],
      );
      final out = det.detect(ctx);
      expect(out.single.params['sourceSeconds'], 480);
    });

    test('the window depth is read only from the primary\'s own trace', () {
      // No source is marked primary: the reference is the longest source,
      // whose times need not match the samples the context holds.
      final ctx = makeContext(
        dive: makeTestDive(),
        samples: flatProfile(depth: 10, durationSeconds: 3000),
        sources: [
          timed(id: 'a', startOffset: 0, duration: 3000, maxDepth: 30),
          timed(id: 'b', startOffset: 600, duration: 1200, maxDepth: 29),
        ],
        sourceSamples: {'b': ownTrace},
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a shallow part of a session without a primary is no depth '
        'conflict', () {
      // The longest source reaches 30 m; a second computer recorded only
      // a shallow part of the session. With no primary, nothing tells the
      // reference's depth within that part.
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(id: 'a', startOffset: 0, duration: 3000, maxDepth: 30),
          timed(id: 'b', startOffset: 600, duration: 1200, maxDepth: 8),
        ],
        sourceSamples: {'b': ownTrace},
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a short dip is compared with the primary depth in its window', () {
      final samples = [
        for (var t = 0; t <= 3000; t += 10)
          QualitySample(
            t: t,
            depth: t < 1800 ? 30 : (t >= 2030 && t <= 2130 ? 3.3 : 1),
          ),
      ];
      final ctx = makeContext(
        dive: makeTestDive(),
        samples: samples,
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 3000,
            maxDepth: 30,
          ),
          timed(id: 's', startOffset: 2030, duration: 100, maxDepth: 3.4),
        ],
        sourceSamples: {'s': ownTrace},
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('a partial recording deeper than the primary in its window is '
        'still a conflict', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        samples: flatProfile(depth: 10, durationSeconds: 3000),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 3000,
            maxDepth: 10,
          ),
          timed(id: 's', startOffset: 600, duration: 1200, maxDepth: 25),
        ],
        sourceSamples: {'s': ownTrace},
      );
      final out = det.detect(ctx);
      expect(out.single.params['sourceMaxDepth'], 25);
      expect(out.single.params['primaryMaxDepth'], 10);
    });

    test('a longer recording is still compared on duration', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(id: 'p', primary: true, startOffset: 0, duration: 2400),
          timed(id: 's', startOffset: 0, duration: 3000),
        ],
      );
      expect(det.detect(ctx), hasLength(1));
    });

    test('identical copies of one recording raise one finding', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 2400,
            maxDepth: 30,
          ),
          timed(id: 'copy1', startOffset: 0, duration: 2400, maxDepth: 24),
          timed(id: 'copy2', startOffset: 0, duration: 2400, maxDepth: 24),
        ],
      );
      expect(det.detect(ctx), hasLength(1));
    });

    test('two sources alike but for the water temperature are no copies', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 2400,
            maxDepth: 30,
            waterTemp: 7,
          ),
          timed(
            id: 's',
            startOffset: 0,
            duration: 2400,
            maxDepth: 30,
            waterTemp: 14,
          ),
        ],
      );
      final out = det.detect(ctx);
      expect(out.single.params['sourceTempC'], 14);
    });

    test('a copy of a source that disagrees on temperature raises one '
        'finding', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 2400,
            maxDepth: 30,
            waterTemp: 24,
          ),
          for (final id in ['b', 'c'])
            timed(
              id: id,
              startOffset: 0,
              duration: 2400,
              maxDepth: 30,
              waterTemp: 18,
            ),
        ],
      );
      expect(det.detect(ctx), hasLength(1));
    });

    test('a copy without a temperature is still a copy', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 2400,
            maxDepth: 30,
            waterTemp: 7,
          ),
          timed(id: 'copy', startOffset: 0, duration: 2400, maxDepth: 30),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test('without a primary the reference is the longest by entry to '
        'exit too', () {
      // 'a' knows no duration but runs 50 min from entry to exit; 'b' is
      // a 20 min recording of a shallow part. 'a' is the reference, so
      // 'b' is a part of it, not a deeper dive 'a' fails to match.
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(id: 'a', startOffset: 0, exitOffset: 3000, maxDepth: 30),
          timed(id: 'b', startOffset: 600, duration: 1200, maxDepth: 8),
        ],
        sourceSamples: {'b': ownTrace},
      );
      expect(det.detect(ctx), isEmpty);
    });

    // A second computer whose clock runs ten minutes fast logged one shallow
    // stretch of the dive. The consolidation placed its trace where it
    // belongs; its entry time still carries the clock's error.
    test('the window follows where the dive places the source, not its '
        'clock', () {
      final samples = [
        for (var t = 0; t <= 3000; t += 10)
          QualitySample(t: t, depth: t >= 1500 && t <= 2700 ? 8 : 30),
      ];
      final ctx = makeContext(
        dive: makeTestDive(),
        samples: samples,
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 3000,
            maxDepth: 30,
          ),
          timed(id: 's', startOffset: 2100, duration: 1200, maxDepth: 8.4),
        ],
        sourceSamples: {
          's': [
            for (var t = 1500; t <= 2700; t += 10)
              QualitySample(t: t, depth: 8.4),
          ],
        },
      );
      expect(det.detect(ctx), isEmpty);
    });

    // A logbook primary has no profile, so nothing tells its depth during a
    // second computer's dip: its whole-dive maximum is no reference.
    test('a window the primary trace holds no sample of leaves the depth '
        'unjudged', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'log',
            primary: true,
            startOffset: 0,
            duration: 10800,
            maxDepth: 30,
          ),
          timed(
            id: 'dc',
            startOffset: 600,
            duration: 600,
            maxDepth: 6,
            sourceFormat: 'dive_computer',
          ),
        ],
      );
      expect(det.detect(ctx), isEmpty);
    });

    test(
      'a windowed depth finding says the primary depth is the window\'s',
      () {
        final ctx = makeContext(
          dive: makeTestDive(),
          samples: flatProfile(depth: 10, durationSeconds: 3000),
          sources: [
            timed(
              id: 'p',
              primary: true,
              startOffset: 0,
              duration: 3000,
              maxDepth: 30,
            ),
            timed(id: 's', startOffset: 600, duration: 1200, maxDepth: 25),
          ],
          sourceSamples: {'s': ownTrace},
        );
        final f = det.detect(ctx).single;
        expect(f.params['primaryWindowed'], isTrue);
        expect(f.params['primaryMaxDepth'], 10);
        expect(f.params.containsKey('referenceIsPrimary'), isFalse);
      },
    );

    test('a reference that is only the longest source is marked so', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(id: 'a', startOffset: 0, duration: 3000),
          timed(id: 'b', startOffset: 0, duration: 1200),
        ],
      );
      final f = det.detect(ctx).single;
      expect(f.params['sourceSeconds'], 1200);
      expect(f.params['referenceIsPrimary'], isFalse);
    });

    // A record with neither a duration nor times still has the samples its
    // computer logged: a 26 s trace is a fragment, not a conflict.
    test('a source known only by its own trace is a fragment when short', () {
      final ctx = makeContext(
        dive: makeTestDive(),
        sources: [
          timed(
            id: 'p',
            primary: true,
            startOffset: 0,
            duration: 3000,
            maxDepth: 34,
            waterTemp: 7,
          ),
          DiveDataSource(
            id: 's',
            diveId: 'd1',
            isPrimary: false,
            maxDepth: 1.8,
            waterTemp: 14,
            importedAt: entry,
            createdAt: entry,
          ),
        ],
        sourceSamples: {
          's': const [
            QualitySample(t: 600, depth: 1),
            QualitySample(t: 626, depth: 1.8),
          ],
        },
      );
      expect(det.detect(ctx), isEmpty);
    });
  });
}
