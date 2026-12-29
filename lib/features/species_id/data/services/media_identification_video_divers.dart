part of 'media_identification_service.dart';

/// Each video's divers (issue #5887), found by the scan that finds its
/// fish, or by a divers-only scan of a video whose fish are current: never
/// changing its fish run.
extension _VideoDivers on MediaIdentificationService {
  /// The divers of a scan of [job]'s video, carried on from its stored
  /// check; null when divers are not looked for (no diver model, a
  /// carried-on scan, or a people detector that failed). A check made with
  /// another diver model or tracker version is cleared first.
  Future<VideoDiverTracking?> _videoDivers(_Job job, LoadedPack pack) async {
    final repository = _diverTracks;
    final id = _peopleDetectorId(pack);
    final skipped = repository == null
        ? 'no store for diver tracks'
        : !diverDetectionEnabled
        ? 'diver finding is off'
        : id == null
        ? 'no diver model on this device'
        // An original is not kept to look for them later (issue #6158).
        : job.carryOn && !job.original
        ? 'a carried-on scan'
        : _peopleIsOff
        ? 'the diver model failed'
        : null;
    if (skipped != null) {
      // Read in a debug log when a diver expected dots that never came.
      _log.debug('Divers not looked for in ${job.item.id}: $skipped');
      return null;
    }
    if (repository == null || id == null) return null;
    final mediaId = job.item.id;
    var check = await repository.checkFor(mediaId);
    if (check != null &&
        (check.peopleDetectorId != id ||
            check.trackerVersion != diverTrackerVersion)) {
      await repository.clear(mediaId);
      check = null;
    }
    return VideoDiverTracking(
      repository: repository,
      mediaId: mediaId,
      peopleDetectorId: id,
      sampleIntervalMs: videoSampleIntervalMs,
      resumeFrom: check,
      stored: check == null ? const [] : await repository.tracksFor(mediaId),
      newId: _newId,
      now: _now,
    );
  }

  /// A video whose fish run is current: scanned for divers alone when its
  /// divers are not current ([needsVideoDiverScan]). Returns whether it
  /// stopped between chunks and should go back in the queue.
  Future<bool> _diversOnly(
    _Job job,
    LoadedPack pack,
    int? cell,
    MediaIdentificationRun run,
    int generation,
  ) async {
    final repository = _diverTracks;
    final id = _peopleDetectorId(pack);
    if (repository == null ||
        id == null ||
        (job.carryOn && !job.original) ||
        _peopleIsOff) {
      return false;
    }
    if (!needsVideoDiverScan(
      check: await repository.checkFor(job.item.id),
      peopleDetectorId: id,
    )) {
      return false;
    }
    final reader = await _readerFor(job);
    // The divers of one version are not added to the fish of the other.
    if (reader == null || readsOriginal(reader) != _readOriginal(run)) {
      return false;
    }
    return _scanVideo(
      job,
      pack,
      cell,
      reader,
      run,
      generation,
      const [],
      fishWanted: false,
    );
  }

  /// A video deleted while it was scanned (sync applied a delete): its fish
  /// rows went with it, which the launch sweep finds orphans by, so its
  /// diver rows are removed here.
  Future<void> _dropDiversIfGone(String mediaId) async {
    if ((await _identifications.mediaHereAmong([mediaId])).isNotEmpty) return;
    await _divers?.deleteForMedia([mediaId]);
    await _diverTracks?.clear(mediaId);
  }
}
