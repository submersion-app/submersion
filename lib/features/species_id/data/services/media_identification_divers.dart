part of 'media_identification_service.dart';

/// Each photo's check for divers (issue #5887), beside its fish run and
/// never changing it: stored from a fish analysis's own pass, or made by the
/// people detector alone when only the check is missing.
extension _Divers on MediaIdentificationService {
  /// The installed diver model's id: null with diver finding off, no
  /// people detector for this engine, or no people model on disk (a pack
  /// whose manifest names one the diver has not downloaded).
  String? _peopleDetectorId(LoadedPack pack) {
    if (!diverDetectionEnabled || pack.pack.peopleDetectorPath == null) {
      return null;
    }
    final engine = _engine.engineName;
    if (engine == null) return null;
    return pack.pack.manifest.peopleDetectorFor(engine)?.detector.id;
  }

  /// Stores [people] as the photo's check. Nothing is stored when the
  /// people detector did not look ([people] null) or another logbook
  /// opened meanwhile.
  Future<void> _storeDiverCheck(
    String mediaId,
    LoadedPack pack,
    List<DetectedBox>? people,
    int generation,
  ) async {
    final divers = _divers;
    final id = _peopleDetectorId(pack);
    if (divers == null || id == null || people == null) return;
    if (_databaseGeneration() != generation) return;
    await divers.store(mediaId, id, people);
  }

  /// A photo opened, or reached by a "Find species" run, whose fish run is
  /// current but whose diver check is missing or made with another diver
  /// model: only the people detector runs. A carried-on scan never asks for
  /// it.
  /// It never fails the photo's job: a diver call that throws stores no
  /// check, so the photo is looked at again, and the fish carry on.
  Future<void> _checkDivers(_Job job, LoadedPack pack, int generation) async {
    final divers = _divers;
    final id = _peopleDetectorId(pack);
    if (divers == null || id == null || job.carryOn) return;
    if (_peopleIsOff) return;
    final item = job.item;
    try {
      if (!needsDiverCheck(
        check: await divers.checkFor(item.id),
        peopleDetectorId: id,
      )) {
        return;
      }
      final image = await (job.resolveImage ?? _resolveImage)(item);
      if (image == null || _databaseGeneration() != generation) return;
      final PeopleAnalysis found;
      try {
        found = await _detectPeopleIn(pack, image);
      } finally {
        _armIdleUnload();
      }
      _notePeopleOff(found.peopleFailure);
      await _storeDiverCheck(item.id, pack, found.people, generation);
      // A delete applied by sync during the call took the photo and its
      // fish rows, which the launch sweep finds orphans by: nothing would
      // ever remove this check. A fish analysis needs no such look, since
      // its run is written after its check and the sweep purges both.
      if ((await _identifications.mediaHereAmong([item.id])).isEmpty) {
        await divers.deleteForMedia([item.id]);
      }
    } on Object catch (e) {
      _log.debug('Could not check ${item.id} for divers', error: e);
    }
  }

  /// Whether the loaded models' people detector failed: off until the
  /// next load, as the engines keep it.
  bool get _peopleIsOff =>
      _loadedModels != null && _peopleOffAt != null && _peopleOffAt == _loads;

  /// Notes a people [failure] from the loaded models.
  void _notePeopleOff(String? failure) {
    if (failure != null) _peopleOffAt = _loads;
  }

  /// The people detector over [image], with the reload-once of
  /// `_analyseImage`.
  Future<PeopleAnalysis> _detectPeopleIn(
    LoadedPack pack,
    IdentificationImage image,
  ) async {
    Future<PeopleAnalysis> attempt() async {
      await _ensureLoaded(pack);
      return image.path != null
          ? _engine.detectPeople(path: image.path)
          : _engine.detectPeople(bytes: image.bytes);
    }

    try {
      return await attempt();
    } on VisionEngineException catch (e) {
      if (e.code != VisionEngineException.notLoaded) rethrow;
      _loadedModels = null;
      return attempt();
    }
  }
}
