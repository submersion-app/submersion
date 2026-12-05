import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/dive_log/domain/services/esot_history.dart';

/// Projects the CNS% at the end of the diver's last dive forward to the
/// current moment.
///
/// Unlike [NoFlyService], which anchors a fixed guideline deadline, this
/// recomputes the live value on every call: callers re-evaluate it on each
/// UI tick (see `CnsOtuPage`'s minute timer) rather than caching a stale
/// result from the moment the data was fetched.
///
/// OTU has no equivalent decay: it is tracked over the run of consecutive
/// diving days against the REPEX limit for that run, summed by `sumOtuRun`
/// when the snapshot is fetched. This service only ends the run once a whole
/// day without a dive has passed.
class CnsOtuLiveService {
  const CnsOtuLiveService._();

  /// CNS% remaining at [now], decayed from [cnsAtDiveEnd] over the time
  /// elapsed since [lastDiveEnd] using the same 90-minute half-time formula
  /// as the inter-dive residual lookback ([CnsTable.cnsAfterSurfaceInterval]).
  ///
  /// [lastDiveEnd] and [now] are true instants, not wall-clock-as-UTC: clock
  /// digits gain or lose an hour of recovery across a DST change.
  ///
  /// A [now] at or before [lastDiveEnd] (clock skew, or evaluating right at
  /// the dive's end) applies no decay rather than a negative elapsed span.
  ///
  /// The guard checks the true elapsed [Duration], not whole minutes: a
  /// `now` a few seconds after [lastDiveEnd] must not be mistaken for "at or
  /// before" just because it truncates to 0 minutes.
  static double currentCns({
    required double cnsAtDiveEnd,
    required DateTime lastDiveEnd,
    required DateTime now,
  }) {
    final elapsed = now.difference(lastDiveEnd);
    if (elapsed <= Duration.zero) return cnsAtDiveEnd;
    return CnsTable.cnsAfterSurfaceInterval(cnsAtDiveEnd, elapsed.inMinutes);
  }

  /// [otuRun], counted up to [computedAt]'s day, as it stands at [now]: null
  /// once a whole day has passed since its last day with a dive ([lastDay]),
  /// and carried on into the day after [computedAt] when [now] has reached it
  /// with no refetch yet.
  ///
  /// The snapshot refetches itself at midnight; this keeps the readout from
  /// showing a run that has ended in the moments before that refetch lands
  /// (or while a suspended app catches up).
  ///
  /// [lastDay] and [now] are wall-clock-as-UTC (the dive-time frame; see
  /// `NoFlyService.wallClockNowUtc`), so their calendar days compare
  /// directly.
  static OtuRun? currentOtuRun({
    required OtuRun? otuRun,
    required DateTime? lastDay,
    required DateTime computedAt,
    required DateTime now,
  }) {
    if (otuRun == null || lastDay == null) return null;
    DateTime day(DateTime t) => DateTime.utc(t.year, t.month, t.day);
    final today = day(now);
    final last = day(lastDay);
    if (today.isAfter(DateTime.utc(last.year, last.month, last.day + 1))) {
      return null;
    }
    return today.isAfter(day(computedAt)) ? otuRun.nextDay : otuRun;
  }

  /// The ESOT dose and run at [now], from [atDiveEnd], the status at the end
  /// of the last dive (#5254). The dose recovers over the true time elapsed
  /// since [lastDiveEnd] (both true instants) and clears after a 12 h rest;
  /// the run is read for [today]'s calendar day (wall-clock-as-UTC). Null
  /// when [atDiveEnd] is.
  static EsotStatus? currentEsot({
    required EsotStatus? atDiveEnd,
    required DateTime lastDiveEnd,
    required DateTime now,
    required DateTime today,
  }) {
    if (atDiveEnd == null) return null;
    final dose = atDiveEnd.end.afterInterval(now.difference(lastDiveEnd));
    return EsotStatus(
      esot: 0,
      start: dose,
      end: dose,
      run: atDiveEnd.run.asOf(today),
    );
  }
}
