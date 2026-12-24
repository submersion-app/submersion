import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

void main() {
  final end = DateTime.utc(2026, 12, 23, 19, 20);

  SurfaceStatus surfaced(DateTime at) => SurfaceStatus(
    lastDiveEnd: at,
    noFly: NoFlyStatus(
      until: at.add(const Duration(hours: 24)),
      category: NoFlyCategory.deco,
      interval: const Duration(hours: 24),
    ),
  );

  DateTime after(Duration elapsed) => end.add(elapsed);

  LiveActivityDecision decide({
    bool enabled = true,
    bool allowed = true,
    SurfaceStatus? status,
    LiveActivityPresence presence = LiveActivityPresence.none,
    LiveActivityMemory memory = const LiveActivityMemory(),
    DateTime? now,
  }) => decideLiveActivity(
    enabled: enabled,
    allowed: allowed,
    status: status ?? surfaced(end),
    presence: presence,
    memory: memory,
    now: now ?? after(const Duration(minutes: 5)),
  );

  /// Started five minutes after [end], for that dive.
  final running = LiveActivityMemory(
    startedAt: after(const Duration(minutes: 5)),
    shownDiveEnd: end,
  );

  group('switched off', () {
    test('does nothing with nothing on screen', () {
      expect(decide(enabled: false).action, LiveActivityAction.nothing);
    });

    test('ends one that is running', () {
      final decision = decide(
        enabled: false,
        presence: LiveActivityPresence.active,
        memory: running,
      );

      expect(decision.action, LiveActivityAction.end);
      expect(decision.memory.startedAt, isNull);
      expect(decision.memory.dismissedDiveEnd, isNull);
    });
  });

  test('starts in the no-fly window and remembers when and for what', () {
    final now = after(const Duration(minutes: 5));
    final decision = decide(now: now);

    expect(decision.action, LiveActivityAction.start);
    expect(decision.memory.startedAt, now);
    expect(decision.memory.shownDiveEnd, end);
  });

  test('updates a running one without restarting its eight hours', () {
    final moved = end.add(const Duration(minutes: 3));
    final decision = decide(
      status: surfaced(moved),
      presence: LiveActivityPresence.active,
      memory: running,
      now: after(const Duration(hours: 1)),
    );

    expect(decision.action, LiveActivityAction.update);
    expect(decision.memory.startedAt, running.startedAt);
    expect(decision.memory.shownDiveEnd, moved);
  });

  test('counts the eight hours from now for one it has no record of', () {
    final now = after(const Duration(hours: 1));
    final decision = decide(presence: LiveActivityPresence.active, now: now);

    expect(decision.action, LiveActivityAction.update);
    expect(decision.memory.startedAt, now);
  });

  group('gone within eight hours was swiped away', () {
    final now = after(const Duration(hours: 3));
    final dismissed = decide(memory: running, now: now).memory;

    test('so it stays away', () {
      final decision = decide(memory: running, now: now);

      expect(decision.action, LiveActivityAction.nothing);
      expect(decision.memory.dismissedDiveEnd, end);
    });

    test('and stays away long after the eight hours', () {
      expect(
        decide(memory: dismissed, now: after(const Duration(hours: 20))).action,
        LiveActivityAction.nothing,
      );
    });

    test('and through a download that nudges the end by up to 10 min', () {
      expect(
        decide(
          status: surfaced(end.add(const Duration(minutes: 10))),
          memory: dismissed,
          now: now,
        ).action,
        LiveActivityAction.nothing,
      );
    });

    test('and when the phone lands further west, where it reads the end '
        'later', () {
      final landed = surfaced(
        end.add(const Duration(hours: 7)),
      ).copyWith(lastDiveSiteEnd: () => end);
      final later = after(const Duration(hours: 10));

      expect(
        decide(status: landed, memory: dismissed, now: later).action,
        LiveActivityAction.nothing,
      );
    });

    test('until the next dive', () {
      final decision = decide(
        status: surfaced(end.add(const Duration(minutes: 11))),
        memory: dismissed,
        now: now,
      );

      expect(decision.action, LiveActivityAction.start);
      expect(decision.memory.dismissedDiveEnd, isNull);
    });
  });

  group('gone because Live Activities are off in iOS Settings', () {
    final now = after(const Duration(hours: 3));

    test('is no swipe, so it comes back once they are on', () {
      final off = decide(allowed: false, memory: running, now: now);

      expect(off.action, LiveActivityAction.nothing);
      expect(off.memory, const LiveActivityMemory());
      expect(
        decide(memory: off.memory, now: now).action,
        LiveActivityAction.start,
      );
    });

    test('leaves an earlier swipe in force', () {
      final swiped = LiveActivityMemory(dismissedDiveEnd: end);
      final off = decide(allowed: false, memory: swiped, now: now);

      expect(off.memory, swiped);
      expect(
        decide(memory: off.memory, now: now).action,
        LiveActivityAction.nothing,
      );
    });
  });

  group('eight hours after it started, iOS ended it', () {
    final now = after(const Duration(hours: 9));

    for (final presence in [
      LiveActivityPresence.none,
      LiveActivityPresence.ended,
    ]) {
      test('so a new one starts (${presence.name})', () {
        final decision = decide(presence: presence, memory: running, now: now);

        expect(decision.action, LiveActivityAction.start);
        expect(decision.memory.startedAt, now);
      });
    }
  });

  group('outside the no-fly window', () {
    final cases = {
      'in the water': surfaced(end).copyWith(inWaterSince: () => end),
      'window over': SurfaceStatus(lastDiveEnd: end),
      'no recent dives': SurfaceStatus.empty,
    };

    cases.forEach((name, status) {
      for (final presence in [
        LiveActivityPresence.active,
        LiveActivityPresence.ended,
      ]) {
        test('ends it: $name (${presence.name})', () {
          final decision = decide(
            status: status,
            presence: presence,
            memory: running,
          );

          expect(decision.action, LiveActivityAction.end);
          expect(decision.memory.startedAt, isNull);
          expect(decision.memory.dismissedDiveEnd, isNull);
        });
      }

      test('starts none: $name', () {
        expect(decide(status: status).action, LiveActivityAction.nothing);
      });
    });
  });

  test('ending it for a dive does not count as a swipe afterwards', () {
    final ended = decide(
      status: SurfaceStatus.empty,
      presence: LiveActivityPresence.active,
      memory: running,
    ).memory;

    expect(decide(memory: ended).action, LiveActivityAction.start);
  });
}
