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
  /// or no stored-video resolver was given, are left out.
  void carryOn(Iterable<CarryOnItem> items) {
    final resolve = _resolveStoredVideo;
    if (resolve == null || _disposed || !_videoRuns()) return;
    var added = false;
    for (final (:item, :location) in items) {
      if (item.mediaType != MediaType.video || isBusy(item.id)) continue;
      _carryOnWaiting[item.id] = _Job.carriedOn(
        item,
        location,
        _databaseGeneration(),
        resolve,
      );
      added = true;
    }
    if (!added) return;
    _changed();
    _pump();
  }

  /// [job] is a viewer's video scan the diver left after it started: it
  /// goes to the head of the carry-on lane and the viewer's callers are
  /// answered. Returns whether it did; otherwise [job] is the caller's to
  /// finish.
  bool _carryOnLeft(_Job job) {
    final resolve = _resolveStoredVideo;
    if (resolve == null ||
        _disposed ||
        !job.started ||
        job.fromRun ||
        job.carryOn ||
        job.item.mediaType != MediaType.video ||
        job.outcome != RunItemOutcome.done ||
        _settling.contains(job.item.id) ||
        _databaseGeneration() != job.generation) {
      return false;
    }
    job.done.complete();
    _carryOnWaiting = {
      job.item.id: _Job.carriedOn(
        job.item,
        job.location,
        job.generation,
        resolve,
      ),
      ..._carryOnWaiting,
    };
    return true;
  }

  /// The viewer asks for [mediaId] again while it waits in the carry-on
  /// lane: the viewer's request takes its place.
  void _takeOverCarryOn(String mediaId) {
    _carryOnWaiting.remove(mediaId)?.done.complete();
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
