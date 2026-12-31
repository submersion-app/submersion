import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/otu_window_totals.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_provider.dart';

class _EsotProviders {}

final _log = LoggerService.forClass(_EsotProviders);

/// A dive's ESOT (DMAC 35) with what its chain carried in and the run of
/// diving days it belongs to (#5254). Null for a dive not in the log.
///
/// Reads the dive's own diver's dives (#3923) from [esotLookback] before it up
/// to it: a dive later the same day is not this dive's history (issue #407),
/// and a plan nobody dived is not either (issue #3924, see
/// [withoutUndivedPlans]). A failed lookup is reported and rethrown, never
/// read as a diver with nothing carried.
final esotStatusProvider = FutureProvider.family<EsotStatus?, String>((
  ref,
  diveId,
) async {
  final repository = ref.watch(diveRepositoryProvider);
  // Every dive in the chain or the run feeds the status, so it goes stale
  // when any of them is added or removed (as otuRunProvider, issue #974).
  ref.invalidateSelfWhen(repository.watchDivesChanges());
  try {
    final current = await repository.getDiveTimes(diveId);
    if (current == null) return null;

    final entry = current.effectiveEntryTime;
    final windowStart = entry.subtract(esotLookback);
    // A day earlier, so a dive that started before the window and ended in
    // it is read too (the fold then marks what it carries a minimum).
    final inRange = await repository.getDiveTimesInRange(
      windowStart.subtract(otuWindowLookback),
      entry.add(const Duration(days: 1)),
      diverId: current.diverId,
    );
    final all =
        withoutUndivedPlans(current, inRange)
            .where(
              (dive) =>
                  dive.id == diveId || !dive.effectiveEntryTime.isAfter(entry),
            )
            .toList()
          ..sort(
            (a, b) => a.effectiveEntryTime.compareTo(b.effectiveEntryTime),
          );
    // Only the dives the chain and the run can still reach are analysed.
    final history = all.sublist(esotReachStart(all));

    // One-shot awaits (not watches), as the OTU run reads its analyses.
    final analyses = await Future.wait([
      for (final dive in history)
        ref.container.awaitFuture(profileAnalysisProvider(dive.id).future),
    ]);
    // A dive with no profile is read for its gas from its log entry.
    final bare = [
      for (var i = 0; i < history.length; i++)
        if (analyses[i] == null) history[i].id,
    ];
    final logged = bare.isEmpty
        ? const <String, EsotGas>{}
        : {
            for (final dive in await repository.getDivesByIdsWithoutSamples(
              bare,
            ))
              dive.id: esotGasOfLog(dive.diveMode, dive.tanks),
          };

    final dives = [
      for (var i = 0; i < history.length; i++)
        EsotDive(
          id: history[i].id,
          entry: history[i].effectiveEntryTime,
          exit: history[i].effectiveExitTime,
          esot: analyses[i]?.o2Exposure.esot ?? 0,
          gas: analyses[i]?.esotGas ?? logged[history[i].id] ?? EsotGas.air,
        ),
    ];
    return esotStatusFor(
      dives: dives,
      diveId: diveId,
      windowStart: windowStart,
    );
  } catch (e, stackTrace) {
    _log.error(
      'Failed to calculate the ESOT status for: $diveId',
      error: e,
      stackTrace: stackTrace,
    );
    rethrow;
  }
});

/// What a dive with no profile breathed, read from its log entry: a gauge
/// dive is unknown, a rebreather dive is a rebreather, and an open-circuit
/// dive is enriched if any cylinder holds more than 21 % oxygen. One with no
/// gas recorded reads as air, so it leaves its day a rest day.
EsotGas esotGasOfLog(DiveMode mode, List<DiveTank> tanks) => switch (mode) {
  DiveMode.gauge => EsotGas.unknown,
  DiveMode.ccr || DiveMode.scr => EsotGas.rebreather,
  DiveMode.oc =>
    tanks.any((tank) => tank.gasMix.o2 > 21) ? EsotGas.enriched : EsotGas.air,
  DiveMode.freedive ||
  DiveMode.snorkeling ||
  DiveMode.unspecified => EsotGas.unknown,
};

/// The index of the oldest dive in [dives] (sorted by entry, the target
/// last) that the target's ESOT chain or run can still reach. The chain ends
/// at a surface interval of 12 h or more; the run ends at two whole days
/// without a dive (read as if every dive counted, so no day is missed).
int esotReachStart(List<DiveTimes> dives) {
  int? chainStart;
  int? runStart;
  for (var i = dives.length - 1; i > 0; i--) {
    final later = dives[i];
    final earlier = dives[i - 1];
    if (chainStart == null &&
        later.effectiveEntryTime.difference(earlier.effectiveExitTime) >=
            const Duration(hours: 12)) {
      chainStart = i;
    }
    final laterDay = DateTime.utc(
      later.effectiveEntryTime.year,
      later.effectiveEntryTime.month,
      later.effectiveEntryTime.day,
    );
    final earlierDay = lastDayOfDive(
      earlier.effectiveEntryTime,
      earlier.effectiveExitTime,
    );
    if (runStart == null && laterDay.difference(earlierDay).inDays > 2) {
      runStart = i;
    }
    if (chainStart != null && runStart != null) {
      return chainStart < runStart ? chainStart : runStart;
    }
  }
  return 0;
}
