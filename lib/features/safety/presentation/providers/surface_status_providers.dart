import 'package:clock/clock.dart';

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/data/services/live_activity_store.dart';
import 'package:submersion/features/safety/data/services/surface_status_bridge.dart';
import 'package:submersion/features/safety/domain/entities/surface_status.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/safety/presentation/providers/no_fly_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The active diver's surface interval and flying restriction, from the same
/// dives, preset and classifier as [noFlyStatusProvider].
///
/// Null means unknown (no active diver yet, or settings that did not load),
/// so what is already on the Lock Screen must stay: publishing a guess could
/// show less no-fly time than there is.
final surfaceStatusProvider = FutureProvider<SurfaceStatus?>((ref) async {
  final repository = ref.watch(diveRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchNoFlyInputChanges());

  final diverId = ref.watch(currentDiverIdProvider);
  if (diverId == null) {
    // No diver at all is known to have no dives.
    final divers = await ref.watch(diverCountProvider.future);
    return divers == 0 ? SurfaceStatus.empty : null;
  }

  // Watched before the wait, so a diver switch or a new preset re-runs this.
  ref.watch(settingsProvider.select((s) => s.noFlyPreset));
  if (!await awaitCurrentDiverSettings(ref) || !ref.mounted) return null;
  final preset = ref.read(settingsProvider).noFlyPreset;

  final now = clock.now().toUtc();
  final dives = await recentNoFlyDives(repository, diverId: diverId, now: now);
  if (!ref.mounted) return null;

  final status = _surfaceStatus(dives, preset: preset, now: now);
  refreshAfterNoFly(ref, status.noFly);
  return status;
});

SurfaceStatus _surfaceStatus(
  List<NoFlyDiveInput> dives, {
  required NoFlyPreset preset,
  required DateTime now,
}) {
  final inWaterSince = _latest(dives.map((dive) => dive.inWaterSince));
  NoFlyDiveInput? last;
  for (final dive in dives) {
    if (dive.inWaterSince == null &&
        NoFlyService.isRecent(dive.endTime, now: now) &&
        (last == null || dive.endTime.isAfter(last.endTime))) {
      last = dive;
    }
  }
  return SurfaceStatus(
    lastDiveEnd: last?.endTime,
    lastDiveSiteEnd: last?.siteEndTime,
    noFly: inWaterSince != null
        ? null
        : const NoFlyService().evaluate(dives: dives, preset: preset, now: now),
    inWaterSince: inWaterSince,
  );
}

/// Whether this platform has a widget and a Live Activity to fill. A provider
/// so that tests can stand in for iOS.
final surfaceStatusPlatformProvider = Provider<bool>(
  (ref) => HostPlatform.isIOS,
);

final surfaceStatusBridgeProvider = Provider<SurfaceStatusBridge>(
  (ref) => MethodChannelSurfaceStatusBridge(),
);

/// Whether this device can show Live Activities. Read again on every resume,
/// because the diver may come back from iOS Settings.
final liveActivitySupportProvider = FutureProvider<LiveActivitySupport>(
  (ref) => ref.watch(surfaceStatusBridgeProvider).support(),
);

final liveActivityStoreProvider = Provider<LiveActivityStore>(
  (ref) => LiveActivityStore(ref.watch(sharedPreferencesProvider)),
);

/// The "Live Activity after a dive" switch.
final liveActivityEnabledProvider =
    StateNotifierProvider<LiveActivityEnabledNotifier, bool>(
      (ref) =>
          LiveActivityEnabledNotifier(ref.watch(liveActivityStoreProvider)),
    );

class LiveActivityEnabledNotifier extends StateNotifier<bool> {
  LiveActivityEnabledNotifier(this._store) : super(_store.enabled);

  final LiveActivityStore _store;

  Future<void> set(bool value) async {
    await _store.setEnabled(value);
    if (mounted) state = value;
  }
}

DateTime? _latest(Iterable<DateTime?> times) => times.nonNulls.fold(
  null,
  (latest, time) => latest == null || time.isAfter(latest) ? time : latest,
);
