import 'dart:async';
import 'dart:collection';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_analysis_release.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/safety_review_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Outcome of a [SafetyReviewSweep.run].
class SafetyReviewSweepResult {
  /// Dives visited, including those that failed analysis. Mirrors the progress
  /// bar's position rather than a success count.
  final int swept;

  /// Dives whose analysis threw. They stay unanalyzed and recompute lazily.
  final int failed;

  /// True when the caller's isCancelled callback stopped the sweep early.
  final bool cancelled;

  const SafetyReviewSweepResult({
    required this.swept,
    required this.failed,
    required this.cancelled,
  });

  static const empty = SafetyReviewSweepResult(
    swept: 0,
    failed: 0,
    cancelled: false,
  );
}

/// Runs the post-dive safety review over a logbook, persisting each result.
///
/// Shared by the manual Settings sweep and the post-restore sweep so the
/// invalidate-before-read invariant below lives in exactly one place.
class SafetyReviewSweep {
  final Ref _ref;

  const SafetyReviewSweep(this._ref);

  /// Profile analysis carries residual tissue, CNS, and OTU state forward
  /// from earlier dives. Sweeping in that same order primes the provider cache
  /// one dive at a time instead of making the first newest dive recursively
  /// analyze much of the logbook before progress can advance.
  static const oldestFirstSort = SortState<DiveSortField>(
    field: DiveSortField.date,
    direction: SortDirection.ascending,
  );

  /// How many of the most recently swept dives keep their analysis loaded.
  ///
  /// Each dive's analysis reads the dive before it (residual tissue and CNS)
  /// and every earlier dive that day (residual OTU), so the trail has to
  /// cover a dive day or the next dive replays the chain behind it. Older
  /// dives are released as the sweep moves on: an analysis is otherwise held
  /// for `diveDataRetention`, and a library-wide pass would keep every dive
  /// analysed in that window (#4254).
  static const warmTrail = 8;

  /// How often a cancel is looked for while a dive is being analysed.
  static const cancelPollInterval = Duration(milliseconds: 250);

  /// Analyzes every dive matching [diverId] (null means every diver), or
  /// exactly [diveIds] when supplied.
  ///
  /// Pass [diveIds] when the caller has already resolved the set and the
  /// container is scoped to match it: the post-restore sweep runs one pass per
  /// diver, each in a container pinned to that diver's settings, so it supplies
  /// the ids rather than re-deriving them here. [diverId] is ignored then.
  ///
  /// [onProgress] fires once with (0, total) to size a progress bar, then after
  /// each dive. [isCancelled] is polled before each dive and every
  /// [cancelPollInterval] during one, since a long decompression dive can take
  /// minutes to analyse (#6050); returning true stops the sweep and yields a
  /// result with `cancelled: true`. A dive cut short is left to finish on its
  /// own and is not counted. Cancelling is lossless: unswept dives still
  /// compute lazily on first view.
  ///
  /// [recompute] grades every dive again, even one whose stored review is
  /// current for this engine and these settings. The manual "Analyze all
  /// dives" sets it: a user runs that after correcting dive data, which the
  /// "is current" check cannot see (#1643). Without it the sweep only fills
  /// in reviews that are missing or out of date, which is all a restore needs.
  Future<SafetyReviewSweepResult> run({
    String? diverId,
    List<String>? diveIds,
    bool recompute = false,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    // Master toggle off: safetyReviewProvider would refuse to compute anyway,
    // so skip the whole pass rather than issuing a marker read per dive.
    if (!_ref.read(safetyReviewEnabledProvider)) {
      return SafetyReviewSweepResult.empty;
    }

    final ids =
        diveIds ??
        await _ref
            .read(diveRepositoryProvider)
            .getOrderedDiveIds(diverId: diverId, sort: oldestFirstSort);

    final total = ids.length;
    onProgress?.call(0, total);

    var swept = 0;
    var failed = 0;

    // A dive whose data was already loaded (an open page, a recent visit)
    // keeps it on its own terms; the sweep releases only what it loaded.
    final heldBefore = {
      for (final id in ids)
        if (isDiveAnalysisLoaded(_ref.container, id) ||
            _ref.container.exists(safetyReviewProvider(id)))
          id,
    };
    final trail = ListQueue<String>();
    // The dive a cancel cut short, still being analysed.
    Future<void>? abandoned;

    try {
      for (final diveId in ids) {
        if (isCancelled?.call() ?? false) {
          return SafetyReviewSweepResult(
            swept: swept,
            failed: failed,
            cancelled: true,
          );
        }
        try {
          // Invalidate first. safetyReviewProvider keeps a dive's entry for
          // diveDataRetention after its detail page lets go, and for as long
          // as the page is open, so a dive viewed recently holds a cached
          // AsyncValue, including a cached null from a dive opened mid-sync
          // before its profile arrived. A bare read would return that cached
          // value and never run the compute-through-cache, leaving the review
          // missing until the entry was released.
          //
          // Recompute invalidates before computing, too, so a build already
          // under way for this dive (its detail page is open) stands down
          // instead of saving its result over the recompute's. The
          // invalidated provider then rebuilds from the saved review on its
          // next read, or at once through its change tick for an open page,
          // so it is not read here. The recompute provider is autoDispose:
          // the held listener keeps it for this one read, and closing it
          // disposes it.
          //
          // Nothing else need be listening to either provider, so a bare read
          // would never complete if the review were invalidated mid-load
          // (#3807).
          _ref.invalidate(safetyReviewProvider(diveId));
          final review = _ref.container.awaitFuture(
            recompute
                ? safetyReviewRecomputeProvider(diveId).future
                : safetyReviewProvider(diveId).future,
          );
          if (!await _finishedBeforeCancel(review, isCancelled)) {
            abandoned = review;
            if (!heldBefore.contains(diveId)) trail.addLast(diveId);
            return SafetyReviewSweepResult(
              swept: swept,
              failed: failed,
              cancelled: true,
            );
          }
        } catch (_) {
          // A dive that fails analysis (corrupt profile) must not abort the
          // sweep; it stays unanalyzed. Counted so callers can report
          // honestly rather than implying every dive was analyzed.
          failed++;
        }
        if (!heldBefore.contains(diveId)) {
          trail.addLast(diveId);
          if (trail.length > warmTrail) _release(trail.removeFirst());
        }
        swept++;
        onProgress?.call(swept, total);
      }

      return SafetyReviewSweepResult(
        swept: swept,
        failed: failed,
        cancelled: false,
      );
    } finally {
      if (abandoned == null) {
        // Finished, or cancelled between dives: nothing reads the trail any
        // more.
        trail.forEach(_release);
      } else {
        // The dive still being analysed reads the ones before it, so letting
        // go of those now would only have it analyse them again.
        unawaited(_releaseWhenSettled(abandoned, trail));
      }
    }
  }

  /// Waits for [review], or for [isCancelled] to turn true first. Returns
  /// whether the review finished; one that failed throws its error here.
  Future<bool> _finishedBeforeCancel(
    Future<void> review,
    bool Function()? isCancelled,
  ) async {
    if (isCancelled == null) {
      await review;
      return true;
    }
    final cancelled = Completer<bool>();
    final poll = Timer.periodic(cancelPollInterval, (_) {
      if (!cancelled.isCompleted && isCancelled()) cancelled.complete(false);
    });
    try {
      return await Future.any([review.then((_) => true), cancelled.future]);
    } finally {
      poll.cancel();
    }
  }

  /// Releases [diveIds] once [review] finishes, however it ends. A container
  /// disposed by then has let go of them itself.
  Future<void> _releaseWhenSettled(
    Future<void> review,
    Iterable<String> diveIds,
  ) async {
    try {
      await review;
    } catch (_) {
      // Its sweep has already returned, so nobody is left to report it to.
      // The dive stays unanalysed and computes on first view.
    }
    if (!_ref.mounted) return;
    // Newest first: each dive reads the ones before it.
    diveIds.toList().reversed.forEach(_release);
  }

  /// Frees what reviewing [diveId] loaded: its review entry, which watches
  /// the analysis and would otherwise keep it, then the analysis itself.
  void _release(String diveId) {
    _ref.invalidate(safetyReviewProvider(diveId));
    releaseDiveAnalysis(_ref, diveId);
  }
}

final safetyReviewSweepProvider = Provider<SafetyReviewSweep>(
  (ref) => SafetyReviewSweep(ref),
);
