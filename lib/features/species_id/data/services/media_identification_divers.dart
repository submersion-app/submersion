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

  /// A photo opened whose fish run is current but whose diver check is
  /// missing or made with another diver model: only the people detector
  /// runs. A "Find species" run or a carried-on scan never asks for it.
  Future<void> _checkDivers(_Job job, LoadedPack pack, int generation) async {
    final divers = _divers;
    final id = _peopleDetectorId(pack);
    if (divers == null || id == null || job.fromRun || job.carryOn) return;
    final item = job.item;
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
    await _storeDiverCheck(item.id, pack, found.people, generation);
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
