part of 'media_identification_service.dart';

/// Preparing a run's next photo while the one before it is analysed, named
/// and saved (issue #6264), kept beside the queue it runs beside: the same
/// library, so it shares the service's private state. Only an engine that
/// can ([PhotoAheadEngine]) does it, and only for a photo that will be
/// analysed and is on this device. Whatever goes wrong, the photo is read
/// when its turn comes, as it would have been.
extension PhotoAheadLane on MediaIdentificationService {
  /// A Find species run is about to ask for [asked], and for the photo
  /// [next] after it, or for no photo after it. Told with neither once the
  /// run is over, and as the app leaves, which lets go of what was prepared
  /// and never asked for. [fresh] is what the run asks for [next] with.
  /// [readHere] reads it from this device, or gives null: a run notes what
  /// is downloaded for an item only when it asks for it (issue #5127).
  void photoUpNext({
    required MediaItem? asked,
    required MediaItem? next,
    required bool fresh,
    required Future<IdentificationImage?> Function(MediaItem) readHere,
  }) {
    // The one prepared while the photo before [asked] was analysed is for
    // [asked]; any other is one the run passed over.
    if (_ahead?.item.id != asked?.id) _letGoAhead();
    _upNext = next == null
        ? null
        : _UpNext(next, _databaseGeneration(), fresh, readHere);
  }

  /// Starts on the photo after [job]'s, whose analysis the engine was just
  /// asked for.
  void _startAhead(_Job job, LoadedPack pack) {
    final engine = _engine;
    final next = _upNext;
    if (!job.fromRun || next == null || engine is! PhotoAheadEngine) return;
    _upNext = null;
    _letGoAhead();
    _ahead = next;
    next.photo = _prepareAhead(next, pack, engine as PhotoAheadEngine);
  }

  void _letGoAhead() {
    _aheadTimer?.cancel();
    _aheadTimer = null;
    _ahead = null;
  }

  Future<_AheadPhoto?> _prepareAhead(
    _UpNext next,
    LoadedPack pack,
    PhotoAheadEngine engine,
  ) async {
    try {
      if (!next.fresh && !await _willAnalyse(next.item, pack)) return null;
      final image = await next.readHere(next.item);
      // Let go of, or another logbook opened, while it was read.
      if (image == null || !identical(_ahead, next)) return null;
      // Its whole file can be in memory, for as long as its turn waits: for
      // the device to cool down, or for what the viewer asked for.
      _aheadTimer = Timer(_aheadKeptFor, _letGoAhead);
      return (
        image: image,
        readAt: _now(),
        ticket: engine.prepareAhead(path: image.path, bytes: image.bytes),
      );
    } on Object catch (e) {
      _log.debug('Could not prepare ${next.item.id} ahead', error: e);
      return null;
    }
  }

  /// Whether [item]'s turn will run the models over it. Its crops and place
  /// are not looked at: they seldom ask for more, and a photo wrongly passed
  /// over is only read later.
  Future<bool> _willAnalyse(MediaItem item, LoadedPack pack) async {
    final manifest = pack.pack.manifest;
    final run = await _identifications.runFor(item.id);
    return decideRefresh(
          run: run,
          packVersion: manifest.packVersion,
          detectorId: _runDetectorId(manifest, video: false),
          classifierId: manifest.classifier.embeddingId,
          cell: run?.locationCell,
          cropsPresent: true,
          embeddingsPresent: true,
          madeHere: await _madeHere(run),
        ) ==
        RefreshAction.analyse;
  }

  /// What was prepared for [job]'s photo, waited for, or null: also when it
  /// was read too long ago ([_aheadKeptFor]). Taken once, and only by the run
  /// it was prepared for.
  Future<_AheadPhoto?> _takeAhead(_Job job) async {
    final ahead = _ahead;
    if (!job.fromRun ||
        ahead == null ||
        ahead.item.id != job.item.id ||
        ahead.generation != job.generation) {
      return null;
    }
    // Kept until it is there: letting go of it would stop it.
    final photo = await ahead.photo;
    if (identical(_ahead, ahead)) _letGoAhead();
    // The clock too: a timer stands still while the app is suspended.
    if (photo == null || _now().difference(photo.readAt) > _aheadKeptFor) {
      return null;
    }
    return photo;
  }

  /// Asks the engine for [image]'s analysis, by its [ticket] when it was
  /// prepared.
  Future<VisionAnalysis> _askEngine(IdentificationImage image, int? ticket) {
    final engine = _engine;
    if (ticket != null && engine is PhotoAheadEngine) {
      return (engine as PhotoAheadEngine).analyzeAhead(
        ticket,
        path: image.path,
        bytes: image.bytes,
      );
    }
    return image.path != null
        ? engine.analyze(path: image.path)
        : engine.analyze(bytes: image.bytes);
  }
}

/// A photo read ahead of its turn, when it was, and the ticket its
/// preparation runs under.
typedef _AheadPhoto = ({
  IdentificationImage image,
  DateTime readAt,
  int ticket,
});

/// The photo a run asks for after the one it asked for now.
class _UpNext {
  _UpNext(this.item, this.generation, this.fresh, this.readHere);

  final MediaItem item;

  /// The logbook it is from (the database generation).
  final int generation;
  final bool fresh;
  final Future<IdentificationImage?> Function(MediaItem) readHere;

  /// Set once the photo before it is with the engine.
  Future<_AheadPhoto?>? photo;
}
