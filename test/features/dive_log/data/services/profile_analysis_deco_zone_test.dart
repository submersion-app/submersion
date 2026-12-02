import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/deco_zone.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';

/// Issue #5275: a logged dive carries its deco zone.

/// A square dive to [depth] for [minutes], up at 9 m/min, then 30 min at 3 m.
({List<double> depths, List<int> times}) _square(double depth, int minutes) {
  final depths = <double>[];
  final times = <int>[];
  var t = 0;
  void add(double d) {
    depths.add(d);
    times.add(t);
    t += 10;
  }

  for (var d = 0.0; d < depth; d += 3) {
    add(d);
  }
  for (var i = 0; i < minutes * 6; i++) {
    add(depth);
  }
  for (var d = depth - 1.5; d > 3; d -= 1.5) {
    add(d);
  }
  for (var i = 0; i < 180; i++) {
    add(3);
  }
  add(0);
  return (depths: depths, times: times);
}

void main() {
  ProfileAnalysis analyze(
    double depth,
    int minutes, {
    DiveEnvironment environment = DiveEnvironment.standard,
    DiveMode diveMode = DiveMode.oc,
  }) {
    final dive = _square(depth, minutes);
    return ProfileAnalysisService(
      gfLow: 0.3,
      gfHigh: 0.7,
      environment: environment,
    ).analyze(
      diveId: 'deco-zone',
      depths: dive.depths,
      timestamps: dive.times,
      diveMode: diveMode,
    );
  }

  test('a deco dive has one value per sample and an entry', () {
    final analysis = analyze(40, 30);
    expect(analysis.hadDecoObligation, isTrue);
    expect(analysis.decoZoneCurve, hasLength(analysis.sampleTimestamps.length));
    expect(analysis.decoZoneCurve.first, lessThan(0));
    expect(analysis.decoZoneEntry!.depthMeters, inInclusiveRange(25, 33));
  });

  test('a reef dive without deco has none', () {
    final analysis = analyze(12, 40);
    expect(analysis.hadDecoObligation, isFalse);
    expect(analysis.decoZoneCurve, isEmpty);
    expect(analysis.decoZoneEntry, isNull);
  });

  test('a rebreather dive with no loop schedule has none', () {
    final analysis = analyze(40, 30, diveMode: DiveMode.ccr);
    expect(analysis.tissueLoadingWithheld, isTrue);
    expect(analysis.decoZoneCurve, isEmpty);
    expect(analysis.decoZoneEntry, isNull);
  });

  test("a computer's deco on a no-deco dive does not bring it back", () {
    final analysis = analyze(12, 40);
    final overlaid = analysis.copyWith(
      ndlCurve: List.filled(analysis.ndlCurve.length, -1),
      ceilingCurve: List.filled(analysis.ndlCurve.length, 6),
    );
    expect(overlaid.hadDecoObligation, isTrue);
    expect(overlaid.decoZoneCurve, isEmpty);
  });

  test('copyWith keeps the curve and the entry', () {
    final analysis = analyze(40, 30);
    final copy = analysis.copyWith(maxDepth: 41);
    expect(copy.decoZoneCurve, analysis.decoZoneCurve);
    expect(copy.decoZoneEntry, analysis.decoZoneEntry);
  });

  test('copyWith replaces the curve and the entry', () {
    final copy = analyze(40, 30).copyWith(
      decoZoneCurve: const [0, 12, 0],
      decoZoneEntry: (seconds: 10, depthMeters: 12),
    );
    expect(copy.decoZoneCurve, [0, 12, 0]);
    expect(copy.decoZoneEntry, (seconds: 10.0, depthMeters: 12.0));
  });

  test('the dive own surface pressure and water are used', () {
    const lake = DiveEnvironment(
      surfacePressureBar: 0.85,
      waterDensityKgM3: 1000,
    );
    final analysis = analyze(40, 30, environment: lake);
    for (final i in [0, 100, analysis.decoStatuses.length - 1]) {
      expect(
        analysis.decoZoneCurve[i],
        closeTo(
          decoZoneMeters(analysis.decoStatuses[i].compartments, lake),
          1e-9,
        ),
      );
    }
  });
}
