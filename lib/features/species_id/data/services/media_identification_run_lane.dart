part of 'media_identification_service.dart';

/// A Find species run's lane in the queue (issue #4727), kept beside the
/// queue it runs in: the same library, so it shares the service's private
/// state.
extension RunLane on MediaIdentificationService {
  /// Queues [item] for a Find species run (issue #4727), behind every
  /// viewer request, with the run's own way to reach an original not on
  /// this device. Completes with what became of it. Applying confident
  /// matches is left to the run, which files a whole run as one History
  /// entry.
  Future<RunItemOutcome> requestFromRun(
    MediaItem item, {
    GeoPoint? location,
    required Future<IdentificationImage?> Function(MediaItem) resolveImage,
    required Future<VideoFileReader?> Function(MediaItem) resolveVideo,
    bool fresh = false,
  }) {
    if (_disposed) return Future.value(RunItemOutcome.skipped);
    final job = _Job(
      item,
      location,
      _databaseGeneration(),
      null,
      true,
      resolveImage,
      resolveVideo,
      false,
      fresh,
    );
    // Joins only a run's own job: a viewer's scan of the same video may be
    // stopped when the diver leaves it, so the run queues its own, which
    // carries on from wherever the viewer's stopped.
    // A fresh one (issue #4825) starts over after it instead.
    final running = _running;
    if (!fresh &&
        running != null &&
        running.fromRun &&
        running.item.id == item.id) {
      return running.done.future.then((_) => running.outcome);
    }
    // A scan carried on in the background is taken over (issue #5334),
    // with the run's own way to reach the video and none of the holds a
    // background scan waits for: one running stops after its chunk and the
    // run's job carries on from the stored stretches; one waiting gives up
    // its place. Cancelling the run hands the scan back.
    if (!fresh) {
      // One of the original keeps its place: the run leaves it alone
      // (issue #6158).
      if (running != null &&
          running.carryOn &&
          !running.original &&
          running.item.id == item.id) {
        running.cancelled = true;
        job
          ..wasCarriedOn = true
          ..carriedOnLocation = running.location;
      } else if (_carryOnWaiting[item.id]?.original ?? false) {
        // Waiting its turn.
      } else if (_takeOverCarryOn(item.id) case final taken?) {
        job
          ..wasCarriedOn = true
          ..carriedOnLocation = taken.location;
      }
    }
    final replaced = _runWaiting.remove(item.id);
    if (replaced != null) {
      replaced.outcome = RunItemOutcome.skipped;
      replaced.done.complete();
    }
    _runWaiting[item.id] = job;
    _changed();
    _pump();
    return job.done.future.then((_) => job.outcome);
  }

  /// Drops a run's request for [mediaId] that has not started, or stops a
  /// run's video scan after the chunk in progress. Returns whether there
  /// was one.
  bool cancelRun(String mediaId) {
    final job = _runWaiting.remove(mediaId);
    if (job != null) {
      job.outcome = RunItemOutcome.skipped;
      job.done.complete();
      if (job.wasCarriedOn) _carryOnAgain(job);
      _changed();
      _pump();
      return true;
    }
    final running = _running;
    if (running != null && running.fromRun && running.item.id == mediaId) {
      running.cancelled = true;
      return true;
    }
    return false;
  }
}

/// What a Find species run's request came to (issue #4727).
enum RunItemOutcome {
  /// Analysed, named again, or found to need nothing.
  done,

  /// No image or video file could be reached.
  unreadable,

  /// The device was too warm to go on.
  tooHot,

  /// The app went to the background, where the models may not run.
  notForeground,

  /// The engine failed on it.
  failed,

  /// Dropped before it ran, or not a photo or video.
  skipped,
}

/// The [RunItemOutcome] for a failure [e] from the engine.
RunItemOutcome runOutcomeOf(Object e) => switch (e) {
  VisionEngineException(code: VisionEngineException.tooHot) =>
    RunItemOutcome.tooHot,
  VisionEngineException(code: VisionEngineException.notForeground) =>
    RunItemOutcome.notForeground,
  _ => RunItemOutcome.failed,
};

/// One request in the queue: the viewer's, or a Find species run's.
class _Job {
  _Job(
    this.item,
    this.location,
    this.generation, [
    Completer<void>? done,
    this.fromRun = false,
    this.resolveImage,
    this.resolveVideo,
    this.byHand = false,
    this.fresh = false,
  ]) : done = done ?? Completer<void>();

  /// A scan carried on in the background (issue #5334), reading the video
  /// through [resolveVideo], a copy on this device. [byHand] and [wasFresh]
  /// carry over from the scan it continues, so one the diver asked for
  /// again from the start is still never tagged by the app (issue #4825).
  factory _Job.carriedOn(
    MediaItem item,
    GeoPoint? location,
    int generation,
    Future<VideoFileReader?> Function(MediaItem) resolveVideo, {
    bool byHand = false,
    bool wasFresh = false,
  }) =>
      _Job(item, location, generation, null, false, null, resolveVideo, byHand)
        ..carryOn = true
        ..wasFresh = wasFresh;

  /// The viewer's request.
  _Job.byViewer(
    MediaItem item,
    GeoPoint? location,
    int generation, {
    required bool byHand,
    required bool fresh,
  }) : this(item, location, generation, null, false, null, null, byHand, fresh);

  final MediaItem item;
  final GeoPoint? location;

  /// The logbook it was asked for in (the database generation): one opened
  /// since drops it unprocessed, so the old logbook's media are never
  /// analysed into the new one.
  final int generation;
  final Completer<void> done;

  /// Asked for by a Find species run (issue #4727), with the run's own
  /// resolvers in place of the viewer's.
  final bool fromRun;
  final Future<IdentificationImage?> Function(MediaItem)? resolveImage;
  final Future<VideoFileReader?> Function(MediaItem)? resolveVideo;

  /// Asked for by the diver from the labels menu (issue #4825): it runs
  /// whether or not media are identified on opening. A by-hand request
  /// that joins it running sets it (issue #4872).
  bool byHand;

  /// The diver tapped to have it analysed, and its scan has not begun:
  /// unlike [byHand], never set because a scan was taken up again. Only
  /// this may put one version's results in place of the other's (issue
  /// #6158).
  var asked = false;

  /// Reads the version of the video the diver picked by name (issue
  /// #6158), wherever the scan goes on; null reads what its lane reads.
  VideoResolver? pickedReader;

  /// It scans a server video's original, which was downloaded for it.
  var original = false;

  /// The file its scan reads now is an original, asked for ([original]) or
  /// the one the player holds.
  var readingOriginal = false;

  /// A scan of the original takes its place: it stops for good.
  var superseded = false;

  /// It left the video as it was: scanned from the original, which a run
  /// leaves alone, or part scanned from the version it cannot read.
  var leftAlone = false;

  /// Still to start over from the beginning: until its fresh start is
  /// stored ([freshStarted]), after which a job put back carries on.
  bool fresh;

  /// It started over: nothing is applied by the app when it settles.
  var wasFresh = false;

  /// The fresh start is stored.
  void freshStarted() {
    if (!fresh) return;
    fresh = false;
    wasFresh = true;
  }

  /// Carried on in the background (issue #5334): never stopped by the
  /// viewer leaving, and served after every viewer request.
  var carryOn = false;

  /// A run's request that took the place of a scan carried on in the
  /// background (issue #5334): cancelling it hands the scan back.
  var wasCarriedOn = false;

  /// Where the scan it took over was taken: a run's job carries on with it
  /// when handed back, whatever place the run gave; a viewer's, when the
  /// viewer had no place yet.
  GeoPoint? carriedOnLocation;

  /// A carried-on scan stopped for the background once already while the
  /// app was in the foreground: a second such stop waits for the app to
  /// come back.
  var foregroundRetried = false;

  /// Taken from the queue at least once: a video left after this carries
  /// on in the background rather than being dropped (issue #5334).
  var started = false;

  /// What became of it, for a run's summary.
  var outcome = RunItemOutcome.done;

  /// A video the diver left: its scan stops after the chunk in progress.
  var cancelled = false;

  /// The scan saw [cancelled] and is stopping for it (issue #4872). The
  /// diver coming back after that clears [cancelled] too late to keep the
  /// scan going, so the job goes back in the queue when it ends.
  var stopSeen = false;

  /// Whether the scan should stop because the diver left, noting that it
  /// saw it ([stopSeen]).
  bool stopForLeaving() {
    if (cancelled) stopSeen = true;
    return cancelled;
  }

  /// The diver came back after the scan saw them leave: it is to carry on
  /// in a fresh pass once this one ends.
  bool get revived => stopSeen && !cancelled;

  /// This request asked again, in the logbook of [generation], by hand or
  /// fresh if either asking was.
  _Job withLocation(
    GeoPoint? location,
    int generation, {
    bool byHand = false,
    bool fresh = false,
  }) =>
      _Job(
          item,
          location,
          generation,
          done,
          fromRun,
          resolveImage,
          resolveVideo,
          this.byHand || byHand,
          this.fresh || fresh,
        )
        ..wasFresh = wasFresh
        ..asked = asked
        ..pickedReader = pickedReader
        ..original = original
        // Started already: left now, it carries on in the background,
        // from the place the scan it took over had, if any.
        ..started = started
        ..carriedOnLocation = carriedOnLocation;
}
