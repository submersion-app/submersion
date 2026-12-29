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
  /// run is over, which lets go of what was prepared and never asked for.
  /// [fresh] and [resolveImage] are what the run asks for [next] with.
  /// [onDevice] says whether it can be read without downloading it: a run
  /// notes what is downloaded for an item only when it asks for it (issue
  /// #5127).
  void photoUpNext({
    required MediaItem? asked,
    required MediaItem? next,
    required bool fresh,
    required Future<bool> Function(MediaItem) onDevice,
    required Future<IdentificationImage?> Function(MediaItem) resolveImage,
  }) {
    // The one prepared while the photo before [asked] was analysed is for
    // [asked]; any other is one the run passed over.
    if (_ahead?.item.id != asked?.id) _ahead = null;
    _upNext = next == null
        ? null
        : _UpNext(next, _databaseGeneration(), fresh, onDevice, resolveImage);
  }

  /// Starts on the photo after [job]'s, whose analysis the engine was just
  /// asked for.
  void _startAhead(_Job job, LoadedPack pack) {
    final engine = _engine;
    final next = _upNext;
    if (!job.fromRun || next == null || engine is! PhotoAheadEngine) return;
    _upNext = null;
    _ahead = next;
    next.photo = _prepareAhead(next, pack, engine as PhotoAheadEngine);
  }

  Future<_AheadPhoto?> _prepareAhead(
    _UpNext next,
    LoadedPack pack,
    PhotoAheadEngine engine,
  ) async {
    try {
      if (!next.fresh && !await _willAnalyse(next.item, pack)) return null;
      if (!await next.onDevice(next.item)) return null;
      final image = await next.resolveImage(next.item);
      // Let go of, or another logbook opened, while it was read.
      if (image == null || !identical(_ahead, next)) return null;
      return (
        image: image,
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

  /// What was prepared for [job]'s photo, waited for, or null. Taken once,
  /// and only by the run it was prepared for.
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
    if (identical(_ahead, ahead)) _ahead = null;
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

/// A photo read ahead of its turn, and the ticket its preparation runs
/// under.
typedef _AheadPhoto = ({IdentificationImage image, int ticket});

/// The photo a run asks for after the one it asked for now.
class _UpNext {
  _UpNext(
    this.item,
    this.generation,
    this.fresh,
    this.onDevice,
    this.resolveImage,
  );

  final MediaItem item;

  /// The logbook it is from (the database generation).
  final int generation;
  final bool fresh;
  final Future<bool> Function(MediaItem) onDevice;
  final Future<IdentificationImage?> Function(MediaItem) resolveImage;

  /// Set once the photo before it is with the engine.
  Future<_AheadPhoto?>? photo;
}
