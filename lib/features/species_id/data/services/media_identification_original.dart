part of 'media_identification_service.dart';

/// A way to reach a video's file.
typedef VideoResolver = Future<VideoFileReader?> Function(MediaItem item);

/// Scans of a server video's original (issue #6158), kept beside the queue
/// they run in: the same library, so they share the service's private
/// state.
///
/// A scan reads one version from start to end. The original is downloaded
/// outside this queue, so it holds up nothing else: [awaitOriginal] when
/// it is asked for, then [requestOriginal] once it is here, or
/// [originalAbandoned].
extension OriginalScans on MediaIdentificationService {
  /// The original of [mediaId] was asked for: a scan of its smaller copy
  /// stops, and none that nobody asked for starts, until the original is
  /// here or given up. What was scanned already stays as it is.
  void awaitOriginal(String mediaId) {
    if (_disposed) return;
    _awaitingOriginal.add(mediaId);
    _supersede(mediaId);
    _changed();
  }

  /// The original of [mediaId] is not coming: it is scanned as any other
  /// video when next opened.
  void originalAbandoned(String mediaId) {
    if (_awaitingOriginal.remove(mediaId)) _changed();
  }

  /// Scans the original of [item], read through [resolveVideo]. It starts
  /// over when the diver asked for that ([again]), or when what is stored
  /// came from the smaller copy; otherwise it carries on.
  ///
  /// [onScreen] is whether the diver is looking at the video: if not, it is
  /// scanned in the background, as one they left part way is.
  Future<void> requestOriginal(
    MediaItem item, {
    GeoPoint? location,
    required bool again,
    required bool onScreen,
    required VideoResolver resolveVideo,
  }) {
    _awaitingOriginal.remove(item.id);
    _askedAgain(item.id);
    if (_disposed || _settling.contains(item.id)) return Future<void>.value();
    final running = _running;
    if (!again &&
        running != null &&
        running.original &&
        running.item.id == item.id) {
      running.cancelled = false;
      if (onScreen) running.carryOn = false;
      return running.done.future;
    }
    _supersede(item.id);
    // Too warm to scan in the background: none runs again until the next
    // launch, so it is not left waiting.
    if (!onScreen && _carryOnHot) {
      _changed();
      return Future<void>.value();
    }
    final job =
        _Job.byViewer(
            item,
            location,
            _databaseGeneration(),
            byHand: true,
            fresh: again,
          )
          ..asked = true
          ..original = true
          ..pickedReader = resolveVideo
          ..carryOn = !onScreen;
    (onScreen ? _waiting : _carryOnWaiting)[item.id] = job;
    _changed();
    _pump();
    return job.done.future;
  }

  /// Whether a scan of the original of [mediaId] runs or waits.
  bool scansOriginal(String mediaId) {
    final running = _running;
    return (running != null &&
            running.item.id == mediaId &&
            running.original) ||
        (_waiting[mediaId]?.original ?? false) ||
        (_carryOnWaiting[mediaId]?.original ?? false);
  }

  /// The diver asked for a scan of [mediaId]: what an earlier one found of
  /// its original no longer counts.
  void _askedAgain(String mediaId) => _unreadableOriginals.remove(mediaId);

  /// Completes once no scan of [mediaId] runs, or waits in the viewer or the
  /// background: nothing reads its original any more. A run still to come to
  /// the video is not waited for, as it leaves one scanned from its original
  /// alone.
  Future<void> originalScanOver(String mediaId) async {
    bool due() =>
        _running?.item.id == mediaId ||
        _waiting.containsKey(mediaId) ||
        _carryOnWaiting.containsKey(mediaId);
    while (!_disposed && due()) {
      try {
        await _activity.stream.first;
      } on StateError {
        return; // The service closed.
      }
    }
  }

  /// Ends every scan of the smaller copy of [mediaId], waiting or running,
  /// and one of the original still waiting: another takes their place. A
  /// Find species run's request stays in its lane, where it finds the
  /// original's.
  void _supersede(String mediaId) {
    for (final lane in [_waiting, _carryOnWaiting]) {
      lane.remove(mediaId)?.done.complete();
    }
    final running = _running;
    if (running != null && running.item.id == mediaId && !running.original) {
      running
        ..cancelled = true
        ..superseded = true;
    }
  }

  /// Whether the original of [mediaId] is on its way, or waiting to be
  /// scanned.
  bool _originalDue(String mediaId) =>
      _awaitingOriginal.contains(mediaId) ||
      (_waiting[mediaId]?.original ?? false) ||
      (_carryOnWaiting[mediaId]?.original ?? false);

  /// Whether [run] read an original.
  bool _readOriginal(MediaIdentificationRun? run) =>
      _originalScans?.contains(run?.runId) ?? false;

  /// Whether the unfinished scan [run] of [item] is from before scans were
  /// recorded, when it may have read the original. Carrying it on could mix
  /// the versions, so only the diver has the video scanned again.
  bool _versionUnknown(
    MediaItem item,
    MediaIdentificationRun? run, {
    required bool madeHere,
  }) =>
      run != null &&
      madeHere &&
      !run.scanComplete &&
      _originalPlayable(item) &&
      !(_originalScans?.knows(run.runId) ?? true);

  /// The original of [job]'s video, to carry on a scan of it that was cut
  /// short; null when it is no longer on this device. [job] is then a scan
  /// of the original, as the one it carries on was: left, it goes on in the
  /// background, and its file is not removed meanwhile.
  Future<VideoFileReader?> _originalStillHere(_Job job) async {
    final resolve = job.pickedReader ?? _resolveStoredVideo;
    final reader = await resolve?.call(job.item);
    if (reader == null || !readsOriginal(reader)) return null;
    job
      ..original = true
      ..readingOriginal = true
      ..pickedReader = resolve;
    return reader;
  }

  /// The file [job] reads its video from; null, and [job] unreadable, when
  /// there is none.
  Future<VideoFileReader?> _readerFor(_Job job) async {
    final resolve = job.pickedReader ?? job.resolveVideo ?? _resolveVideo;
    final reader = await resolve(job.item);
    if (reader == null) job.outcome = RunItemOutcome.unreadable;
    job.readingOriginal = reader != null && readsOriginal(reader);
    return reader;
  }

  /// Whether the file [reader] reads can be opened, asked before a scan that
  /// starts over clears anything: one on a server is downloaded for this. If
  /// not, [job] is unreadable.
  Future<bool> _opens(_Job job, VideoFileReader reader) async {
    if (await reader((path) async => true) ?? false) return true;
    job.outcome = RunItemOutcome.unreadable;
    return false;
  }

  /// Whether this device can decode the original that [reader] reads, asked
  /// before a scan that starts over clears what the smaller copy gave: the
  /// server converts what a player may not know, and hands out the original
  /// as it was uploaded. If not, [job] has failed.
  ///
  /// Refused for any other reason (the app is in the background, the device
  /// too warm), the scan would be too: the results it is to take the place
  /// of, those of [inPlaceOf], stay. With none, the trouble is the scan's own
  /// to meet, which can carry on after it.
  Future<bool> _decodes(
    _Job job,
    LoadedPack pack,
    VideoFileReader reader, {
    required MediaIdentificationRun? inPlaceOf,
  }) async {
    try {
      await _ensureLoaded(pack);
      final read = await reader(
        (path) => _engine.detectVideo(
          path: path,
          startMs: 0,
          endMs: videoSampleIntervalMs,
          sampleIntervalMs: videoSampleIntervalMs,
        ),
      );
      if (read != null) return true;
      job.outcome = RunItemOutcome.unreadable;
    } on VisionEngineException catch (e) {
      if (e.code != VisionEngineException.decodeFailed) {
        // Models the system freed are loaded again by the scan.
        if (inPlaceOf == null || e.code == VisionEngineException.notLoaded) {
          return true;
        }
        job.outcome = runOutcomeOf(e);
        return false;
      }
      _log.debug('An original does not decode here', error: e);
      job.outcome = RunItemOutcome.failed;
    }
    _unreadableOriginals.add(job.item.id);
    return false;
  }
}
