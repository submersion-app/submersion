part of 'media_identification_service.dart';

/// A video to carry on scanning in the background, and where it was taken
/// (its own position, else its dive's site), which names its fish.
typedef CarryOnItem = ({MediaItem item, GeoPoint? location});

/// The carry-on lane (issue #5334), kept beside the queue it runs in: the
/// same library, so it shares the service's private state.
///
/// A video scan the viewer started and the diver left carries on here, a
/// chunk at a time, reading the video only from a copy on this device. It
/// is served after every viewer request and before a Find species run's
/// media, and stops after its chunk whenever the diver opens something.
extension CarryOnLane on MediaIdentificationService {
  /// Queues [items] to carry on scanning in the background, oldest first,
  /// behind those already waiting. Media already queued or running, media
  /// that are not videos, and everything when videos are not scanned here
  /// or no stored-video resolver was given, are left out. Returns how many
  /// it queued.
  int carryOn(Iterable<CarryOnItem> items) {
    final resolve = _resolveStoredVideo;
    if (resolve == null || _disposed || _carryOnHot || !_videoRuns()) return 0;
    // Waiting ones from a logbook since closed would never run: they are
    // dropped, so this logbook's own carry on in their place.
    final generation = _databaseGeneration();
    final stale = [
      for (final job in _carryOnWaiting.values)
        if (job.generation != generation) job,
    ];
    for (final job in stale) {
      _carryOnWaiting.remove(job.item.id);
      job.outcome = RunItemOutcome.skipped;
      job.done.complete();
    }
    var queued = 0;
    for (final (:item, :location) in items) {
      // Media being settled for good is never taken up again.
      if (item.mediaType != MediaType.video ||
          isBusy(item.id) ||
          _awaitingOriginal.contains(item.id) ||
          _settling.contains(item.id)) {
        continue;
      }
      _carryOnWaiting[item.id] = _Job.carriedOn(
        item,
        location,
        generation,
        resolve,
      );
      queued++;
    }
    if (queued > 0 || stale.isNotEmpty) {
      _changed();
      _pump();
    }
    return queued;
  }

  /// [job] is a viewer's video scan the diver left after it started: it
  /// goes to the head of the carry-on lane and the viewer's callers are
  /// answered. Returns whether it did; otherwise [job] is the caller's to
  /// finish.
  bool _carryOnLeft(_Job job) {
    // An original was downloaded for its scan, begun or not (issue #6158).
    if (!(job.started || job.original) ||
        job.fromRun ||
        job.carryOn ||
        job.item.mediaType != MediaType.video ||
        job.outcome != RunItemOutcome.done) {
      return false;
    }
    return _carryOnAgain(job);
  }

  /// Puts [job]'s video at the head of the carry-on lane, answering
  /// [job]'s callers. Returns whether it did: not without a stored-video
  /// resolver, once the device grew too warm, for media being settled, or
  /// in another logbook.
  bool _carryOnAgain(_Job job) {
    // A version picked by name is read to the end (issue #6158).
    final resolve = job.pickedReader ?? _resolveStoredVideo;
    if (resolve == null ||
        _disposed ||
        _carryOnHot ||
        _settling.contains(job.item.id) ||
        _databaseGeneration() != job.generation) {
      return false;
    }
    if (!job.done.isCompleted) job.done.complete();
    _carryOnWaiting = {
      job.item.id:
          _Job.carriedOn(
              job.item,
              job.wasCarriedOn
                  ? job.carriedOnLocation
                  : job.location ?? job.carriedOnLocation,
              job.generation,
              resolve,
              byHand: job.byHand,
              wasFresh: job.wasFresh || job.fresh,
            )
            ..pickedReader = job.pickedReader
            ..original = job.original
            // One of the original not begun yet still starts over.
            ..fresh = job.original && job.fresh,
      ..._carryOnWaiting,
    };
    return true;
  }

  /// The app was in the background as [job]'s scan of an original was to
  /// start over, so what is stored was kept (issue #6158): it waits at the
  /// head of the carry-on lane for the app to come back, on screen or not.
  /// Returns whether it does: not when the diver asked for the video again
  /// meanwhile.
  bool _carryOnRefused(_Job job) {
    if (job.outcome != RunItemOutcome.notForeground ||
        !job.fresh ||
        !job.readingOriginal ||
        job.fromRun ||
        _waiting.containsKey(job.item.id)) {
      return false;
    }
    job
      ..original = true
      ..pickedReader ??= _resolveVideo;
    if (!_carryOnAgain(job)) return false;
    _carryOnAway = !_isForeground();
    return true;
  }

  /// Something else asks for [mediaId] while it waits in the carry-on lane
  /// (the viewer, or a run): its request takes the place. Returns the job
  /// that was waiting, or null.
  _Job? _takeOverCarryOn(String mediaId) {
    final job = _carryOnWaiting.remove(mediaId);
    job?.done.complete();
    return job;
  }

  /// The app is in the foreground again: carried-on scans go on.
  void appResumed() {
    if (!_carryOnAway) return;
    _carryOnAway = false;
    _pump();
  }

  /// Whether carried-on scans must wait: something the diver is using holds
  /// them, the app is in the background, or the device grew too warm.
  bool get _carryOnBlocked =>
      (_holds?.held ?? false) ||
      _holdQuietTimer != null ||
      _carryOnAway ||
      _carryOnHot;

  /// A carried-on [job] stopped where it cannot go on now. In the
  /// background it goes back first in its lane to wait for [appResumed],
  /// and this returns true. Too warm, it and every other carried-on scan
  /// are dropped for this session (the next launch carries them on), and
  /// this returns false, leaving [job] to be answered as it ended.
  bool _carryOnStopped(_Job job) {
    // Stopped for good (its media settled, or a run took it over): it is
    // never put back.
    if (_disposed || job.cancelled || _settling.contains(job.item.id)) {
      return false;
    }
    switch (job.outcome) {
      case RunItemOutcome.notForeground:
        // Seen only once the app was back: carry straight on, once; a
        // second stop in a row waits for the next return.
        _carryOnAway = !_isForeground() || job.foregroundRetried;
        job.foregroundRetried = true;
        job.outcome = RunItemOutcome.done;
        _carryOnWaiting = {job.item.id: job, ..._carryOnWaiting};
        return true;
      case RunItemOutcome.tooHot:
        _carryOnHot = true;
        for (final waiting in _carryOnWaiting.values) {
          waiting.outcome = RunItemOutcome.skipped;
          waiting.done.complete();
        }
        _carryOnWaiting = {};
        return false;
      default:
        return false;
    }
  }

  /// [mediaId] is going for good: dropped from the carry-on lane, and its
  /// carried-on scan, if running, stopped after the chunk in progress.
  void _dropCarryOn(String mediaId) {
    final job = _carryOnWaiting.remove(mediaId);
    if (job != null) {
      job.outcome = RunItemOutcome.skipped;
      job.done.complete();
      _changed();
    }
    final running = _running;
    if (running != null && running.carryOn && running.item.id == mediaId) {
      running.cancelled = true;
    }
  }
}
