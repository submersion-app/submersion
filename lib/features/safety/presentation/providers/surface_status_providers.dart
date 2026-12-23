import 'package:clock/clock.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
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
  final windowStart = now.subtract(NoFlyService.lookback);
  final inWaterSince = _latest(dives.map((dive) => dive.inWaterSince));
  return SurfaceStatus(
    lastDiveEnd: _latest([
      for (final dive in dives)
        if (dive.inWaterSince == null &&
            dive.endTime.isAfter(windowStart) &&
            !dive.endTime.isAfter(now))
          dive.endTime,
    ]),
    noFly: inWaterSince != null
        ? null
        : const NoFlyService().evaluate(dives: dives, preset: preset, now: now),
    inWaterSince: inWaterSince,
  );
}

DateTime? _latest(Iterable<DateTime?> times) => times.nonNulls.fold(
  null,
  (latest, time) => latest == null || time.isAfter(latest) ? time : latest,
);
