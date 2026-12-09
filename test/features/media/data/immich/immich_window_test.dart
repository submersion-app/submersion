import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/immich/immich_window.dart';

void main() {
  test('a dive window spans entry to exit plus the buffers', () {
    final dive = Dive(
      id: 'd',
      dateTime: DateTime.utc(2026, 5, 1, 10),
      entryTime: DateTime.utc(2026, 5, 1, 10),
      exitTime: DateTime.utc(2026, 5, 1, 10, 50),
    );
    final w = immichDiveWindow(dive, minutesBefore: 30, minutesAfter: 60);
    expect(w.start, DateTime.utc(2026, 5, 1, 9, 30));
    expect(w.end, DateTime.utc(2026, 5, 1, 11, 50));
  });

  test("a dive's media time shift moves the window onto the camera clock", () {
    final dive = Dive(
      id: 'd',
      dateTime: DateTime.utc(2026, 5, 1, 10),
      exitTime: DateTime.utc(2026, 5, 1, 11),
      mediaTimeOffsetSeconds: 3600,
    );
    final w = immichDiveWindow(dive, minutesBefore: 0, minutesAfter: 0);
    expect(w.start, DateTime.utc(2026, 5, 1, 9));
    expect(w.end, DateTime.utc(2026, 5, 1, 10));
  });
}
