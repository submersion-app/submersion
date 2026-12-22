import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_log/data/services/profile_analysis_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_data_retention.dart';
import 'package:submersion/features/dive_log/presentation/providers/profile_analysis_run.dart';

/// Which samples of a dive an analysis covers: the whole dive, or one data
/// source's own.
typedef ProfileAnalysisScope = ({
  String? computerId,
  String? sourceId,
  bool perSource,
});

/// The latest analysis of each scope of one dive, reused while its input
/// stays the same.
///
/// A write to any dive rebuilds every dive's analysis, because a dive carries
/// residual load from the ones before it. Most of those rebuilds arrive at
/// the very same input. Starting the calculation over each time meant that a
/// long decompression dive, which takes longer to analyse than a sync or an
/// import leaves between two writes, never finished (#6050).
///
/// The whole input is compared, not a revision or a timestamp, so a result is
/// never served for data it was not computed from.
class ProfileAnalysisMemo {
  ProfileAnalysisMemo(this._run, {this.isInUse = _never});

  final ProfileAnalysisRun _run;

  /// Whether anything on screen or under way still reads this dive's
  /// analysis. Letting go of the memo then would start that analysis over.
  final bool Function() isInUse;

  static bool _never() => false;

  final _latest = <ProfileAnalysisScope, _Entry>{};

  /// The analysis of [input]: the one already finished or under way for
  /// [scope] when its input was equal, otherwise a new run that replaces it.
  /// The result is shared, so callers must not modify it.
  Future<ProfileAnalysis> analyze(
    ProfileAnalysisScope scope,
    ProfileAnalysisInput input,
  ) {
    final latest = _latest[scope];
    if (latest != null && latest.input == input) return latest.analysis;

    final entry = _Entry(input, _run(input));
    _latest[scope] = entry;
    // A failed run is dropped so the next build tries again. Its error still
    // reaches the caller through the future returned here.
    unawaited(
      entry.analysis.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_latest[scope], entry)) _latest.remove(scope);
        },
      ),
    );
    return entry.analysis;
  }
}

class _Entry {
  const _Entry(this.input, this.analysis);

  final ProfileAnalysisInput input;
  final Future<ProfileAnalysis> analysis;
}

/// One dive's [ProfileAnalysisMemo]. It watches no dive data, so a write does
/// not reset it, and it is let go with the rest of the dive's retained data
/// (#4254).
final profileAnalysisMemoProvider = Provider.autoDispose
    .family<ProfileAnalysisMemo, String>((ref, diveId) {
      retainDiveData(ref);
      return ProfileAnalysisMemo(
        ref.watch(profileAnalysisRunProvider),
        // Paused means no active listener, directly or through the analysis.
        isInUse: () => !ref.isPaused,
      );
    });
