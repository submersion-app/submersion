import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';

/// The analysis of a 40 m, 30 min air dive that owed deco, so it carries a
/// deco zone (issue #5275).
ProfileAnalysis decoZoneAnalysis() {
  final depths = [
    for (var d = 0.0; d < 40; d += 4) d,
    for (var i = 0; i < 180; i++) 40.0,
    for (var d = 39.0; d > 0; d -= 1.5) d,
    0.0,
  ];
  return ProfileAnalysisService(gfLow: 0.3, gfHigh: 0.7).analyze(
    diveId: 'deco-zone',
    depths: depths,
    timestamps: [for (var i = 0; i < depths.length; i++) i * 10],
  );
}
