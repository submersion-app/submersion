import 'dart:async';

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/local_day_changes.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/providers/esot_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/otu_window_totals.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/safety/domain/entities/cns_otu_snapshot.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

/// Static inputs for the current diver's CNS/OTU readout, or null when
/// there is no executed dive on record.
///
/// Self-invalidates on dive-table writes (import, sync, edit), same pattern
/// as [noFlyStatusProvider]. The live CNS% is re-derived from this snapshot
/// on every UI tick by [CnsOtuLiveService] rather than cached, so pure
/// elapsed time never makes CNS% stale. The OTU run is a sum, not a formula:
/// it cannot be re-derived from a stale snapshot the way CNS% can, so this
/// provider also refetches when the local day changes, the only moment the
/// run can end without a dive being written.
final cnsOtuSnapshotProvider = FutureProvider<CnsOtuSnapshot?>((ref) async {
  final repository = ref.watch(diveRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchDivesChanges());
  ref.invalidateSelfWhen(localDayChanges());

  final diverId = ref.watch(currentDiverIdProvider);
  // No active diver yet (transient at startup, or a fresh install): report no
  // snapshot rather than folding every diver's dives into one readout.
  if (diverId == null) return null;

  // Dive end times are stored wall-clock-as-UTC, so the "at or before now"
  // bound must be evaluated in the same frame (see wallClockNowUtc's doc and
  // issue #2587 for why DateTime.now().toUtc() is wrong here).
  final now = NoFlyService.wallClockNowUtc();
  final nextMidnight = _nextMidnight(now);

  final lastDive = await repository.getMostRecentDiveTimes(
    diverId: diverId,
    notAfter: now,
  );
  if (lastDive == null) return null;

  // The run is current while its last diving day is today or yesterday, and
  // is counted as it stands today: a day after a diving day goes on into it.
  final lastDay = lastDayOfDive(
    lastDive.effectiveEntryTime,
    lastDive.effectiveExitTime,
  );
  final today = nextMidnight.subtract(const Duration(days: 1));
  final runIsCurrent = !lastDay
      .add(const Duration(days: 2))
      .isBefore(nextMidnight);

  // Independent lookups, run concurrently rather than one after the other.
  final (analysis, otuRun, dive, esot) = await (
    ref.watch(profileAnalysisProvider(lastDive.id).future),
    runIsCurrent
        ? _currentOtuRun(ref, repository, diverId, now, today, nextMidnight)
        : Future<OtuRun?>.value(),
    ref.watch(diveProvider(lastDive.id).future),
    _esotAtLastDive(ref, lastDive.id),
  ).wait;

  return CnsOtuSnapshot(
    lastDiveId: lastDive.id,
    lastDiveEnd: lastDive.effectiveExitInstant,
    // Null when the last dive has no profile: the readout then warns that
    // its exposure is unknown rather than reporting "no load".
    exposure: analysis?.o2Exposure,
    otuRun: otuRun,
    otuRunLastDay: otuRun == null ? null : lastDay,
    computedAt: now,
    // Independent of exposure: null for a gauge-mode or gas-segment-less
    // rebreather dive even when exposure is known (see CnsOtuSnapshot's doc).
    endOfDiveCompartments: analysis?.decoStatuses.lastOrNull?.compartments,
    // The same site conditions profileAnalysisProvider computed those
    // compartments in, so the live projection off-gasses toward the dive's
    // own surface rather than a 1.0 bar sea-level one.
    surfaceEnvironment: dive?.environment ?? DiveEnvironment.standard,
    esot: esot,
  );
});

/// The ESOT status at the end of the last dive, or null when it cannot be
/// read: the readout then leaves ESOT out rather than lose CNS and OTU too.
/// [esotStatusProvider] reports the failure itself.
Future<EsotStatus?> _esotAtLastDive(Ref ref, String diveId) async {
  try {
    return await ref.watch(esotStatusProvider(diveId).future);
  } catch (_) {
    return null;
  }
}

/// OTU over the run of consecutive diving days ending on [lastDay].
///
/// Read up to the end of today, so it can hold a dive that starts later than
/// now (logged ahead of time); its OTU has not been accrued yet, the
/// now-anchored form of otuRunProvider's later-dive guard (#407).
Future<OtuRun> _currentOtuRun(
  Ref ref,
  DiveRepository repository,
  String diverId,
  DateTime now,
  DateTime lastDay,
  DateTime endOfToday,
) async {
  // Plans nobody has dived are excluded; a dive mirrored from a logged dive
  // is not one of them.
  final runDives = await repository.getExecutedDiveTimesInRange(
    otuRunQueryStart(lastDay),
    endOfToday,
    diverId: diverId,
  );
  final accrued = runDives.where(
    (dive) => !dive.effectiveEntryTime.isAfter(now),
  );

  return sumOtuRun(
    dives: accrued,
    lastDay: lastDay,
    to: endOfToday,
    // Await (not watch) to avoid cascading Riverpod invalidations, matching
    // the lookback pattern in profile_analysis_provider.dart.
    analysisOf: (id) =>
        ref.container.awaitFuture(profileAnalysisProvider(id).future),
  );
}

/// Start of the calendar day after [now], in the same wall-clock-as-UTC
/// frame.
DateTime _nextMidnight(DateTime now) =>
    DateTime.utc(now.year, now.month, now.day).add(const Duration(days: 1));
