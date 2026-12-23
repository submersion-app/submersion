import 'dart:math' as math;

import 'package:submersion/features/species_id/data/repositories/diver_track_repository.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/scanned_ranges.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/video_diver_check.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/video_tracker.dart';

/// The divers of one video's scan (issue #5887): the people boxes of each
/// chunk linked into tracks by a tracker of their own, and stored with the
/// stretches scanned for divers in the device cache. Follows the fish
/// tracks' rules: tracks carry on across consecutive chunks, join a stored
/// track starting where a stretch scanned earlier begins, and are taken up
/// again where a run starts when they ended up to
/// [VideoTracker.maxLostSamples] before it, only across scanned video. A
/// link the tracker is unsure of ends the tracks in doubt
/// ([diverUnsureMargin]), so a name never jumps from one diver to another.
///
/// The scan feeds a chunk only once its fish are stored, so nothing here
/// is ever undone: a chunk dropped before then is never fed.
class VideoDiverTracking {
  VideoDiverTracking({
    required DiverTrackRepository repository,
    required this.mediaId,
    required this.peopleDetectorId,
    required this.sampleIntervalMs,
    VideoDiverCheck? resumeFrom,
    required List<DiverTrack> stored,
    required String Function() newId,
    required DateTime Function() now,
  }) : _repository = repository,
       _newId = newId,
       _now = now,
       _scanned = _usable(resumeFrom, peopleDetectorId)
           ? resumeFrom!.scanned
           : const ScannedRanges(),
       _stored = {
         if (_usable(resumeFrom, peopleDetectorId))
           for (final t in stored) t.id: t,
       };

  final DiverTrackRepository _repository;
  final String mediaId;
  final String peopleDetectorId;
  final int sampleIntervalMs;
  final String Function() _newId;
  final DateTime Function() _now;

  /// A check made with this model and tracker is carried on; any other is
  /// started again.
  static bool _usable(VideoDiverCheck? check, String id) =>
      check != null &&
      check.peopleDetectorId == id &&
      check.trackerVersion == diverTrackerVersion;

  ScannedRanges _scanned;

  /// The stretches scanned for divers.
  ScannedRanges get scanned => _scanned;

  /// The stored tracks, by id, as this scan has written them.
  final Map<String, DiverTrack> _stored;

  var _tracker = _newTracker();

  /// What the next [store] writes: tracks by the id they are stored as,
  /// and the ids a seam join replaced.
  final _pending = <TrackedAnimal, String>{};
  final _deletes = <String>{};

  static VideoTracker _newTracker() =>
      VideoTracker(unsureMargin: diverUnsureMargin);

  int get _liveGapMs => (_tracker.maxGapSamples + 1) * sampleIntervalMs;

  /// Starts a run of consecutive chunks at [startMs], taking up the stored
  /// tracks that ended up to the lost reach before it.
  void startRun(int startMs) {
    _tracker = _newTracker();
    _pending.clear();
    _deletes.clear();
    for (final track in _stored.values) {
      final end = track.endMs;
      // Ended at a crossing: whichever diver comes next may be the other.
      if (track.endedInDoubt) continue;
      if (track.path.isEmpty || end > startMs) continue;
      if (!_scanned.coversRange(end, startMs)) continue;
      final missed = ((startMs - end) / sampleIntervalMs).round() - 1;
      if (missed > _tracker.maxLostSamples) continue;
      _tracker.resume(
        TrackedAnimal(_points(track), storedId: track.id),
        missed: math.max(0, missed),
      );
    }
  }

  /// Feeds a chunk's [frames] (their people) to the tracker and works out
  /// what [store] writes: the tracks it closed and those still open, and at
  /// the end of the video or where it meets a stretch scanned earlier, all
  /// of them, joined across the seam.
  void feed(
    List<FrameDetections> frames, {
    required int to,
    required int duration,
  }) {
    final closed = <TrackedAnimal>[
      for (final frame in frames)
        ..._tracker.add(
          FrameDetections(ms: frame.ms, boxes: frame.people ?? const []),
        ),
    ];
    if (to >= duration) {
      closed.addAll(_tracker.closeAll());
    } else if (_scanned.stretchStartAfter(to - 1) == to) {
      closed.addAll(_joinSeam(to));
    }
    for (final t in [...closed, ..._tracker.openTracks]) {
      if (!t.hasNewPoints || t.points.length < 2) continue;
      _pending[t] = t.storedId ?? _newId();
    }
  }

  /// Every open track closed at [seamMs], where a stretch scanned earlier
  /// starts; each that continues a stored track starting there becomes one
  /// track under the stored id, by the rules the tracker follows within a
  /// run: a live link across a short gap, else a lost link across one up
  /// to [VideoTracker.maxLostSamples] (a diver out of sight for a moment),
  /// handed over only where neither end has another candidate. Where
  /// another track or stored track could as well (within
  /// [diverUnsureMargin]) they stay apart, so no name crosses to another
  /// diver. A stored track is a candidate only where the video from the
  /// seam to its start was scanned: a diver may have come into view in
  /// video never looked at.
  List<TrackedAnimal> _joinSeam(int seamMs) {
    final open = _tracker.closeAll();
    final lostGapMs = (_tracker.maxLostSamples + 1) * sampleIntervalMs;
    final later = [
      for (final t in _stored.values)
        if (t.startMs >= seamMs &&
            t.path.isNotEmpty &&
            t.startMs - seamMs <= lostGapMs &&
            _scanned.coversRange(seamMs, t.startMs))
          t,
    ];
    int gap(int o, int l) => later[l].startMs - open[o].points.last.ms;
    double? live(int o, int l) => gap(o, l) > _liveGapMs
        ? null
        : _tracker.link.score(
            open[o].points.last.detection.box,
            later[l].path.first.box,
          );
    double? lost(int o, int l) =>
        gap(o, l) <= _liveGapMs || gap(o, l) > lostGapMs
        ? null
        : _tracker.lostLink.score(
            open[o].points.last.detection.box,
            later[l].path.first.box,
          );
    final pairs = matchLinksLiveFirst(
      open.length,
      later.length,
      live: live,
      lost: lost,
    );
    final unsure = unsureLinks(
      pairs,
      open.length,
      later.length,
      live,
      diverUnsureMargin,
    );
    final joined = [...open];
    for (final (:from, :to) in pairs) {
      if (unsure.contains(from)) continue;
      final earlier = open[from];
      final stored = later[to];
      joined[from] = TrackedAnimal(
        [...earlier.points, ..._points(stored)],
        storedId: stored.id,
        pending: true,
        endedInDoubt: stored.endedInDoubt,
      );
      final away = earlier.storedId;
      if (away != null && away != stored.id) _deletes.add(away);
    }
    return joined;
  }

  /// Stores what [feed] found, with [fromMs] to [toMs] added to the
  /// stretches scanned, in a video [durationMs] long.
  Future<void> store(int fromMs, int toMs, int durationMs) async {
    final scanned = _scanned.add(fromMs, toMs);
    await _write(scanned, durationMs);
    _scanned = scanned;
  }

  /// Closes the tracks still open (the scan is stopping, or moving) and
  /// stores them, without adding to the stretches scanned. Nothing is
  /// written before the first chunk is stored.
  Future<void> finish(int? durationMs) async {
    for (final t in _tracker.closeAll()) {
      if (!t.hasNewPoints || t.points.length < 2) continue;
      _pending[t] = t.storedId ?? _newId();
    }
    if (durationMs == null || _scanned.stretches.isEmpty) {
      _pending.clear();
      _deletes.clear();
      return;
    }
    await _write(_scanned, durationMs);
  }

  Future<void> _write(ScannedRanges scanned, int durationMs) async {
    final rows = [
      for (final MapEntry(key: t, value: id) in _pending.entries)
        DiverTrack(
          id: id,
          mediaId: mediaId,
          startMs: t.startMs,
          endMs: t.endMs,
          score: t.points.map((p) => p.detection.score).reduce(math.max),
          path: t.samples,
          endedInDoubt: t.endedInDoubt,
        ),
    ];
    await _repository.storeChunk(
      VideoDiverCheck(
        mediaId: mediaId,
        peopleDetectorId: peopleDetectorId,
        trackerVersion: diverTrackerVersion,
        durationMs: durationMs,
        scanned: scanned,
        checkedAt: _now().toUtc(),
      ),
      upsert: rows,
      deleteIds: _deletes.toList(),
    );
    for (final id in _deletes) {
      _stored.remove(id);
    }
    for (final row in rows) {
      _stored[row.id] = row;
    }
    final open = _tracker.openTracks;
    for (final MapEntry(key: t, value: id) in _pending.entries) {
      if (open.any((o) => identical(o, t))) {
        _tracker.markStored(t, storedId: id, namedWorth: null);
      }
    }
    _pending.clear();
    _deletes.clear();
  }

  static List<({int ms, DetectedBox detection})> _points(DiverTrack track) => [
    for (final s in track.path)
      (ms: s.ms, detection: DetectedBox(box: s.box, score: track.score)),
  ];
}
