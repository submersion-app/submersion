part of 'dive_computer_adapter.dart';

/// Finds downloads the log already holds from another computer whose clock
/// disagrees (issue #6392).
extension _DiveComputerAdapterProfileMatch on DiveComputerAdapter {
  /// The match per index of [_downloadedDives], for the downloads not in
  /// [matched], whose index already has a match.
  ///
  /// A logged dive one of [matched] stands for is taken: one computer does
  /// not record a dive twice. When two downloads fit the same logged dive,
  /// the distinctly better one gets it, or none does.
  Future<Map<int, DiveMatchResult>> _matchByProfile(
    Map<int, DiveMatchResult> matched,
  ) async {
    final finder = _profileMatchFinder?.call();
    if (finder == null) return const {};
    final pending = _pendingComputerSave;
    final recorder = RecorderIdentity(
      computerId: computer?.id,
      model: computer?.model ?? pending?.reportedProduct ?? _descriptorProduct,
      serial: computer?.serialNumber ?? pending?.serialNumber,
    );
    final taken = {for (final m in matched.values) m.diveId};
    final found = <String, Map<int, DiveProfileMatch>>{};
    for (var i = 0; i < _downloadedDives.length; i++) {
      if (matched.containsKey(i)) continue;
      final dive = _downloadedDives[i];
      try {
        final match = await finder.findForDownload(
          start: dive.startTime,
          readings: [
            for (final s in dive.profile)
              (seconds: s.timeSeconds, depth: s.depth),
          ],
          recorder: recorder,
          diverId: targetDiverId,
        );
        if (match == null || taken.contains(match.diveId)) continue;
        found.putIfAbsent(match.diveId, () => {})[i] = match;
      } catch (e, st) {
        // A suggestion only: without it the dive is offered as a new one.
        DiveComputerAdapter._log.error(
          'Profile match failed for a downloaded dive',
          error: e,
          stackTrace: st,
        );
      }
    }
    final results = <int, DiveMatchResult>{};
    for (final rivals in found.values) {
      final best = const DiveProfileMatcher().pick({
        for (final e in rivals.entries) e.key: e.value.fit,
      });
      if (best == null) continue;
      final match = rivals[best.key]!;
      results[best.key] = DiveMatchResult(
        diveId: match.diveId,
        score: match.fit.score,
        timeDifferenceMs: match.clockOffsetSeconds.abs() * 1000,
        matchedComputerId: await _diveRepository.getComputerIdForDive(
          match.diveId,
        ),
        profileClockOffset: Duration(seconds: match.clockOffsetSeconds),
        profilePlacementSeconds: match.fit.offsetSeconds,
      );
    }
    return results;
  }
}
