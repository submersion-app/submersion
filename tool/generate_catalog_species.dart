// Turns one batch seed under tool/data/species_batches/ into catalog rows.
// Names come from iNaturalist, then the batch's <batch>_name_overrides.json
// (hand-authored, locale by locale) fills or corrects them.
//
//   dart run tool/generate_catalog_species.dart tool/data/species_batches/<batch>_seed.json
//
// Network (iNaturalist, one request per species, one per second). Appends
// the batch's rows to assets/data/species.json (version bumped, retired map
// kept), writes the batch's <batch>_localized.json, then prints the
// follow-ups. A seed row already in the catalog stops the run, so a batch
// cannot be applied twice.
import 'dart:convert';
import 'dart:io';

import 'src/inaturalist_names_client.dart';
import 'src/species_tool_support.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln(
      'Usage: dart run tool/generate_catalog_species.dart '
      'tool/data/species_batches/<batch>_seed.json',
    );
    exit(64);
  }
  final paths = speciesBatchPaths(args.single);
  final seed = (jsonDecode(await File(paths.seed).readAsString()) as List)
      .cast<Map<String, dynamic>>();
  final catalogFile = File('assets/data/species.json');
  final catalog =
      jsonDecode(await catalogFile.readAsString()) as Map<String, dynamic>;
  final rows = (catalog['species'] as List).cast<Map<String, dynamic>>();
  validateSpeciesSeed(seed, rows);

  final overridesFile = File(paths.overrides);
  final overrides = overridesFile.existsSync()
      ? (jsonDecode(await overridesFile.readAsString()) as Map<String, dynamic>)
      : const <String, dynamic>{};
  validateSpeciesNameOverrides(overrides, seed);

  final client = InaturalistNamesClient();
  final localized = <Map<String, dynamic>>[];
  final added = <Map<String, dynamic>>[];
  try {
    for (final entry in seed) {
      final scientific = entry['scientificName'] as String;
      final taxon = await client.taxonByScientificName(
        scientific,
        taxonId: entry['inaturalistTaxonId'] as int?,
      );
      if (taxon == null) stderr.writeln('No iNaturalist taxon for $scientific');
      final commonName = entry['commonName'] as String;
      final names = applyCuratedNames(
        localizedNamesFromTaxon(taxon ?? const {}, englishFallback: commonName),
        commonName,
        overrides:
            (overrides[entry['id']] as Map<String, dynamic>?) ?? const {},
      );
      added.add({
        'id': entry['id'],
        'commonName': names['en'],
        'scientificName': scientific,
        'category': entry['category'],
        'taxonomyClass': entry['taxonomyClass'],
        'description': (entry['description'] as Map<String, dynamic>)['en'],
      });
      localized.add({
        'id': entry['id'],
        'names': names,
        'descriptions': entry['description'],
      });
      stdout.writeln(
        '${entry['id']}: ${names['en']} (${taxon?['id'] ?? 'no taxon'})',
      );
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  } finally {
    client.close();
  }

  const encoder = JsonEncoder.withIndent('  ');
  // The localized file first: if it cannot be written the catalog is left
  // as it was, and a rerun does not stop on rows already added.
  await File(paths.localized).writeAsString('${encoder.convert(localized)}\n');
  await catalogFile.writeAsString(
    '${encoder.convert(nextCatalog(catalog, added))}\n',
  );
  stdout.writeln('Added ${added.length} rows. Now run:');
  stdout.writeln(
    '  dart run tool/generate_species_arb_keys.dart ${paths.localized}',
  );
  stdout.writeln('  flutter gen-l10n');
  stdout.writeln('  dart run tool/generate_species_lookups.dart');
  stdout.writeln('  dart run tool/generate_species_gbif_keys.dart');
}
