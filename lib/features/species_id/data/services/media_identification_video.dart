part of 'media_identification_service.dart';

/// Scanning videos (issue #4675), kept beside the queue it runs in: the
/// same library, so it shares the service's private state.
extension _VideoScanning on MediaIdentificationService {
  /// A video (issue #4675): resumed, scanned from the start, or named
  /// again, as [decideVideoRefresh] says. Returns whether it stopped
  /// between chunks for other work and should go back in the queue.
  Future<bool> _refreshVideo(
    _Job job,
    LoadedPack pack,
    MediaIdentificationRun? run,
    List<MediaIdentification> stored,
    List<MediaIdentification> undecided,
    Map<String, Float32List> embeddings, {
    required int? cell,
    required bool cropsPresent,
    required bool embeddingsPresent,
    required bool madeHere,
    required int generation,
  }) async {
    final manifest = pack.pack.manifest;
    final ofOriginal = _readOriginal(run);
    if (job.fromRun && ofOriginal) {
      job.leftAlone = true;
      return false;
    }
    final unknown = _versionUnknown(job.item, run, madeHere: madeHere);
    if (unknown && !job.original && !job.asked && !job.fresh) {
      job
        ..outcome = RunItemOutcome.skipped
        ..leftAlone = true;
      return false;
    }
    if (job.original) {
      // It starts over what the smaller copy found, and never what there
      // is nothing of.
      job.fresh = run != null && (job.fresh || !ofOriginal);
    } else if (unknown || (ofOriginal && job.pickedReader != null)) {
      // The smaller copy picked by name is read, whatever else the
      // original's results would need; and nothing carries on a scan of a
      // version that is not known.
      job.fresh = true;
    }
    // A fresh request scans from the start whatever the video needs.
    final action = job.fresh
        ? VideoRefreshAction.rescan
        : decideVideoRefresh(
            run: run,
            packVersion: manifest.packVersion,
            detectorId: _runDetectorId(manifest, video: true),
            classifierId: manifest.classifier.embeddingId,
            cell: cell,
            cropsPresent: cropsPresent,
            embeddingsPresent: embeddingsPresent,
            madeHere: madeHere,
          );
    switch (action) {
      case VideoRefreshAction.none:
        return _diversOnly(job, pack, cell, run!, generation);
      case VideoRefreshAction.rename:
        await _rename(pack, run!, undecided, embeddings, cell, generation);
        final renamed = await _identifications.runFor(job.item.id) ?? run;
        return _diversOnly(job, pack, cell, renamed, generation);
      case VideoRefreshAction.resume:
        // The app going to the background cuts a scan short, and nobody
        // names a version on the way back (issue #6158).
        final reader =
            (ofOriginal && !job.asked ? await _originalStillHere(job) : null) ??
            await _readerFor(job);
        if (reader == null) return false;
        if (readsOriginal(reader) != ofOriginal) {
          // One scan never mixes the versions (issue #6158): it waits for
          // its own, unless the diver asked for this one.
          if (!job.asked) {
            // Not looked at, so a run does not count it, and gives back a
            // scan it took over.
            job
              ..outcome = RunItemOutcome.skipped
              ..leftAlone = true;
            return false;
          }
          job.fresh = true;
          return _startOver(
            job,
            pack,
            run,
            stored,
            reader,
            cell: cell,
            generation: generation,
          );
        }
        var from = run!;
        final moved =
            from.packVersion != manifest.packVersion ||
            from.locationCell != cell;
        var now = stored;
        if (moved && embeddingsPresent) {
          await _rename(pack, from, undecided, embeddings, cell, generation);
          from = await _identifications.runFor(job.item.id) ?? from;
          now = await _identifications.forMedia(job.item.id);
        }
        // A rescan stopped part-way: what the diver said about a fish not
        // yet reached is still to be carried to its fresh track (rows this
        // scan stored lie inside the stretches it scanned).
        final scanned = from.scanned;
        final ahead = [
          for (final i in now)
            if (i.saidByDiver &&
                !scanned.coversRange(i.startMs ?? 0, i.endMs ?? 0))
              i,
        ];
        return _scanVideo(job, pack, cell, reader, from, generation, ahead);
      case VideoRefreshAction.rescan:
        // The app never puts the smaller copy's results in place of the
        // original's by itself (issue #6158).
        if (ofOriginal && !job.original && !job.fresh && !job.asked) {
          return false;
        }
        final reader = await _readerFor(job);
        if (reader == null) return false;
        return _startOver(
          job,
          pack,
          run,
          stored,
          reader,
          cell: cell,
          generation: generation,
        );
    }
  }

  /// Scans [job]'s video from the start through [reader], in place of
  /// [run] and the rows [stored] with it.
  Future<bool> _startOver(
    _Job job,
    LoadedPack pack,
    MediaIdentificationRun? run,
    List<MediaIdentification> stored,
    VideoFileReader reader, {
    required int? cell,
    required int generation,
  }) async {
    final manifest = pack.pack.manifest;
    // What is stored goes only for a scan that can begin (issue #6158).
    final begins = readsOriginal(reader)
        ? await _decodes(job, pack, reader, inPlaceOf: run)
        : run == null || await _opens(job, reader);
    if (!begins) return false;
    // A download may have been waited for: nothing of another logbook opened
    // meanwhile is cleared.
    if (_databaseGeneration() != generation) {
      job.outcome = RunItemOutcome.skipped;
      return false;
    }
    // Dismissals come back only for a video that is looked at again.
    var rows = stored;
    if (job.fresh) {
      // Its divers are found again from the start too (issue #5887).
      await _diverTracks?.clear(job.item.id);
      final reopened = await _reopen(job, stored);
      if (reopened == null) return false;
      rows = reopened;
    }
    // What the diver said about a fish (a decision, or a claim from
    // the frame) is carried to the fresh track of the same fish; the
    // app's own guesses are found again.
    final carry = [
      for (final i in rows)
        if (i.saidByDiver) i,
    ];
    final dropped = [
      for (final i in rows)
        if (!carry.contains(i)) i.id,
    ];
    final runId = _newRunId();
    final start = MediaIdentificationRun(
      mediaId: job.item.id,
      packVersion: manifest.packVersion,
      detectorId: videoRunDetectorId(manifest.detectorSetId),
      classifierId: manifest.classifier.embeddingId,
      locationCell: cell,
      analysedAt: _now().toUtc(),
      imageWidth: run?.imageWidth ?? 0,
      imageHeight: run?.imageHeight ?? 0,
      detectionCount: carry.length,
      scannedMs: 0,
      // Known already: the analysed stretches show from the start.
      videoDurationMs: run?.videoDurationMs,
      // A scan from the start is a new run here (issue #4876); its
      // later chunks keep this id.
      analysedBy: await _deviceId(),
      runId: runId,
      namingBars: NamingBars.fromNaming(manifest.naming),
    );
    final original = readsOriginal(reader);
    await _originalScans?.started(
      runId,
      original: original,
      hasOriginal: _originalPlayable(job.item),
    );
    // Last before anything is stored: another logbook may have been opened
    // during any wait above.
    if (_databaseGeneration() != generation) {
      await _originalScans?.replaced(runId);
      return false;
    }
    await _identifications.storeRun(
      start,
      insert: const [],
      deleteIds: dropped,
    );
    await _originalScans?.replaced(run?.runId);
    await _embeddings.delete(dropped);
    await _crops.delete(job.item.id, dropped);
    // From here a job put back carries on rather than starting over.
    job.freshStarted();
    return _scanVideo(job, pack, cell, reader, start, generation, carry);
  }

  /// Whether a request for other media is waiting. One for this same video
  /// (its location arrived late) waits for the scan to end, then names
  /// what was found for the new place, rather than stopping the scan.
  bool _otherWaiting(_Job job) => _waiting.keys.any((id) => id != job.item.id);

  /// Whether [job]'s scan should give way, to be put back: a pack change, a
  /// request for other media, or a carried-on scan held back (issue #5334).
  bool _yields(_Job job) =>
      _paused > 0 || _otherWaiting(job) || (job.carryOn && _carryOnBlocked);

  /// Whether the diver asked for this same video again from the start
  /// (issue #4825): the scan under way gives way to it.
  bool _freshWaiting(_Job job) =>
      (job.fromRun ? _runWaiting : _waiting)[job.item.id]?.fresh ?? false;

  /// The scan of [job]'s video has read on to [progress] inside a chunk
  /// (issue #5141). Watchers are told once a whole percent is passed, which
  /// is as fine as the menu shows it, not at every frame.
  void _scanMoved(_Job job, double progress) {
    if (!identical(_running, job)) return;
    final before = _videoProgress;
    _videoProgress = progress;
    if (before == null || (progress * 100).floor() != (before * 100).floor()) {
      _changed();
    }
  }

  /// Scans [job]'s video a chunk at a time from [from]. Between chunks it
  /// stops when the video was left, another logbook opened, a pack change
  /// or a newer request is waiting (then it returns true, to be put back),
  /// or the service is closing. Never throws.
  Future<bool> _scanVideo(
    _Job job,
    LoadedPack pack,
    int? cell,
    VideoFileReader reader,
    MediaIdentificationRun from,
    int generation,
    List<MediaIdentification> carry, {
    bool fishWanted = true,
  }) async {
    job.asked = false;
    final divers = await _videoDivers(job, pack);
    // One worker holds the candidate table for the whole scan; without it
    // each chunk's naming copies the table into a new isolate. A scan for
    // divers only names no fish, so it starts none.
    CropNamingWorker? worker;
    if (fishWanted) {
      try {
        worker = await CropNamingWorker.start(pack, cell);
      } on Object catch (e) {
        _log.debug('Naming without a worker isolate', error: e);
      }
    }
    late final VideoIdentificationScan scan;
    scan = VideoIdentificationScan(
      engine: _engine,
      pack: pack,
      identifications: _identifications,
      embeddings: _embeddings,
      crops: _crops,
      item: job.item,
      cell: cell,
      reader: reader,
      name: worker?.name ?? (crops) => nameCrops(pack, crops, cell),
      now: _now,
      newId: _newId,
      databaseGeneration: _databaseGeneration,
      generation: generation,
      resumeFrom: from,
      carry: carry,
      divers: divers,
      fishWanted: fishWanted,
      onPeopleOff: _notePeopleOff,
      playhead: () => _playheads[job.item.id],
      onFollowed: (sequence) => _followedPlayheads[job.item.id] = sequence,
      firstChunkMs: _firstVideoChunkMs,
      reload: () async {
        _loadedModels = null;
        await _ensureLoaded(pack);
      },
      memoryReadout: _memoryReadout,
      onProgress: () => _scanMoved(job, scan.progress),
      keepGoing: () =>
          !job.stopForLeaving() &&
          !_disposed &&
          !_yields(job) &&
          !_freshWaiting(job) &&
          _databaseGeneration() == generation,
    );
    _videoProgress = scan.progress;
    _changed();
    try {
      while (true) {
        if (job.stopForLeaving() ||
            _disposed ||
            _freshWaiting(job) ||
            _databaseGeneration() != generation) {
          await scan.finish();
          return false;
        }
        if (_yields(job)) {
          await scan.finish();
          return true;
        }
        await _ensureLoaded(pack);
        // Models the system freed mid-chunk are loaded again inside the
        // scan, which retries only the call that found them gone.
        final bool more;
        try {
          more = await scan.runChunk();
        } on VideoScanStopped {
          // Stopped between batches: that chunk is scanned again next
          // time, and the tracks open where it began are kept, unnamed
          // (the stop has waited for a batch already). Put back only for a
          // pack change or a newer request.
          await scan.finish(naming: false);
          return !job.cancelled &&
              !_disposed &&
              _databaseGeneration() == generation &&
              _yields(job);
        }
        // The chip row and sheet agree with the labels, which reconcile in
        // memory, while the scan is still running (issue #4709). Then only
        // the clearest crops of each species stay (issue #5032). A scan for
        // divers only (issue #5887) changes no fish: it writes no decision
        // and deletes no crop, which a species tag still syncing could
        // otherwise undo.
        if (fishWanted) {
          await reconcile(job.item.id);
          if (_databaseGeneration() == generation) {
            await _capper.cap(job.item.id);
          }
        }
        _videoProgress = scan.progress;
        _changed();
        // It got further: a later background stop gets its own retry.
        job.foregroundRetried = false;
        if (!more) {
          // The end, another logbook, or a file that cannot be opened any
          // more: in the last, the tracks open where it stopped are kept.
          await scan.finish(naming: false);
          return false;
        }
      }
    } on Object catch (e) {
      // In the background, too hot, or a failure: what was stored stays,
      // and the next opening carries on from it.
      _log.debug('Video scan of ${job.item.id} stopped', error: e);
      job.outcome = runOutcomeOf(e);
      try {
        await scan.finish();
      } on Object {
        // The open tracks are lost; the stored progress is not.
      }
      return false;
    } finally {
      // A finish names and stores the tracks still open, with their crops.
      if (_databaseGeneration() == generation) {
        if (fishWanted) await _capper.cap(job.item.id);
        if (divers != null) await _dropDiversIfGone(job.item.id);
      }
      _armIdleUnload();
      await worker?.close();
    }
  }
}
