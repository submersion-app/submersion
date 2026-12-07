import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/profile_progress.dart';

List<DiveProfilePoint> _profile(List<int> seconds) => [
  for (final t in seconds) DiveProfilePoint(timestamp: t, depth: 10),
];

void main() {
  test('reads the cursor\'s share of the profile\'s time', () {
    final profile = _profile([0, 600, 1200, 2400]);
    expect(profileProgressAt(profile, 0), 0);
    expect(profileProgressAt(profile, 1), 0.25);
    expect(profileProgressAt(profile, 3), 1);
  });

  test('measures from the first sample, not from zero', () {
    final profile = _profile([30, 330, 630]);
    expect(profileProgressAt(profile, 1), 0.5);
  });

  test('is null with no cursor or a cursor off the profile', () {
    final profile = _profile([0, 60]);
    expect(profileProgressAt(profile, null), isNull);
    expect(profileProgressAt(profile, 2), isNull);
    expect(profileProgressAt(profile, -1), isNull);
  });

  test('a profile with no length in time reads as done', () {
    expect(profileProgressAt(_profile([0]), 0), 1);
    expect(profileProgressAt(_profile([60, 60]), 1), 1);
  });
}
