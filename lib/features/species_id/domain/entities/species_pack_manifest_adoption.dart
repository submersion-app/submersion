part of 'species_pack_manifest.dart';

/// Taking a republished manifest of the installed pack in place (issues
/// #4721, #5448, #5887), apart from the manifest's parsing.
extension SpeciesPackManifestAdoption on SpeciesPackManifest {
  /// Whether [published] may replace this installed manifest in place,
  /// with at most its names file downloaded (issues #4721, #5448): the same
  /// pack version, and nothing changed but the naming levels, the precision
  /// measured at the suggest bars, the credits, the names file, the files
  /// of engines other than [engine], which this device never downloads,
  /// and the people detector with its model (issue #5887), which is taken
  /// only when the diver asks ([offersPeopleModel]). Anything else needs a
  /// new version.
  bool adoptableFrom(SpeciesPackManifest published, {required String engine}) =>
      published.packVersion == packVersion &&
      published != this &&
      _withoutAdoptable(engine) == published._withoutAdoptable(engine);

  /// Whether [published], a republish of this installed version, offers
  /// this device a diver model it does not have (issue #5887): it lists a
  /// people detector and its model for [engine], it differs from this
  /// manifest in nothing a republish may not change, and the pack holds
  /// no people model ([hasPeopleModel] false) or one other than the model
  /// listed.
  bool offersPeopleModel(
    SpeciesPackManifest published, {
    required String engine,
    required bool hasPeopleModel,
  }) {
    if (published.packVersion != packVersion) return false;
    final offered = published._peopleModelEntry(engine);
    if (offered == null) return false;
    if (_withoutAdoptable(engine) != published._withoutAdoptable(engine)) {
      return false;
    }
    if (!hasPeopleModel) return true;
    return _peopleModelEntry(engine)?.sha256 != offered.sha256;
  }

  /// This engine's people model file, when the manifest lists a people
  /// detector this engine runs.
  PackFile? _peopleModelEntry(String engine) {
    final people = peopleDetectorFor(engine);
    if (people == null) return null;
    return fileNamed(
      SpeciesPackManifest.modelFile(people.detector.file, engine),
      engine,
    );
  }

  /// This manifest without what a republish may change, so a manifest
  /// that adds levels and one that withdraws them compare alike, and one
  /// that adds another engine's models compares alike too. The names file
  /// may come, change or go (issue #5448): it is downloaded alone. The
  /// people detector and its model may come or change (issue #5887): the
  /// model is downloaded alone, when the diver asks.
  SpeciesPackManifest _withoutAdoptable(String engine) {
    final people = peopleDetector;
    final peopleFile = people == null
        ? null
        : SpeciesPackManifest.modelFile(people.detector.file, engine);
    return SpeciesPackManifest(
      formatVersion: formatVersion,
      packVersion: packVersion,
      detectors: detectors,
      boxes: boxes,
      classifier: classifier,
      naming: naming.withoutLevels,
      region: region,
      cropThumbnailSize: cropThumbnailSize,
      files: [
        for (final file in filesFor(engine))
          if (file.name != SpeciesPackManifest.namesFile &&
              file.name != peopleFile)
            file,
      ],
      credits: const [],
      source: source,
    );
  }
}
