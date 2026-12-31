import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/profile_gas_segment.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';

/// Issue #5254: every analysed dive carries its own ESOT (DMAC 35).
void main() {
  // One minute down to 24 m, 120 minutes there, one minute up.
  final timestamps = [for (var t = 0; t <= 122 * 60; t += 60) t];
  final depths = [
    for (final t in timestamps) t == 0 || t == 122 * 60 ? 0.0 : 24.0,
  ];

  double esotOf(List<double> ppO2, List<int> times) {
    var total = 0.0;
    for (var i = 1; i < ppO2.length; i++) {
      total += EsotCalculator.esotForSegment(
        (ppO2[i - 1] + ppO2[i]) / 2,
        times[i] - times[i - 1],
      );
    }
    return total;
  }

  ProfileAnalysis analyze({
    double o2Fraction = 0.21,
    DiveMode diveMode = DiveMode.oc,
    List<ProfileGasSegment>? gasSegments,
    double? setpointHigh,
  }) => ProfileAnalysisService().analyze(
    diveId: 'esot',
    depths: depths,
    timestamps: timestamps,
    o2Fraction: o2Fraction,
    diveMode: diveMode,
    gasSegments: gasSegments,
    setpointHigh: setpointHigh,
  );

  test('a nitrox dive integrates ESOT over its ppO2', () {
    final analysis = analyze(o2Fraction: 0.40);
    final expected = esotOf(analysis.ppO2Curve, timestamps);

    expect(expected, closeTo(120 * 2.02, 6)); // 1.36 bar for 120 min
    expect(analysis.o2Exposure.esot, closeTo(expected, expected * 0.03));
    expect(analysis.esotCurve, isNotNull);
    expect(analysis.esotCurve!.length, depths.length);
    expect(analysis.esotCurve!.first, 0);
    expect(analysis.esotCurve!.last, analysis.o2Exposure.esot);
    expect(analysis.esotGas, EsotGas.enriched);
  });

  test('an air dive has ESOT but is marked air', () {
    final analysis = analyze();
    expect(analysis.o2Exposure.esot, greaterThan(0));
    expect(analysis.esotGas, EsotGas.air);
  });

  test('a gas schedule on air only is still air', () {
    final analysis = analyze(
      gasSegments: const [ProfileGasSegment(startTimestamp: 0, fN2: 0.79)],
    );
    expect(analysis.esotGas, EsotGas.air);
  });

  test('a rebreather dive is marked rebreather', () {
    final analysis = analyze(diveMode: DiveMode.ccr, setpointHigh: 1.3);
    expect(analysis.esotGas, EsotGas.rebreather);
    expect(analysis.o2Exposure.esot, greaterThan(0));
    expect(
      analysis.o2Exposure.esot,
      closeTo(esotOf(analysis.ppO2Curve, timestamps), 1e-9),
    );
  });

  test('a rebreather dive with no loop ppO2 data is unknown, not zero', () {
    final analysis = analyze(diveMode: DiveMode.ccr);
    expect(analysis.o2Exposure.esot, 0);
    expect(analysis.esotGas, EsotGas.unknown);
  });

  test('a switch to EAN50 steps the curve up like OTU', () {
    const bottomOnly = [ProfileGasSegment(startTimestamp: 0, fN2: 0.68)];
    const withSwitch = [
      ProfileGasSegment(startTimestamp: 0, fN2: 0.68),
      ProfileGasSegment(startTimestamp: 100 * 60 + 30, fN2: 0.5),
    ];
    final plain = analyze(o2Fraction: 0.32, gasSegments: bottomOnly);
    final switched = analyze(o2Fraction: 0.32, gasSegments: withSwitch);

    final curve = switched.esotCurve!;
    for (var i = 1; i < curve.length; i++) {
      expect(curve[i], greaterThanOrEqualTo(curve[i - 1]));
    }
    expect(switched.o2Exposure.esot, greaterThan(plain.o2Exposure.esot));
    expect(curve.last, switched.o2Exposure.esot);
    expect(switched.esotGas, EsotGas.enriched);
  });

  test(
    'a repeated sample time adds nothing and keeps one value per sample',
    () {
      const segments = [ProfileGasSegment(startTimestamp: 0, fN2: 0.68)];
      final analysis = ProfileAnalysisService().analyze(
        diveId: 'repeat',
        depths: const [0, 20, 20, 20, 0],
        timestamps: const [0, 60, 60, 1260, 1320],
        o2Fraction: 0.32,
        gasSegments: segments,
      );
      final curve = analysis.esotCurve!;
      expect(curve, hasLength(5));
      expect(curve[2], curve[1]);
      expect(curve.last, analysis.o2Exposure.esot);
      expect(analysis.otuCurve![2], analysis.otuCurve![1]);
    },
  );

  test('a profile with no samples has no ESOT curve', () {
    final analysis = ProfileAnalysisService().analyze(
      diveId: 'empty',
      depths: const [],
      timestamps: const [],
    );
    expect(analysis.esotCurve, isNull);
    expect(analysis.o2Exposure.esot, 0);
  });

  test('OTU and CNS are untouched by ESOT', () {
    const segments = [ProfileGasSegment(startTimestamp: 0, fN2: 0.60)];
    final analysis = analyze(o2Fraction: 0.40, gasSegments: segments);
    expect(analysis.otuCurve!.last, analysis.o2Exposure.otu);
    final noEsot = analysis.o2Exposure.copyWith(esot: 0);
    expect(noEsot.esot, 0);
    expect(noEsot.otu, analysis.o2Exposure.otu);
    expect(noEsot.cnsEnd, analysis.o2Exposure.cnsEnd);
  });

  test('a gauge dive has no ESOT and an unknown gas', () {
    final analysis = analyze(diveMode: DiveMode.gauge);
    expect(analysis.o2Exposure.esot, 0);
    expect(analysis.esotCurve, isNull);
    expect(analysis.esotGas, EsotGas.unknown);
  });

  test('only air leaves a day uncounted', () {
    expect(EsotGas.air.countsAsDivingDay, isFalse);
    expect(EsotGas.enriched.countsAsDivingDay, isTrue);
    expect(EsotGas.rebreather.countsAsDivingDay, isTrue);
    expect(EsotGas.unknown.countsAsDivingDay, isTrue);
  });

  test('O2Exposure keeps its ESOT through copyWith and equality', () {
    const a = O2Exposure(otu: 10, esot: 120);
    expect(a.copyWith(otu: 11).esot, 120);
    expect(a, isNot(const O2Exposure(otu: 10)));
  });
}
