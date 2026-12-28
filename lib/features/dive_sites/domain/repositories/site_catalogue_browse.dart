import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';

/// The built-in site catalogue as the catalogue browser reads it: by kind,
/// then country, then region.
///
/// Like [SiteCatalogue]'s, these reads never throw: a catalogue that is
/// not loaded yet, or cannot be reached, answers as an empty one.
abstract interface class SiteCatalogueBrowse {
  /// How many records of [kind] the catalogue holds.
  Future<int> count(CatalogueKind kind);

  /// The countries holding records of [kind], by code, the records with no
  /// country last under [kCatalogueOther].
  Future<List<CatalogueCountryCount>> countries(CatalogueKind kind);

  /// The regions of [country] holding records of [kind], by name, the
  /// records with no region last. Empty for a country the catalogue does
  /// not hold.
  Future<List<CatalogueRegionCount>> regions(
    CatalogueKind kind,
    String country,
  );

  /// Every record of [scope], by name. With [words], only the records
  /// that hold every one of them in their name, their locality, their
  /// island or their body of water, or in their region when [scope] names
  /// none. Never in what every record of the scope shares: its country,
  /// and the region of a scope that names one.
  Future<List<CatalogueBrowseRecord>> records(
    CatalogueBrowseScope scope, {
    String words = '',
  });
}
