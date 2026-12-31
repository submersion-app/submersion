import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/safety/data/services/live_activity_store.dart';
import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/live_activity_decision.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/safety/presentation/providers/surface_status_providers.dart';
import 'package:submersion/features/safety/presentation/surface_status_coordinator.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/mock_providers.dart';

class _FakeBridge implements SurfaceStatusBridge {
  final published = <String>[];
  final log = <String>[];
  final staleTimes = <DateTime?>[];
  LiveActivityPresence shown = LiveActivityPresence.none;
  bool publishes = true;
  bool starts = true;
  LiveActivitySupport supported = LiveActivitySupport.on;

  /// Runs once, inside the next [presence].
  Future<void> Function()? onPresence;

  /// Holds [start] open until completed.
  Completer<void>? startGate;

  @override
  Future<bool> publish(String payload) async {
    if (publishes) published.add(payload);
    return publishes;
  }

  @override
  Future<LiveActivitySupport> support() async => supported;

  @override
  Future<LiveActivityPresence> presence() async {
    final hook = onPresence;
    onPresence = null;
    await hook?.call();
    return shown;
  }

  @override
  Future<bool> start(String payload, {DateTime? staleAt}) async {
    log.add('start');
    staleTimes.add(staleAt);
    await startGate?.future;
    if (starts) shown = LiveActivityPresence.active;
    return starts;
  }

  @override
  Future<void> update(String payload, {DateTime? staleAt}) async {
    log.add('update');
    staleTimes.add(staleAt);
  }

  @override
  Future<void> end() async {
    log.add('end');
    shown = LiveActivityPresence.none;
  }
}

void main() {
  final now = DateTime.utc(2026, 12, 23, 20);
  final end = DateTime.utc(2026, 12, 23, 19, 20);

  SurfaceStatus restricted({Duration later = Duration.zero}) => SurfaceStatus(
    lastDiveEnd: end.add(later),
    noFly: NoFlyStatus(
      until: end.add(later + const Duration(hours: 24)),
      category: NoFlyCategory.deco,
      interval: const Duration(hours: 24),
    ),
  );

  late _FakeBridge bridge;
  late LiveActivityStore store;
  late ProviderContainer container;
  late SurfaceStatusCoordinator coordinator;
  late Future<SurfaceStatus?> Function() status;
  late Locale locale;
  late bool resumed;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    bridge = _FakeBridge();
    store = LiveActivityStore(prefs);
    status = () async => restricted();
    locale = const Locale('en');
    resumed = true;
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
        surfaceStatusBridgeProvider.overrideWithValue(bridge),
        surfaceStatusProvider.overrideWith((ref) => status()),
      ],
    );
    addTearDown(container.dispose);
    coordinator = SurfaceStatusCoordinator(
      container: container,
      locale: () => locale,
      isResumed: () => resumed,
    );
    addTearDown(coordinator.dispose);
  });

  Future<void> settled(void Function() act) =>
      withClock(Clock.fixed(now), () async {
        act();
        await pumpEventQueue();
      });

  Future<void> change(Future<SurfaceStatus?> Function() next) => settled(() {
    status = next;
    container.invalidate(surfaceStatusProvider);
  });

  Future<void> switchTo(bool on) => settled(
    () => container.read(liveActivityEnabledProvider.notifier).set(on),
  );

  Map<String, dynamic> lastPayload() =>
      jsonDecode(bridge.published.last) as Map<String, dynamic>;

  group('publishing', () {
    test('sends the status, and not again while it is the same', () async {
      await settled(coordinator.start);
      expect(lastPayload()['lastDiveEnd'], end.millisecondsSinceEpoch);

      await settled(() => unawaited(coordinator.check()));
      expect(bridge.published, hasLength(1));
    });

    test('sends nothing while the status is unknown', () async {
      status = () async => null;
      await settled(coordinator.start);
      await change(() => Completer<SurfaceStatus?>().future);
      expect(bridge.published, isEmpty);
    });

    test('sends nothing when the status fails, and goes on later', () async {
      status = () async => throw StateError('closed');
      await settled(coordinator.start);
      expect(bridge.published, isEmpty);

      await change(() async => restricted());
      expect(bridge.published, hasLength(1));
    });

    test('sends the empty status, which clears the widget', () async {
      await settled(coordinator.start);
      await change(() async => SurfaceStatus.empty);

      expect(lastPayload()['lastDiveEnd'], isNull);
    });

    test('sends it again in another language or clock', () async {
      await settled(coordinator.start);

      locale = const Locale('de');
      await settled(() => unawaited(coordinator.check()));
      expect(lastPayload()['language'], 'de');

      await settled(
        () => container
            .read(settingsProvider.notifier)
            .setTimeFormat(TimeFormat.twentyFourHour),
      );
      expect(lastPayload()['use24Hour'], isTrue);
      expect(bridge.published, hasLength(3));
    });

    test('tries again after iOS refused it', () async {
      bridge.publishes = false;
      await settled(coordinator.start);

      bridge.publishes = true;
      await settled(() => unawaited(coordinator.check()));
      expect(bridge.published, hasLength(1));
    });
  });

  group('the Live Activity', () {
    test('stays off until switched on, then starts at once', () async {
      await settled(coordinator.start);
      expect(bridge.log, isEmpty);

      await switchTo(true);
      expect(bridge.log, ['start']);
      expect(bridge.staleTimes, [end.add(const Duration(hours: 24))]);
      expect(store.memory.startedAt, now);
    });

    test('ends at once when switched off', () async {
      await store.setEnabled(true);
      await settled(coordinator.start);
      await switchTo(false);

      expect(bridge.log, ['start', 'end']);
      expect(store.enabled, isFalse);
    });

    test('ends when switched off while the dives cannot be read', () async {
      await store.setEnabled(true);
      await settled(coordinator.start);
      await change(() async => throw StateError('closed'));
      expect(bridge.log, ['start']);

      await switchTo(false);

      expect(bridge.log, ['start', 'end']);
    });

    test('ends when switched off while the dives are still read', () async {
      await store.setEnabled(true);
      await settled(coordinator.start);
      await change(() => Completer<SurfaceStatus?>().future);

      await switchTo(false);

      expect(bridge.log, ['start', 'end']);
    });

    test('is started once by a burst, and shows the latest', () async {
      await store.setEnabled(true);
      bridge.startGate = Completer<void>();
      await settled(coordinator.start);
      for (var i = 1; i <= 10; i++) {
        await change(() async => restricted(later: Duration(minutes: i)));
      }
      await settled(bridge.startGate!.complete);

      expect(bridge.log, ['start', 'update']);
      expect(store.memory.shownDiveEnd, end.add(const Duration(minutes: 10)));
    });

    test('is not updated with what it already shows', () async {
      await store.setEnabled(true);
      await settled(coordinator.start);
      await settled(() => unawaited(coordinator.check()));

      expect(bridge.log, ['start']);
    });

    test('that iOS would not start is tried again', () async {
      await store.setEnabled(true);
      bridge.starts = false;
      await settled(coordinator.start);
      expect(store.memory, const LiveActivityMemory());

      bridge.starts = true;
      await settled(() => unawaited(coordinator.check()));
      expect(bridge.log, ['start', 'start']);
      expect(store.memory.startedAt, now);
    });

    test('starts only with the app in front, and ends any time', () async {
      await store.setEnabled(true);
      resumed = false;
      await settled(coordinator.start);
      expect(bridge.log, isEmpty);
      expect(bridge.published, hasLength(1));

      resumed = true;
      await settled(() => unawaited(coordinator.check()));
      resumed = false;
      await change(() async => SurfaceStatus(inWaterSince: now));
      expect(bridge.log, ['start', 'end']);
    });

    test('is updated with the app in the background', () async {
      // A download can finish there, with a longer restriction.
      await store.setEnabled(true);
      await settled(coordinator.start);
      resumed = false;
      await change(() async => restricted(later: const Duration(minutes: 1)));

      expect(bridge.log, ['start', 'update']);
    });

    test('is not asked for while off in iOS Settings', () async {
      await store.setEnabled(true);
      bridge.supported = LiveActivitySupport.offInSettings;
      await settled(coordinator.start);
      expect(bridge.log, isEmpty);

      bridge.supported = LiveActivitySupport.on;
      await settled(() => unawaited(coordinator.check()));
      expect(bridge.log, ['start']);
    });

    test('comes back after being off in iOS Settings', () async {
      await store.setEnabled(true);
      await settled(coordinator.start);

      // Turning them off removes the running one.
      bridge
        ..supported = LiveActivitySupport.offInSettings
        ..shown = LiveActivityPresence.none;
      await settled(() => unawaited(coordinator.check()));
      expect(store.memory, const LiveActivityMemory());

      bridge.supported = LiveActivitySupport.on;
      await settled(() => unawaited(coordinator.check()));
      expect(bridge.log, ['start', 'start']);
    });

    test('swiped away stays away until switched off and on', () async {
      await store.setEnabled(true);
      await settled(coordinator.start);
      bridge.shown = LiveActivityPresence.none;

      await settled(() => unawaited(coordinator.check()));
      expect(bridge.log, ['start']);
      expect(store.memory.dismissedDiveEnd, end);

      await switchTo(false);
      await switchTo(true);
      expect(bridge.log, ['start', 'start']);
    });
  });

  test('a change during a pass that fails is not lost', () async {
    bridge.onPresence = () async {
      await container.read(liveActivityEnabledProvider.notifier).set(true);
      throw StateError('broken');
    };
    await settled(coordinator.start);

    expect(bridge.log, ['start']);
  });

  test('a check reads the no-fly page again too', () async {
    var reads = 0;
    final page = ProviderContainer(
      parent: container,
      overrides: [
        noFlyStatusProvider.overrideWith((ref) async {
          reads++;
          return null;
        }),
      ],
    );
    addTearDown(page.dispose);
    page.listen(noFlyStatusProvider, (_, _) {});
    final own = SurfaceStatusCoordinator(
      container: page,
      locale: () => locale,
      isResumed: () => resumed,
    );
    addTearDown(own.dispose);
    await settled(() => unawaited(own.check()));

    expect(reads, 2);
  });

  // Demo mode closes its gate while this root still runs, then opens the
  // sample logbook, whose dives are not the diver's.
  test('leaves all as it is while the sample logbook is open', () async {
    await store.setEnabled(true);
    await settled(coordinator.start);

    DemoModeGate.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    await change(() async => SurfaceStatus.empty);
    await settled(() => unawaited(coordinator.check()));

    expect(bridge.published, hasLength(1));
    expect(bridge.log, ['start']);
  });

  test('does nothing more once disposed', () async {
    await settled(coordinator.start);
    coordinator.dispose();
    await change(() async => SurfaceStatus.empty);
    await settled(() => unawaited(coordinator.check()));

    expect(bridge.published, hasLength(1));
  });
}
