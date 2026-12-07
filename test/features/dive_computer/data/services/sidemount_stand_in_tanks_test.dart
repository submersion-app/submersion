import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/sidemount_stand_in_tanks.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';

/// Issue #5484: which transmitters a download's samples read, judged as the
/// download stores their pressure series, so a download, a re-parse and the
/// past-dive fix agree on whether a cylinder has readings.
void main() {
  DownloadedDive diveWith(List<ProfileSample> profile) => DownloadedDive(
    startTime: DateTime(2026, 11, 20, 9),
    durationSeconds: 60,
    maxDepth: 10,
    diveMode: DiveMode.oc,
    profile: profile,
  );

  test('a per-transmitter list names every transmitter with a reading', () {
    final dive = diveWith(const [
      ProfileSample(timeSeconds: 0, depth: 1, tankPressures: [200, null]),
      ProfileSample(timeSeconds: 10, depth: 2, tankPressures: [null, 190]),
    ]);

    expect(sampledTankIndicesOf(dive), {0, 1});
  });

  test('a single pressure names its transmitter', () {
    final dive = diveWith(const [
      ProfileSample(timeSeconds: 0, depth: 1, pressure: 200, tankIndex: 1),
    ]);

    expect(sampledTankIndicesOf(dive), {1});
  });

  test('a pressure with no transmitter index is the first one\'s, as its '
      'stored series is', () {
    final dive = diveWith(const [
      ProfileSample(timeSeconds: 0, depth: 1, pressure: 200),
    ]);

    expect(sampledTankIndicesOf(dive), {0});
  });

  test('a dive with no pressures names none', () {
    final dive = diveWith(const [ProfileSample(timeSeconds: 0, depth: 1)]);

    expect(sampledTankIndicesOf(dive), isEmpty);
  });
}
