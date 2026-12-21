import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/services/gas_sharing_detector.dart';

/// Issue #5709: two divers sharing one cylinder show in their two pressure
/// series together.
void main() {
  const detector = GasSharingDetector();
  const diveSeconds = 3000;

  /// A square dive to [depth] metres with a reading every ten seconds.
  List<GasSharingSample> depths({double depth = 20, int shift = 0}) => [
    for (var t = 0; t <= diveSeconds; t += 10) (t: t + shift, value: depth),
  ];

  /// A cylinder from 200 bar that drops [rate] bar a minute, and
  /// [inPeriod] bar a minute between [from] and [to].
  List<GasSharingSample> pressures({
    double rate = 3,
    double? inPeriod,
    int from = 1200,
    int to = 1680,
    int step = 10,
    int shift = 0,
  }) {
    final samples = <GasSharingSample>[];
    var bar = 200.0;
    for (var t = 0; t <= diveSeconds; t += step) {
      samples.add((t: t + shift, value: bar));
      final shared = inPeriod != null && t >= from && t < to;
      bar -= (shared ? inPeriod : rate) * step / 60;
    }
    return samples;
  }

  GasSharingSeries series(
    List<GasSharingSample> pressure, {
    double depth = 20,
    int shift = 0,
  }) => GasSharingSeries(
    depths: depths(depth: depth, shift: shift),
    pressures: pressure,
  );

  test('the receiver has one period with a ratio near zero', () {
    final periods = detector.detect(
      own: series(pressures(inPeriod: 0)),
      buddy: series(pressures(inPeriod: 6)),
      buddyStartOffsetSeconds: 0,
    );

    expect(periods, hasLength(1));
    expect(periods.single.startTimestamp, closeTo(1200, 60));
    expect(periods.single.endTimestamp, closeTo(1680, 60));
    expect(periods.single.rateRatio, lessThan(0.2));
    expect(periods.single.isDonor, isFalse);
  });

  test('the donor has the same period with a ratio near two', () {
    final periods = detector.detect(
      own: series(pressures(inPeriod: 6)),
      buddy: series(pressures(inPeriod: 0)),
      buddyStartOffsetSeconds: 0,
    );

    expect(periods, hasLength(1));
    expect(periods.single.rateRatio, closeTo(2, 0.3));
    expect(periods.single.isDonor, isTrue);
  });

  test('two normal divers have no period', () {
    expect(
      detector.detect(
        own: series(pressures()),
        buddy: series(pressures(rate: 4)),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('a flat cylinder alone is not a share', () {
    // The buddy's cylinder keeps its usual rate, so nobody supplied the gas.
    expect(
      detector.detect(
        own: series(pressures(inPeriod: 0)),
        buddy: series(pressures()),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('hard work alone is not a share', () {
    expect(
      detector.detect(
        own: series(pressures(inPeriod: 6)),
        buddy: series(pressures()),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('a period under two minutes is not reported', () {
    expect(
      detector.detect(
        own: series(pressures(inPeriod: 0, to: 1260)),
        buddy: series(pressures(inPeriod: 6, to: 1260)),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  // Review of #5711: a window centre judges a share only once the window is
  // mostly inside it, so the run of centres is shorter than the share. The
  // two-minute minimum applies to the share's estimated edges.
  for (final seconds in [120, 150]) {
    test('a share of exactly $seconds s is reported at its length', () {
      final periods = detector.detect(
        own: series(pressures(inPeriod: 0, to: 1200 + seconds)),
        buddy: series(pressures(inPeriod: 6, to: 1200 + seconds)),
        buddyStartOffsetSeconds: 0,
      );

      expect(periods, hasLength(1));
      expect(periods.single.startTimestamp, closeTo(1200, 10));
      expect(periods.single.endTimestamp, closeTo(1200 + seconds, 10));
    });
  }

  // A donor whose rate rises only to 1.6 times its usual one (a light
  // breather on a heavy breather's cylinder) passes its test later in each
  // window than the receiver passes its own, so the edges lie further out.
  test('a light two-minute share is reported at its length', () {
    final periods = detector.detect(
      own: series(pressures(inPeriod: 4.8, to: 1320)),
      buddy: series(pressures(inPeriod: 0, to: 1320)),
      buddyStartOffsetSeconds: 0,
    );

    expect(periods, hasLength(1));
    expect(periods.single.isDonor, isTrue);
    expect(periods.single.startTimestamp, closeTo(1200, 10));
    expect(periods.single.endTimestamp, closeTo(1320, 10));
  });

  // Review of #5711: window centres fall every 10 s, so a share that starts
  // between two of them must measure the same as one that starts on one.
  for (final donor in [6.0, 4.8]) {
    for (final from in [1200, 1203, 1205, 1208]) {
      test('a two-minute share from $from s at $donor bar/min, read every '
          'second, is reported at its length', () {
        final periods = detector.detect(
          own: series(
            pressures(inPeriod: 0, from: from, to: from + 120, step: 1),
          ),
          buddy: series(
            pressures(inPeriod: donor, from: from, to: from + 120, step: 1),
          ),
          buddyStartOffsetSeconds: 0,
        );

        expect(periods, hasLength(1));
        expect(periods.single.startTimestamp, closeTo(from, 2));
        expect(periods.single.endTimestamp, closeTo(from + 120, 2));
      });
    }
  }

  test('a share of 90 s is not reported', () {
    expect(
      detector.detect(
        own: series(pressures(inPeriod: 0, to: 1290)),
        buddy: series(pressures(inPeriod: 6, to: 1290)),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('divers at different depths did not share', () {
    expect(
      detector.detect(
        own: series(pressures(inPeriod: 0)),
        buddy: series(pressures(inPeriod: 6), depth: 28),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('a transmitter dropout is not a flat cylinder', () {
    // The receiver's series has no reading in the period at all.
    final dropout = [
      for (final s in pressures())
        if (s.t < 1200 || s.t >= 1680) s,
    ];
    expect(
      detector.detect(
        own: series(dropout),
        buddy: series(pressures(inPeriod: 6)),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('a cylinder that gains pressure is not judged', () {
    expect(
      detector.detect(
        own: series(pressures(inPeriod: -2)),
        buddy: series(pressures(inPeriod: 6)),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });

  test('the period is on the own timeline when the buddy started later', () {
    final periods = detector.detect(
      own: series(pressures(inPeriod: 0)),
      // The buddy's computer started 60 s later, so its samples carry
      // timestamps 60 s smaller for the same moment.
      buddy: series(pressures(inPeriod: 6, shift: -60), shift: -60),
      buddyStartOffsetSeconds: 60,
    );

    expect(periods, hasLength(1));
    expect(periods.single.startTimestamp, closeTo(1200, 60));
  });

  // Review of #5711: each series is timed from its own start, so two divers
  // who entered together line up at a shift near 0 whatever their clocks
  // say, and the clocks of two dive computers are often minutes apart.
  test('a buddy whose clock is five minutes off is lined up by the '
      'profiles', () {
    // Down to 20 m over two minutes and up over the last three, so the
    // profiles agree at one shift only.
    final shaped = [
      for (var t = 0; t <= diveSeconds; t += 10)
        (
          t: t,
          value: t < 120
              ? t / 6
              : t > diveSeconds - 180
              ? (diveSeconds - t) / 9
              : 20.0,
        ),
    ];
    final periods = detector.detect(
      own: GasSharingSeries(depths: shaped, pressures: pressures(inPeriod: 0)),
      buddy: GasSharingSeries(
        depths: shaped,
        pressures: pressures(inPeriod: 6),
      ),
      // The two entered together; the buddy's clock runs 300 s fast.
      buddyStartOffsetSeconds: 300,
    );

    expect(periods, hasLength(1));
    expect(periods.single.startTimestamp, closeTo(1200, 30));
    expect(periods.single.endTimestamp, closeTo(1680, 30));
  });

  test('two periods in one dive are two findings', () {
    List<GasSharingSample> twice(double inPeriod) {
      final samples = <GasSharingSample>[];
      var bar = 200.0;
      for (var t = 0; t <= diveSeconds; t += 10) {
        samples.add((t: t, value: bar));
        final shared = (t >= 600 && t < 900) || (t >= 1800 && t < 2100);
        bar -= (shared ? inPeriod : 3) * 10 / 60;
      }
      return samples;
    }

    final periods = detector.detect(
      own: series(twice(0)),
      buddy: series(twice(6)),
      buddyStartOffsetSeconds: 0,
    );

    expect(periods, hasLength(2));
  });

  group('detectAll', () {
    test('a buddy who shared nothing does not hide one who did', () {
      // Issue #5709 review: in a team of three the nearest buddy may not be
      // the one the diver shared with.
      final periods = detector.detectAll(
        own: series(pressures(inPeriod: 0)),
        buddies: [
          (series: series(pressures(rate: 4)), startOffsetSeconds: 0),
          (series: series(pressures(inPeriod: 6)), startOffsetSeconds: 0),
        ],
      );

      expect(periods, hasLength(1));
      expect(periods.single.isDonor, isFalse);
    });

    test('one share seen with two buddies is one period', () {
      final periods = detector.detectAll(
        own: series(pressures(inPeriod: 6)),
        buddies: [
          (series: series(pressures(inPeriod: 0)), startOffsetSeconds: 0),
          (series: series(pressures(inPeriod: 0)), startOffsetSeconds: 0),
        ],
      );

      expect(periods, hasLength(1));
    });

    test('periods with two buddies come back in time order', () {
      /// A cylinder at 3 bar a minute, and [inPeriod] bar a minute in
      /// [ranges].
      List<GasSharingSample> during(List<(int, int)> ranges, double inPeriod) {
        final samples = <GasSharingSample>[];
        var bar = 200.0;
        for (var t = 0; t <= diveSeconds; t += 10) {
          samples.add((t: t, value: bar));
          final shared = ranges.any((r) => t >= r.$1 && t < r.$2);
          bar -= (shared ? inPeriod : 3) * 10 / 60;
        }
        return samples;
      }

      final periods = detector.detectAll(
        own: series(during([(600, 900), (1800, 2100)], 0)),
        // The nearest buddy shared the later period, the other the earlier.
        buddies: [
          (series: series(during([(1800, 2100)], 6)), startOffsetSeconds: 0),
          (series: series(during([(600, 900)], 6)), startOffsetSeconds: 0),
        ],
      );

      expect(periods, hasLength(2));
      expect(periods.first.startTimestamp, closeTo(600, 60));
      expect(periods.last.startTimestamp, closeTo(1800, 60));
    });

    test('no buddies, no periods', () {
      expect(
        detector.detectAll(own: series(pressures()), buddies: const []),
        isEmpty,
      );
    });
  });

  test('a long dive sampled every second is judged like a sparse one', () {
    // The mean depth of each window is read from its own samples, not by
    // scanning the profile from the start for every step.
    const long = 6 * 3600;
    List<GasSharingSample> dense({double depth = 20}) => [
      for (var t = 0; t <= long; t++) (t: t, value: depth),
    ];
    List<GasSharingSample> drop(double? inPeriod) {
      final samples = <GasSharingSample>[];
      var bar = 200.0;
      for (var t = 0; t <= long; t += 10) {
        samples.add((t: t, value: bar));
        final shared = inPeriod != null && t >= 9000 && t < 9480;
        bar -= (shared ? inPeriod : 0.4) * 10 / 60;
      }
      return samples;
    }

    final periods = detector.detect(
      own: GasSharingSeries(depths: dense(), pressures: drop(0)),
      buddy: GasSharingSeries(depths: dense(), pressures: drop(0.8)),
      buddyStartOffsetSeconds: 0,
    );

    expect(periods, hasLength(1));
    expect(periods.single.startTimestamp, closeTo(9000, 60));
  });

  test('a dive too short for a usual rate has no period', () {
    GasSharingSeries short(double inPeriod) => GasSharingSeries(
      depths: [for (var t = 0; t <= 200; t += 10) (t: t, value: 20)],
      pressures: [
        for (var t = 0; t <= 200; t += 10) (t: t, value: 200 - inPeriod * t),
      ],
    );
    expect(
      detector.detect(
        own: short(0),
        buddy: short(0.1),
        buddyStartOffsetSeconds: 0,
      ),
      isEmpty,
    );
  });
}
