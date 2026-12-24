import 'dart:async';

import 'package:clock/clock.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/domain/services/no_fly_instants.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Active flying-after-diving restriction for the current diver, or null.
/// Its [NoFlyStatus.until] is a true UTC instant.
///
/// Self-invalidates on dive and dive site writes (import, sync, edit). The
/// countdown display refreshes in the UI layer; this provider anchors the
/// deadline.
final noFlyStatusProvider = FutureProvider<NoFlyStatus?>((ref) async {
  final repository = ref.watch(diveRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchNoFlyInputChanges());

  final diverId = ref.watch(currentDiverIdProvider);
  final preset = ref.watch(settingsProvider.select((s) => s.noFlyPreset));

  // No active diver yet (transient at startup, or a fresh install): report no
  // restriction rather than folding every diver's dives into one countdown.
  // `getNoFlyDiveInputs` drops its diver filter when diverId is null, which
  // would otherwise scan the whole logbook.
  if (diverId == null) return null;

  final status = await activeNoFlyStatus(
    repository,
    diverId: diverId,
    preset: preset,
    now: clock.now().toUtc(),
  );

  refreshAfterNoFly(ref, status);
  return status;
});

/// Recomputes the calling provider just past the deadline of [status].
///
/// The status is a snapshot: nothing writes to the dive table when a
/// restriction naturally expires. Without this the provider (and the
/// dashboard alert that reads it) would keep reporting an expired restriction
/// until the next dive write.
void refreshAfterNoFly(Ref ref, NoFlyStatus? status) {
  if (status == null) return;
  final untilExpiry = status.until.difference(clock.now().toUtc());
  if (untilExpiry <= Duration.zero) return;
  final timer = Timer(
    untilExpiry + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
}

/// The restriction in force for [diverId] at [now], a true UTC instant, or
/// null when there is none.
Future<NoFlyStatus?> activeNoFlyStatus(
  DiveRepository repository, {
  required String diverId,
  required NoFlyPreset preset,
  required DateTime now,
}) async {
  final dives = await recentNoFlyDives(repository, diverId: diverId, now: now);
  return const NoFlyService().evaluate(dives: dives, preset: preset, now: now);
}

/// How far two zones' clocks can be apart (UTC-12 and UTC+14), rounded up:
/// the most a stored time can differ from the phone's digits for one moment.
const _zoneSpread = Duration(days: 2);

/// The dives of [diverId] that may still count for no-fly at [now], a true
/// UTC instant. Their end times are true UTC instants too.
///
/// Dive end times are stored wall-clock-as-UTC. They become real instants
/// before a guideline interval is added: compared against the true UTC
/// instant as stored, a dive that just surfaced east of UTC looked like a
/// future dive and was ignored (issue #2587), and interval arithmetic on
/// clock digits is an hour off across a DST change. [noFlyEndInstant] says in
/// which zone each is read (issue #5255).
///
/// The query compares stored digits, so its bound is padded to cover any two
/// zones; [NoFlyService.evaluate] applies the exact lookback.
Future<List<NoFlyDiveInput>> recentNoFlyDives(
  DiveRepository repository, {
  required String diverId,
  required DateTime now,
}) async {
  final phoneDigits = asWallClockUtc(now.toLocal());
  final stored = await repository.getNoFlyDiveInputs(
    since: phoneDigits.subtract(NoFlyService.lookback + _zoneSpread),
    diverId: diverId,
    // A draft still in the water ends now (issue #637).
    now: phoneDigits,
  );
  return [
    for (final dive in stored)
      NoFlyDiveInput(
        endTime: noFlyEndInstant(dive, now: now),
        hadDecoObligation: dive.hadDecoObligation,
        latitude: dive.latitude,
        longitude: dive.longitude,
        inWaterSince: noFlyInWaterInstant(dive, now: now),
        siteEndTime: noFlySiteEndInstant(dive),
      ),
  ];
}
