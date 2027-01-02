part of 'dive_computer_adapter.dart';

/// Finds downloads the log already holds from another computer whose clock
/// disagrees (issue #6392).
extension _DiveComputerAdapterProfileMatch on DiveComputerAdapter {
  /// The match per index of [_downloadedDives]. Searched are the downloads
  /// not in [matched], and those matched by time alone to a dive their
  /// profile contradicts: with a clock one dive off, each download starts
  /// when another dive did.
  ///
  /// A logged dive any other of [matched] stands for is taken: one computer
  /// does not record a dive twice. When two downloads fit the same logged
  /// dive, the distinctly better one gets it, or none does.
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
    final doubtful = await _contradictedByProfile(finder, matched);
    final taken = {
      for (final MapEntry(key: i, value: m) in matched.entries)
        if (!doubtful.contains(i)) m.diveId,
    };
    final found = <String, Map<int, DiveProfileMatch>>{};
    for (var i = 0; i < _downloadedDives.length; i++) {
      if (matched.containsKey(i) && !doubtful.contains(i)) continue;
      final dive = _downloadedDives[i];
      try {
        final match = await finder.findForDownload(
          start: dive.startTime,
          readings: _depthReadings(dive),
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

  /// The indices in [matched] whose download shows another dive than the one
  /// it was matched to by time.
  Future<Set<int>> _contradictedByProfile(
    DiveProfileMatchFinder finder,
    Map<int, DiveMatchResult> matched,
  ) async {
    final doubtful = <int>{};
    for (final MapEntry(key: i, value: match) in matched.entries) {
      if (match.matchedExistingSource) continue;
      try {
        final readings = _depthReadings(_downloadedDives[i]);
        if (await finder.contradicts(match.diveId, readings)) doubtful.add(i);
      } catch (e, st) {
        // Without the check the match by time stands.
        DiveComputerAdapter._log.error(
          'Checking a match by time against the profile failed',
          error: e,
          stackTrace: st,
        );
      }
    }
    return doubtful;
  }

  List<DepthReading> _depthReadings(DownloadedDive dive) => [
    for (final s in dive.profile) (seconds: s.timeSeconds, depth: s.depth),
  ];
}
