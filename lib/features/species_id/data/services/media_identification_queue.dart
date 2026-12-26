part of 'media_identification_service.dart';

/// Running the queue one job at a time, kept beside the service it runs
/// in: the same library, so it shares the service's private state.
extension _Queue on MediaIdentificationService {
  void _pump() {
    final carryOnOpen = _carryOnWaiting.isNotEmpty && !_carryOnBlocked;
    if (_running != null ||
        (_waiting.isEmpty && !carryOnOpen && _runWaiting.isEmpty) ||
        _disposed ||
        _paused > 0) {
      return;
    }
    // The viewer's newest request first, then the oldest scan carried on
    // in the background (issue #5334); a run's oldest only when neither
    // waits (issue #4727).
    final job = _waiting.isNotEmpty
        ? _waiting.remove(_waiting.keys.last)!
        : carryOnOpen
        ? _carryOnWaiting.remove(_carryOnWaiting.keys.first)!
        : _runWaiting.remove(_runWaiting.keys.first)!;
    job.started = true;
    _running = job;
    job.stopSeen = false;
    _changed();
    final ended = _process(job).then((putBack) {
      _running = null;
      _videoProgress = null;
      // A video stopped for a newer request or a pack change goes to the
      // oldest end, to carry on once the rest is done.
      if (job.superseded) {
        // The original is scanned in its place (issue #6158), so this has
        // not checked the video.
        job.outcome = RunItemOutcome.skipped;
        job.done.complete();
      } else if (job.carryOn && _carryOnStopped(job)) {
        // In the background: first in its lane, once the app is back.
      } else if (!job.carryOn && _carryOnRefused(job)) {
        // The viewer's, refused there before it began: the same.
      } else if (putBack && !_disposed && job.carryOn) {
        // Stopped for the viewer or a pack change: first in its lane.
        _carryOnWaiting = {job.item.id: job, ..._carryOnWaiting};
      } else if (putBack && !_disposed && job.fromRun) {
        _runWaiting = {job.item.id: job, ..._runWaiting};
      } else if (putBack && !_disposed && !_waiting.containsKey(job.item.id)) {
        _waiting = {job.item.id: job, ..._waiting};
      } else if (job.revived &&
          !_disposed &&
          !_waiting.containsKey(job.item.id)) {
        // The diver came back to a video whose scan had already seen them
        // leave and stopped: it carries on, as the newest request, so the
        // caller who came back is answered by a scan (issue #4872).
        _waiting[job.item.id] = job;
      } else if ((job.cancelled || job.leftAlone) &&
          job.wasCarriedOn &&
          _carryOnAgain(job)) {
        // A run that took over a carried-on scan was cancelled, or left
        // the video alone: the scan carries on in the background again.
      } else if (job.cancelled && job.stopSeen && _carryOnLeft(job)) {
        // The diver left the video part-way: the scan carries on in the
        // background (issue #5334).
      } else {
        job.done.complete();
      }
      _changed();
      _pump();
    });
    _runningEnded = ended;
    unawaited(ended);
  }
}
