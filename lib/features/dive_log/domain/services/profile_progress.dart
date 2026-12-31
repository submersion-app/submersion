import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// How far through [profile] the sample at [index] is, from 0 at its first
/// sample to 1 at its last, by time. Null when there is no cursor or it is
/// off the profile; 1 for a profile with no length in time.
double? profileProgressAt(List<DiveProfilePoint> profile, int? index) {
  if (index == null || index < 0 || index >= profile.length) return null;
  final first = profile.first.timestamp;
  final span = profile.last.timestamp - first;
  if (span <= 0) return 1;
  return ((profile[index].timestamp - first) / span).clamp(0.0, 1.0);
}
