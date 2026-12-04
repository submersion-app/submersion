import 'package:submersion/core/deco/entities/esot_gas.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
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
    final inRange = await repository.getDiveTimesInRange(
      windowStart,
      entry.add(const Duration(days: 1)),
      diverId: current.diverId,
    );
    final history = withoutUndivedPlans(current, inRange)
        .where(
          (dive) =>
              dive.id == diveId || !dive.effectiveEntryTime.isAfter(entry),
        )
        .toList();

    // One-shot awaits (not watches), as the OTU run reads its analyses.
    final analyses = await Future.wait([
      for (final dive in history)
        ref.container.awaitFuture(profileAnalysisProvider(dive.id).future),
    ]);

    final dives = [
      for (var i = 0; i < history.length; i++)
        EsotDive(
          id: history[i].id,
          entry: history[i].effectiveEntryTime,
          exit: history[i].effectiveExitTime,
          esot: analyses[i]?.o2Exposure.esot ?? 0,
          // No profile: its gas is not read, so its day counts.
          gas: analyses[i]?.esotGas ?? EsotGas.enriched,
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
