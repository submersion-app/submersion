import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/planner/domain/services/setpoint_change_tracker.dart';

void main() {
  test('marks a line whose setpoint differs from the last loop line', () {
    final tracker = SetpointChangeTracker();
    expect(tracker.changesTo(0.7), isFalse);
    expect(tracker.changesTo(0.7), isFalse);
    expect(tracker.changesTo(1.3), isTrue);
    expect(tracker.changesTo(1.3002), isFalse);
  });

  test('a line off the loop keeps the setpoint in force', () {
    final tracker = SetpointChangeTracker();
    expect(tracker.changesTo(1.3), isFalse);
    expect(tracker.changesTo(null), isFalse);
    expect(tracker.changesTo(1.3), isFalse);
    expect(tracker.changesTo(null), isFalse);
    expect(tracker.changesTo(1.5), isTrue);
  });
}
