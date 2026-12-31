part of 'video_identification_scan.dart';

/// Following a scan's tracks across chunks: feeding a chunk's frames,
/// joining the seam with a stretch scanned earlier, and taking stored
/// tracks up again where a run starts. Kept beside the scan in the same
/// library so it shares the scan's private state.
extension _ScanTracks on VideoIdentificationScan {
  /// Feeds a chunk's [frames] to the tracker and works out what to store:
  /// the tracks it closed, those still in view for [earlyNamingMs], and at
  /// the end of the video or where it meets a stretch scanned earlier, all
  /// of them (joined across the seam).
  Future<_Chunk> _feed(
    List<FrameDetections> frames, {
    required int to,
    required int duration,
  }) async {
    final closed = [for (final frame in frames) ..._tracker.add(frame)];
    final rows = {..._continuing};
    final forced = <TrackedAnimal, bool>{};
    final joinedAway = <String, String>{};
    if (to >= duration) {
      closed.addAll(_tracker.closeAll());
    } else if (_scanned.stretchStartAfter(to - 1) == to) {
      final joins = await _joinSeam(to, rows, forced, joinedAway);
      closed.addAll([
        for (final t in _tracker.closeAll())
          if (!joins.containsKey(t)) t,
        ...joins.values,
      ]);
    }
    final early = [
      for (final t in _tracker.openTracks)
        if (t.inViewMs(maxGapMs: _liveGapMs) >= earlyNamingMs) t,
    ];
    final toName = <TrackedAnimal>[];
    final toKeep = <TrackedAnimal>[];
    for (final t in [...closed, ...early]) {
      if (!t.hasNewPoints) continue;
      (forced[t] ?? namesNow(t) ? toName : toKeep).add(t);
    }
    return (toName: toName, toKeep: toKeep, rows: rows, joinedAway: joinedAway);
  }

  /// Where the chunk ends at [seamMs], the start of a stretch scanned
  /// earlier: each open track that is the same animal as a stored track
  /// starting there becomes one track under the stored row's id, by open
  /// track. [rows] gains the stored rows joined; [forced] says whether each
  /// joined track is named again (a clearly better view, or not named
  /// yet); [joinedAway] maps each joined row to the earlier row it
  /// replaces.
  Future<Map<TrackedAnimal, TrackedAnimal>> _joinSeam(
    int seamMs,
    Map<String, MediaIdentification> rows,
    Map<TrackedAnimal, bool> forced,
    Map<String, String> joinedAway,
  ) async {
    final carried = {for (final c in _carry) c.id};
    final stored = [
      for (final row in await _identifications.forMedia(_item.id))
        if (!carried.contains(row.id)) row,
    ];
    final byId = {for (final row in stored) row.id: row};
    final pairs = seamJoins(
      open: _tracker.openTracks,
      openRows: byId,
      stored: stored,
      seamMs: seamMs,
      maxGapMs: _liveGapMs,
      lostGapMs: (_tracker.maxLostSamples + 1) * sampleIntervalMs,
      link: _tracker.link,
      lostLink: _tracker.lostLink,
    );
    final joins = <TrackedAnimal, TrackedAnimal>{};
    for (final (:open, :later) in pairs) {
      final laterWorth = later.isPending ? null : storedWorth(later);
      final joined = TrackedAnimal(
        [
          ...open.points,
          for (final s in later.path)
            (
              ms: s.ms,
              detection: DetectedBox(box: s.box, score: later.detectorScore),
            ),
        ],
        storedId: later.id,
        pending: true,
        namedWorth: laterWorth,
      );
      forced[joined] =
          laterWorth == null ||
          open.points.any(
            (p) => momentWorth(p.detection) >= betterViewMargin * laterWorth,
          );
      rows[later.id] = later;
      final earlier = open.storedId;
      if (earlier != null && earlier != later.id) {
        joinedAway[later.id] = earlier;
      }
      joins[open] = joined;
    }
    return joins;
  }

  /// Starts a run of consecutive chunks at [startMs]: the open tracks of
  /// the run before are stored as when the scan stops, and the stored
  /// tracks that end up to 3 s before [startMs] are taken up again
  /// ([VideoTracker.maxLostSamples]), so an animal in view there, or out
  /// of sight for a moment, carries on as the same track (issue #5120).
  /// Only across scanned video:
  /// a track is never linked over a stretch not scanned yet. One kept
  /// without a name is taken up however long before [startMs] it ended, so
  /// that it is named. With no [fish] looked for in the run, none is. False
  /// when another logbook opened.
  Future<bool> _startRun(int startMs, {bool fish = true}) async {
    await finish();
    _findingDivers?.startRun(startMs);
    _tracker = VideoTracker();
    _runEndMs = null;
    _continuing.clear();
    if (_broken) return false;
    // A run that looks for no fish (issue #5887) takes up no fish track: a
    // divers-only scan never touches the fish run.
    if (!fish) return true;
    final rows = await _identifications.forMedia(_item.id);
    if (_databaseGeneration() != _generation) return false;
    final carried = {for (final c in _carry) c.id};
    for (final row in rows) {
      final end = row.endMs;
      if (carried.contains(row.id)) continue;
      if (!row.isTrack || row.path.isEmpty || end == null || end > startMs) {
        continue;
      }
      if (!_scanned.coversRange(end, startMs)) continue;
      final missed = ((startMs - end) / sampleIntervalMs).round() - 1;
      if (missed > _tracker.maxLostSamples && !row.isPending) continue;
      _continuing[row.id] = row;
      _tracker.resume(
        TrackedAnimal(
          [
            for (final s in row.path)
              (
                ms: s.ms,
                detection: DetectedBox(box: s.box, score: row.detectorScore),
              ),
          ],
          storedId: row.id,
          pending: row.isPending,
          namedWorth: row.isPending ? null : storedWorth(row),
        ),
        // A pending row from beyond the lost reach is taken up only to be
        // named: out of reach, it links to nothing and closes on the next
        // frame (issue #5120).
        missed: math.max(0, math.min(missed, _tracker.maxLostSamples + 1)),
      );
    }
    return true;
  }
}
