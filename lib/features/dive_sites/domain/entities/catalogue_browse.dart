import 'package:equatable/equatable.dart';

import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';

/// The country code and the region name that stand for "none": the records
/// of a kind with no country, or of a country with no region. Lower case,
/// so it can never be an ISO code.
const kCatalogueOther = 'other';

/// The sections of the site catalogue browser.
enum CatalogueSection {
  sites,
  wrecks,
  lakes;

  /// The kind of built-in record the section lists; null for the lakes,
  /// which come from the lake pack and not from the site catalogue.
  CatalogueKind? get kind => switch (this) {
    sites => CatalogueKind.site,
    wrecks => CatalogueKind.register,
    lakes => null,
  };
}

/// A country of the catalogue and how many records of one kind it holds.
class CatalogueCountryCount extends Equatable {
  const CatalogueCountryCount({
    required this.code,
    this.name,
    required this.count,
  });

  /// ISO 3166-1 alpha-2 in upper case, or [kCatalogueOther].
  final String code;

  /// The country's English name as the catalogue gives it.
  final String? name;
  final int count;

  CatalogueCountryCount copyWith({String? code, String? name, int? count}) =>
      CatalogueCountryCount(
        code: code ?? this.code,
        name: name ?? this.name,
        count: count ?? this.count,
      );

  @override
  List<Object?> get props => [code, name, count];
}

/// A region of a country and how many records of one kind it holds.
class CatalogueRegionCount extends Equatable {
  const CatalogueRegionCount({this.region, required this.count});

  /// Null for the records that name no region.
  final String? region;
  final int count;

  CatalogueRegionCount copyWith({String? region, int? count}) =>
      CatalogueRegionCount(
        region: region ?? this.region,
        count: count ?? this.count,
      );

  @override
  List<Object?> get props => [region, count];
}

/// Which records a browse list shows.
class CatalogueBrowseScope extends Equatable {
  const CatalogueBrowseScope({
    required this.kind,
    required this.country,
    this.region,
  });

  final CatalogueKind kind;

  /// An ISO code, or [kCatalogueOther] for the records with no country.
  final String country;

  /// A region's name, [kCatalogueOther] for the records with no region, or
  /// null for the whole country.
  final String? region;

  CatalogueBrowseScope copyWith({
    CatalogueKind? kind,
    String? country,
    String? region,
  }) => CatalogueBrowseScope(
    kind: kind ?? this.kind,
    country: country ?? this.country,
    region: region ?? this.region,
  );

  @override
  List<Object?> get props => [kind, country, region];
}

/// What a browse row shows of a catalogue record.
class CatalogueBrowseRecord extends Equatable {
  const CatalogueBrowseRecord({
    required this.id,
    required this.name,
    this.place,
    this.maxDepth,
    required this.kind,
    this.typeIds = const [],
  });

  /// The row for a whole record, as a search returns it. A search spans
  /// countries, so its place line names the country too.
  factory CatalogueBrowseRecord.fromSite(CatalogueSite site) {
    final parts = [
      catalogueBrowsePlace(
        locality: site.locality,
        bodyOfWater: site.bodyOfWater,
      ),
      _text(site.country),
    ].nonNulls;
    return CatalogueBrowseRecord(
      id: site.id,
      name: site.name,
      place: parts.isEmpty ? null : parts.join(', '),
      maxDepth: site.maxDepth,
      kind: site.kind,
      typeIds: site.typeIds,
    );
  }

  final String id;
  final String name;

  /// Where the record is, within the list it is shown in.
  final String? place;

  /// Meters.
  final double? maxDepth;
  final CatalogueKind kind;

  /// Built-in site type ids (`wreck`, `reef`).
  final List<String> typeIds;

  CatalogueBrowseRecord copyWith({
    String? id,
    String? name,
    String? place,
    double? maxDepth,
    CatalogueKind? kind,
    List<String>? typeIds,
  }) => CatalogueBrowseRecord(
    id: id ?? this.id,
    name: name ?? this.name,
    place: place ?? this.place,
    maxDepth: maxDepth ?? this.maxDepth,
    kind: kind ?? this.kind,
    typeIds: typeIds ?? this.typeIds,
  );

  @override
  List<Object?> get props => [id, name, place, maxDepth, kind, typeIds];
}

/// The place a browse row names: the locality, or failing that the body
/// of water.
String? catalogueBrowsePlace({String? locality, String? bodyOfWater}) =>
    _text(locality) ?? _text(bodyOfWater);

String? _text(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
