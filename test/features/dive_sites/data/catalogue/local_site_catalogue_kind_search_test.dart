import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/geocoding/sea_area_index.dart';
import 'package:submersion/features/dive_sites/data/catalogue/local_site_catalogue.dart';
import 'package:submersion/features/dive_sites/data/catalogue/site_catalogue_importer.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// A search of the catalogue for one kind of record, which is how the site
/// catalogue browser caps its dive sites and its wrecks apart.

class _Bundle extends AssetBundle {
  _Bundle(this.catalogue);

  final String catalogue;

  @override
  Future<ByteData> load(String key) async {
    final text = key == kSiteCatalogueAsset ? catalogue : 'fixture';
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(text)));
  }
}

// No sea table: the shipped table's loader caches for the whole isolate
// (#2500).
Future<SeaAreaIndex?> _noSeaTable() async => null;

/// Scapa Flow, which [_at] places its records north of.
const _scapa = GeoPoint(58.9, -3.1);

Map<String, Object?> _at(
  String id,
  String name,
  double northMeters, {
  bool register = false,
}) => {
  'id': id,
  'name': name,
  'lat': 58.9 + northMeters / 111194.93,
  'lon': -3.1,
  if (register) 'kind': 'register',
  'source': 'osm',
  'trust': 'verified',
};

Future<LocalSiteCatalogue> _catalogueOf(List<Object?> sites) async {
  final db = LocalCacheDatabase(
    NativeDatabase.memory(setup: registerAppSqlFunctions),
  );
  addTearDown(db.close);
  await SiteCatalogueImporter(
    database: db,
    bundle: _Bundle(
      jsonEncode({
        'metadata': {'format': 2, 'sources': <String, Object?>{}},
        'sites': sites,
      }),
    ),
  ).importIfChanged();
  return LocalSiteCatalogue(database: db, seaAreas: _noSeaTable);
}

List<String> _idsOf(List<CatalogueSite> sites) =>
    sites.map((s) => s.id).toList();

void main() {
  test('a search of one kind returns that kind alone', () async {
    final catalogue = await _catalogueOf([
      _at('wreck_a', 'Alpha Reef', 400000, register: true),
      _at('site_b', 'Beta Reef', 400000),
      _at('wreck_here', 'Here Reef', 100, register: true),
    ]);

    expect(_idsOf(await catalogue.search('reef', kind: CatalogueKind.site)), [
      'site_b',
    ]);
    expect(
      _idsOf(
        await catalogue.search(
          'reef',
          kind: CatalogueKind.register,
          areaFirst: _scapa,
        ),
      ),
      ['wreck_here', 'wreck_a'],
    );
  });

  test('the limit of a search of one kind counts that kind alone', () async {
    // Dive sites come first in a search: without the kind they would
    // fill the limit and no register record would be returned.
    final catalogue = await _catalogueOf([
      _at('site_a', 'Alpha Reef', 400000),
      _at('site_b', 'Beta Reef', 400000),
      _at('wreck_c', 'Gamma Reef', 400000, register: true),
      _at('wreck_d', 'Delta Reef', 400000, register: true),
      _at('wreck_e', 'Epsilon Reef', 400000, register: true),
    ]);

    expect(
      _idsOf(
        await catalogue.search('reef', kind: CatalogueKind.register, limit: 2),
      ),
      ['wreck_d', 'wreck_e'],
    );
  });
}
