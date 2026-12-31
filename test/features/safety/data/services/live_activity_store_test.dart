import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/safety/data/services/live_activity_store.dart';
import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';

void main() {
  late LiveActivityStore store;
  final memory = LiveActivityMemory(
    startedAt: DateTime.utc(2026, 12, 23, 19, 25),
    shownDiveEnd: DateTime.utc(2026, 12, 23, 19, 20),
    dismissedDiveEnd: DateTime.utc(2026, 12, 22, 10),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = LiveActivityStore(await SharedPreferences.getInstance());
  });

  test('is off, with nothing remembered, until switched on', () {
    expect(store.enabled, isFalse);
    expect(store.memory, const LiveActivityMemory());
  });

  test('remembers the activity as true instants', () async {
    await store.saveMemory(memory);

    expect(store.memory, memory);
    expect(store.memory.startedAt!.isUtc, isTrue);
  });

  test('forgets what is no longer set', () async {
    await store.saveMemory(memory);
    await store.saveMemory(const LiveActivityMemory());

    expect(store.memory, const LiveActivityMemory());
  });

  // A swipe is only noticed at the next check, so switching on forgets the
  // running activity as well: off and on again right after a swipe must bring
  // it back.
  test('switching on forgets the activity, switching off keeps it', () async {
    await store.saveMemory(memory);

    await store.setEnabled(false);
    expect(store.memory.dismissedDiveEnd, memory.dismissedDiveEnd);

    await store.setEnabled(true);
    expect(store.enabled, isTrue);
    expect(store.memory, const LiveActivityMemory());
  });
}
