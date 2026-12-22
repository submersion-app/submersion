import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/marine_life/data/services/species_seed_service.dart';
import 'package:submersion/features/marine_life/presentation/species_name_lookup.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

final _assetPath = p.join('assets', 'data', 'species.json');

/// The bundled catalog itself (issue #4966): one row per species, and every
/// retired id names a row that is still there.
void main() {
  test('no two catalog rows share a scientific name', () async {
    final catalog = SpeciesSeedService.parseCatalog(
      await File(_assetPath).readAsString(),
    );
    final byName = <String, List<String>>{};
    for (final species in catalog.species) {
      final name = species.scientificName?.trim().toLowerCase() ?? '';
      if (name.isEmpty) continue;
      byName.putIfAbsent(name, () => []).add(species.id);
    }
    final twins = {
      for (final entry in byName.entries)
        if (entry.value.length > 1) entry.key: entry.value,
    };
    expect(twins, isEmpty);
  });

  test('every retired id is gone and names a row that is there', () async {
    final catalog = SpeciesSeedService.parseCatalog(
      await File(_assetPath).readAsString(),
    );
    final ids = catalog.species.map((s) => s.id).toSet();
    expect(catalog.retired, isNotEmpty);
    for (final entry in catalog.retired.entries) {
      expect(ids, isNot(contains(entry.key)), reason: entry.key);
      expect(ids, contains(entry.value), reason: entry.value);
    }
  });

  test('carries the Mediterranean species divers suggested', () async {
    // Issues #5274, #4330 and #4334, added in catalog version 4.
    final catalog = SpeciesSeedService.parseCatalog(
      await File(_assetPath).readAsString(),
    );
    expect(catalog.version, greaterThanOrEqualTo(4));
    final byId = {for (final s in catalog.species) s.id: s};
    const expected = {
      'sp_red_scorpionfish': 'Scorpaena scrofa',
      'sp_mediterranean_parrotfish': 'Sparisoma cretense',
      'sp_two_banded_seabream': 'Diplodus vulgaris',
    };
    for (final entry in expected.entries) {
      final species = byId[entry.key];
      expect(species, isNotNull, reason: entry.key);
      expect(species!.scientificName, entry.value);
      expect(species.category, SpeciesCategory.fish);
      expect(species.taxonomyClass, 'Actinopterygii');
    }
  });

  test('carries the bowmouth guitarfish a diver suggested', () async {
    // Issue #5974, added in catalog version 5. WoRMS and iNaturalist spell
    // it ancylostomus; GBIF's older ancylostoma still resolves to its key.
    final catalog = SpeciesSeedService.parseCatalog(
      await File(_assetPath).readAsString(),
    );
    expect(catalog.version, greaterThanOrEqualTo(5));
    final species = catalog.species.singleWhere(
      (s) => s.id == 'sp_bowmouth_guitarfish',
    );
    expect(species.commonName, 'Bowmouth Guitarfish');
    expect(species.scientificName, 'Rhina ancylostomus');
    expect(species.category, SpeciesCategory.ray);
    expect(species.taxonomyClass, 'Chondrichthyes');
    // The French name the diver searched for, not iNaturalist's.
    expect(
      builtInSpeciesName(
        lookupAppLocalizations(const Locale('fr')),
        'sp_bowmouth_guitarfish',
      ),
      'Raie-guitare à nez rond',
    );
  });

  test('a catalog without a retired map retires nothing', () {
    final catalog = SpeciesSeedService.parseCatalog(
      '{"version": 1, "species": []}',
    );
    expect(catalog.retired, isEmpty);
  });
}
