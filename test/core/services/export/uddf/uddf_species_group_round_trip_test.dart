import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/export/export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_dives_extras.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_import_parsers.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_import/data/services/uddf_entity_importer.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_sightings_hydration.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_roles/data/repositories/dive_role_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/data/services/species_catalogue_restorer.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:xml/xml.dart';

import '../../../../helpers/test_database.dart';
import 'uddf_observations_round_trip_test.dart'
    show buildRepositories, createTestDiver;

/// Issue #5692: a group ("Lobster") a diver made has to come back from a
/// UDDF file as a group, or its sightings would count as a species.
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  /// Exports one dive with a sighting of [make]'s entry, as the dive list
  /// does.
  Future<String> exportSightingOf(
    Future<Species> Function(SpeciesRepository species) make,
  ) async {
    final diverId = await createTestDiver();
    final species = SpeciesRepository();
    final entry = await make(species);
    final dives = DiveRepository();
    await dives.createDive(
      domain.Dive(id: 'd1', dateTime: DateTime(2026, 3, 1, 9)),
    );
    await species.addSighting(diveId: 'd1', speciesId: entry.id);
    const options = UddfExportOptions();
    return UddfExportService().generateDivesUddfContent(
      await hydrateMarineSightings(
        await dives.getDivesByIds(['d1']),
        repository: species,
      ),
      extras: await resolveDivesExtras(
        BuddyRepository(),
        EquipmentComponentRepository(),
        DiveRoleRepository(),
        diverId,
        ['d1'],
        options,
        species: species,
      ),
      options: options,
    );
  }

  test('a custom group survives export and import', () async {
    final xml = await exportSightingOf(
      (species) => species.createSpecies(
        commonName: 'Slipper Lobster',
        category: SpeciesCategory.invertebrate,
        isGroup: true,
      ),
    );
    final spec = XmlDocument.parse(xml).findAllElements('spec').single;
    expect(spec.getElement('isgroup')?.innerText, 'true');
    expect(spec.getElement('scientificname'), isNull);

    await tearDownTestDatabase();
    await setUpTestDatabase();
    final diverId = await createTestDiver();
    final parsed = await ExportService().importAllDataFromUddf(xml);
    await UddfEntityImporter().import(
      data: parsed,
      selections: UddfImportSelections.selectAll(parsed),
      repositories: buildRepositories(),
      diverId: diverId,
    );

    final dive = (await DiveRepository().getAllDives()).single;
    final repository = SpeciesRepository();
    final sighting = (await repository.getSightingsForDive(dive.id)).single;
    final restored = (await repository.getSpeciesById(sighting.speciesId))!;
    expect(restored.commonName, 'Slipper Lobster');
    expect(restored.isGroup, isTrue);
    expect(restored.category, SpeciesCategory.invertebrate);
  });

  test('a species writes isgroup false', () async {
    final xml = await exportSightingOf(
      (species) => species.createSpecies(
        commonName: 'Blue Dragon',
        category: SpeciesCategory.invertebrate,
      ),
    );
    final spec = XmlDocument.parse(xml).findAllElements('spec').single;
    expect(spec.getElement('isgroup')?.innerText, 'false');
    expect(UddfImportParsers.parseSpecies(spec)['isGroup'], isFalse);
  });

  test('a file without isgroup leaves the flag unset', () {
    final spec = XmlDocument.parse(
      '<spec id="s1"><commonname>Turtle</commonname></spec>',
    ).rootElement;
    expect(
      UddfImportParsers.parseSpecies(spec).containsKey('isGroup'),
      isFalse,
    );
  });

  test('a backed-up group nobody has seen is restored as a group', () async {
    await restoreSpeciesCatalogue([
      {
        'commonName': 'Slipper Lobster',
        'category': SpeciesCategory.invertebrate,
        'isGroup': true,
      },
    ], SpeciesRepository());

    final restored = await SpeciesRepository().findSpeciesByCommonName(
      'Slipper Lobster',
    );
    expect(restored.single.isGroup, isTrue);
  });
}
