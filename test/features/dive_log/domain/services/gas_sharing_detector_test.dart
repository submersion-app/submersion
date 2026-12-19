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
