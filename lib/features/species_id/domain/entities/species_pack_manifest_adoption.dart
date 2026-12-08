part of 'species_pack_manifest.dart';

/// Taking a republished manifest of the installed pack in place (issues
/// #4721, #5448), apart from the manifest's parsing.
extension SpeciesPackManifestAdoption on SpeciesPackManifest {
  /// Whether [published] may replace this installed manifest in place,
  /// with at most its names file downloaded (issues #4721, #5448): the same
  /// pack version, and nothing changed but the naming levels, the precision
  /// measured at the suggest bars, the credits, the names file and the
  /// files of engines other than [engine], which this device never
  /// downloads. Anything else needs a new version.
  bool adoptableFrom(SpeciesPackManifest published, {required String engine}) =>
      published.packVersion == packVersion &&
      published != this &&
      _withoutAdoptable(engine) == published._withoutAdoptable(engine);

  /// This manifest without what a republish may change, so a manifest
  /// that adds levels and one that withdraws them compare alike, and one
  /// that adds another engine's models compares alike too. The names file
  /// may come, change or go (issue #5448): it is downloaded alone.
  SpeciesPackManifest _withoutAdoptable(String engine) => copyWith(
    naming: naming.withoutLevels,
    credits: const [],
    files: [
      for (final file in filesFor(engine))
        if (file.name != SpeciesPackManifest.namesFile) file,
    ],
  );
}
