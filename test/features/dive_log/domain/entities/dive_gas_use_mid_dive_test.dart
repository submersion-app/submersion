import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Issue #5308: every whole-dive rate divides by the underwater time, with
/// surface intervals in the middle of the dive left out as at its ends, and
/// reads its time and depth from the samples whenever there are some.
void main() {
  Dive dive(List<DiveProfilePoint> profile, {double avgDepth = 10}) => Dive(
    id: 'd',
    dateTime: DateTime(2026),
    runtime: const Duration(minutes: 30),
    avgDepth: avgDepth,
    tanks: const [
      DiveTank(id: 't', volume: 12, startPressure: 200, endPressure: 110),
    ],
    profile: profile,
  );

  // 30 minutes at 10 m with a 10-minute surface interval in the middle.
  final withInterval = [
    for (var t = 0; t <= 1800; t += 30)
      DiveProfilePoint(timestamp: t, depth: t > 600 && t < 1200 ? 0.3 : 10),
  ];

  test('a mid-dive surface interval is no breathing time', () {
    final d = dive(withInterval);
    // From 10:30 to 19:30 the diver was at the surface.
    expect(d.gasUse!.seconds, 1800 - 540);
    // The ascent to the surface and the descent from it still count: 20
    // minutes at 10 m and one minute between 10 m and the surface.
    expect(d.gasUse!.avgDepth, closeTo((1200 * 10 + 60 * 5.15) / 1260, 1e-9));
    // 90 bar over 21 minutes, not over 30.
    final ambient = d.environment.pressureAtDepth(d.gasUse!.avgDepth);
    expect(d.sac, closeTo(90 / 21 / ambient, 1e-9));
  });

  test('a profile with no surface time still sets the time and depth', () {
    final d = dive([
      for (var t = 0; t <= 1500; t += 30)
        DiveProfilePoint(timestamp: t, depth: 12),
    ]);
    // The samples, not the 30-minute runtime and the recorded 10 m.
    expect(d.gasUse!.seconds, 1500);
    expect(d.gasUse!.avgDepth, closeTo(12, 1e-9));
    final ambient = d.environment.pressureAtDepth(12);
    expect(d.sac, closeTo(90 / 25 / ambient, 1e-9));
    expect(d.rmvFor(GasModel.ideal), closeTo(90 * 12 / 25 / ambient, 1e-9));
  });

  test('a recorded average depth of 0 gives no rate, as SQL reads it', () {
    final d = dive(const [], avgDepth: 0);
    expect(d.sac, isNull);
    expect(d.rmvFor(GasModel.real), isNull);
  });
}
