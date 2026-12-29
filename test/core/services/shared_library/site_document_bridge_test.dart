import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/opening_hours_codec.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/shared_library/shared_library_models.dart';
import 'package:submersion/core/services/shared_library/shared_library_store.dart';
import 'package:submersion/core/services/shared_library/site_document.dart';
import 'package:submersion/core/services/shared_library/site_document_bridge.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';
import 'package:submersion/features/marine_life/domain/entities/species.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';

import '../../../helpers/test_database.dart';

void main() {
  late SiteDocumentBridge bridge;

  setUp(() async {
    await setUpTestDatabase();
    bridge = SiteDocumentBridge();
    await DiverRepository().createDiver(
      Diver(
        id: 'd1',
        name: 'Ann',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  tearDown(tearDownTestDatabase);

  Map<String, FieldClock> allClocks() => {
    for (final f in SiteDocument.fieldNames)
      f: const FieldClock(hlc: Hlc(1, 0, 'm'), memberId: 'm'),
  };

  test('apply creates a library row with children resolved by name', () async {
    final doc = SiteDocument(
      id: 's1',
      fields: {
        'name': 'Blue Hole',
        'latitude': 1.5,
        'longitude': 2.5,
        'maxDepth': 30.0,
        'hazards': 'current',
        'entryMethod': 'shore',
        'siteTypes': ['Reef'],
        'tags': ['Reef Survey'],
        'species': [
          {'name': 'Grouper', 'scientificName': 'Epinephelus'},
        ],
        'features': [
          {
            'id': 'f1',
            'type': 'mooring',
            'name': 'M1',
            'latitude': 1.0,
            'longitude': 2.0,
            'bearingDeg': null,
            'depthMeters': 5.0,
            'notes': '',
          },
        ],
      },
      clocks: allClocks(),
    );
    await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');

    final site = (await SiteRepository().getSiteById('s1'))!;
    expect(site.sharedLibraryId, 'L');
    expect(site.diverId, isNull);
    expect(site.isShared, isFalse);
    expect(site.hazards, 'current');
    expect(site.maxDepth, 30.0);
    expect(site.location?.latitude, 1.5);
    expect(site.entryMethods.map((m) => m.name), ['shore']);
    expect(
      (await SiteClassificationRepository().getTypesForSite(
        's1',
      )).map((t) => t.name),
      ['Reef'],
    );
    expect(
      (await SiteClassificationRepository().getTagsForSite(
        's1',
      )).map((t) => t.name),
      ['Reef Survey'],
    );
    final features = await SiteFeatureRepository().getFeaturesForSite('s1');
    expect(features.single.id, 'f1');
    expect(features.single.depthMeters, 5.0);
    final species = await SpeciesRepository().getExpectedSpeciesForSite('s1');
    expect(species.single.speciesName, 'Grouper');
    final tag = (await TagRepository().getAllTags(diverId: 'd1')).single;
    expect(tag.diverId, 'd1', reason: 'vocabulary belongs to the diver');
    expect(
      tag.scopes,
      TagScope.everywhere,
      reason: 'a new tag can be reused on any kind of item (#4407)',
    );
  });

  test('apply reuses existing vocabulary case-insensitively', () async {
    final doc = SiteDocument(
      id: 's1',
      fields: {
        'name': 'A',
        'siteTypes': ['reef'],
      },
      clocks: allClocks(),
    );
    await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');
    final types = await SiteClassificationRepository().getTypesForSite('s1');
    expect(types.single.isBuiltIn, isTrue, reason: 'the built-in Reef');
  });

  group('expected animal groups (issue #5692)', () {
    Future<List<Species>> applySpecies(List<Map<String, Object?>> list) async {
      await bridge.apply(
        SiteDocument(
          id: 's1',
          fields: {'name': 'Salt Pier', 'species': list},
          clocks: allClocks(),
        ),
        libraryId: 'L',
        vocabularyDiverId: 'd1',
      );
      final repository = SpeciesRepository();
      return [
        for (final entry in await repository.getExpectedSpeciesForSite('s1'))
          (await repository.getSpeciesById(entry.speciesId))!,
      ];
    }

    test('a shared site keeps a custom group a group', () async {
      final repository = SpeciesRepository();
      await SiteRepository().createSite(
        const DiveSite(id: 's4', name: 'S', sharedLibraryId: 'L'),
      );
      final group = await repository.createSpecies(
        commonName: 'Slipper Lobster',
        category: SpeciesCategory.invertebrate,
        isGroup: true,
      );
      final species = await repository.createSpecies(
        commonName: 'Blue Dragon',
        category: SpeciesCategory.invertebrate,
      );
      for (final entry in [group, species]) {
        await repository.addExpectedSpecies(siteId: 's4', speciesId: entry.id);
      }

      final doc = await bridge.build(
        's4',
        const SharedSiteState(siteId: 's4', libraryId: 'L', clocks: {}),
      );
      final list = (doc.fields['species']! as List)
          .cast<Map<String, Object?>>();
      final byName = {for (final s in list) s['name']: s};
      expect(byName['Slipper Lobster']!['isGroup'], isTrue);
      // Absent on a species, so its document reads as it always has.
      expect(byName['Blue Dragon']!.containsKey('isGroup'), isFalse);

      // A member's device, which has neither.
      await tearDownTestDatabase();
      await setUpTestDatabase();
      final applied = await applySpecies(list);
      expect(
        {for (final s in applied) s.commonName: s.isGroup},
        {'Slipper Lobster': true, 'Blue Dragon': false},
      );
    });

    test('a shared species with a scientific name skips a group '
        'namesake', () async {
      final group = await SpeciesRepository().createSpecies(
        commonName: 'Dolphin',
        category: SpeciesCategory.mammal,
        isGroup: true,
      );

      final applied = await applySpecies([
        {'name': 'Dolphin', 'scientificName': 'Coryphaena hippurus'},
      ]);

      expect(applied.single.id, isNot(group.id));
      expect(applied.single.scientificName, 'Coryphaena hippurus');
    });
  });

  test('apply with a field subset leaves other columns alone', () async {
    await SiteRepository().createSite(
      const DiveSite(
        id: 's2',
        name: 'Old',
        notes: 'keep',
        sharedLibraryId: 'L',
      ),
    );
    const doc = SiteDocument(
      id: 's2',
      fields: {'name': 'New', 'notes': 'drop'},
    );
    await bridge.apply(
      doc,
      libraryId: 'L',
      vocabularyDiverId: 'd1',
      fields: {'name'},
    );
    final site = (await SiteRepository().getSiteById('s2'))!;
    expect(site.name, 'New');
    expect(site.notes, 'keep');
  });

  test('apply replaces the feature list as a unit', () async {
    final first = SiteDocument(
      id: 's3',
      fields: {
        'name': 'S',
        'features': [
          {'id': 'f1', 'type': 'mooring', 'latitude': 1.0, 'longitude': 2.0},
          {'id': 'f2', 'type': 'wreck', 'latitude': 1.1, 'longitude': 2.1},
        ],
      },
      clocks: allClocks(),
    );
    await bridge.apply(first, libraryId: 'L', vocabularyDiverId: 'd1');
    final second = first.copyWith(
      fields: {
        ...first.fields,
        'features': [
          {
            'id': 'f2',
            'type': 'wreck',
            'name': 'Bow',
            'latitude': 1.1,
            'longitude': 2.1,
          },
        ],
      },
    );
    await bridge.apply(second, libraryId: 'L', vocabularyDiverId: 'd1');
    final features = await SiteFeatureRepository().getFeaturesForSite('s3');
    expect(features.map((f) => f.id), ['f2']);
    expect(features.single.name, 'Bow');
  });

  test('build reads the row, children and clocks', () async {
    await SiteRepository().createSite(
      const DiveSite(id: 's4', name: 'S', hazards: 'h', sharedLibraryId: 'L'),
    );
    await SiteFeatureRepository().addFeature(
      siteId: 's4',
      typeName: 'mooring',
      latitude: 3.0,
      longitude: 4.0,
      depthMeters: 12.0,
    );
    const state = SharedSiteState(
      siteId: 's4',
      libraryId: 'L',
      clocks: {'name': FieldClock(hlc: Hlc(2, 0, 'm'), memberId: 'm')},
    );
    final doc = await bridge.build('s4', state);
    expect(doc.id, 's4');
    expect(doc.fields['name'], 'S');
    expect(doc.fields['hazards'], 'h');
    expect(doc.fields['siteTypes'], isEmpty);
    expect((doc.fields['features'] as List).single['depthMeters'], 12.0);
    expect(doc.clocks['name']?.memberId, 'm');
    expect(doc.deleted, isFalse);
    expect(doc.fields.keys, containsAll(SiteDocument.fieldNames));
  });

  test('fieldValue encodes enums and location in document form', () {
    const site = DiveSite(id: 'x', name: 'n', location: GeoPoint(5.5, 6.5));
    expect(SiteDocumentBridge.fieldValue(site, 'latitude'), 5.5);
    expect(SiteDocumentBridge.fieldValue(site, 'longitude'), 6.5);
    expect(SiteDocumentBridge.fieldValue(site, 'difficulty'), isNull);
  });

  test(
    'a site with several methods round-trips through a document (#2054)',
    () async {
      const site = DiveSite(
        id: 'x',
        name: 'n',
        entryMethods: [EntryMethod.shore, EntryMethod.boat],
        exitMethods: [EntryMethod.ladder, EntryMethod.platform],
      );
      expect(SiteDocumentBridge.fieldValue(site, 'entryMethod'), 'shore,boat');
      expect(
        SiteDocumentBridge.fieldValue(site, 'exitMethod'),
        'ladder,platform',
      );

      const doc = SiteDocument(
        id: 's9',
        fields: {
          'name': 'Two Ways',
          'entryMethod': 'shore,boat',
          'exitMethod': 'ladder,platform',
        },
      );
      await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');
      final applied = await SiteRepository().getSiteById('s9');
      expect(applied!.entryMethods, [EntryMethod.shore, EntryMethod.boat]);
      expect(applied.exitMethods, [EntryMethod.ladder, EntryMethod.platform]);
    },
  );

  test('apply does not mark the site pending for personal sync', () async {
    const doc = SiteDocument(id: 's5', fields: {'name': 'N'});
    await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');
    final pending = await DatabaseService.instance.database
        .customSelect("SELECT 1 FROM sync_records WHERE id = 'diveSites_s5'")
        .get();
    expect(pending, isEmpty);
  });

  test('a library site keeps its own notes and rating', () async {
    await SiteRepository().createSite(
      const DiveSite(
        id: 'p1',
        name: 'A',
        notes: 'mine',
        rating: 4,
        sharedLibraryId: 'L',
      ),
    );
    final doc = await bridge.build(
      'p1',
      const SharedSiteState(siteId: 'p1', libraryId: 'L'),
    );
    expect(doc.fields.containsKey('notes'), isFalse);
    expect(doc.fields.containsKey('rating'), isFalse);
    await bridge.apply(
      doc.copyWith(fields: {...doc.fields, 'name': 'B'}),
      libraryId: 'L',
      vocabularyDiverId: 'd1',
      fields: {'name'},
    );
    final site = (await SiteRepository().getSiteById('p1'))!;
    expect(site.name, 'B');
    expect(site.notes, 'mine');
    expect(site.rating, 4);
  });

  test('a library site keeps its cover on this device (issue #2023)', () async {
    await SiteRepository().createSite(
      const DiveSite(id: 'c1', name: 'A', sharedLibraryId: 'L'),
    );
    await DatabaseService.instance.database.customUpdate(
      "UPDATE dive_sites SET cover_media_id = 'photo-1' WHERE id = 'c1'",
    );
    final doc = await bridge.build(
      'c1',
      const SharedSiteState(siteId: 'c1', libraryId: 'L'),
    );
    expect(doc.fields.containsKey('coverMediaId'), isFalse);
    expect(doc.fields.values, isNot(contains('photo-1')));

    // A whole inbound document, every field, leaves the cover alone.
    await bridge.apply(
      doc.copyWith(fields: {...doc.fields, 'name': 'B'}),
      libraryId: 'L',
      vocabularyDiverId: 'd1',
    );
    final site = (await SiteRepository().getSiteById('c1'))!;
    expect(site.name, 'B');
    expect(site.coverMediaId, 'photo-1');
  });

  group('country code (issue #4426)', () {
    Future<String?> applyAndRead(Map<String, Object?> fields) async {
      await bridge.apply(
        SiteDocument(id: 'cc', fields: {'name': 'Reef', ...fields}),
        libraryId: 'L',
        vocabularyDiverId: 'd1',
      );
      return (await SiteRepository().getSiteById('cc'))!.countryCode;
    }

    test('documents carry the code beside the country', () {
      expect(SiteDocument.fieldNames, contains('countryCode'));
      const site = DiveSite(
        id: 's',
        name: 'n',
        country: 'Korea',
        countryCode: 'KR',
      );
      expect(SiteDocumentBridge.fieldValue(site, 'countryCode'), 'KR');
    });

    test('a code the text cannot be read as comes along', () async {
      expect(
        await applyAndRead({'country': 'Korea', 'countryCode': 'KR'}),
        'KR',
      );
    });

    test('a code naming another country than the text is re-read', () async {
      // An older build changed the country and passed the old code through.
      expect(
        await applyAndRead({'country': 'Spain', 'countryCode': 'FR'}),
        'ES',
      );
    });

    test('a code with no country text is not kept', () async {
      // An older build cleared the country and passed the old code through.
      expect(
        await applyAndRead({'country': null, 'countryCode': 'KR'}),
        isNull,
      );
    });

    test('a document without a code reads its country text', () async {
      expect(await applyAndRead({'country': 'Mexico'}), 'MX');
    });
  });

  group('bearing to shore (issue #5686)', () {
    test('a site reads it into its document', () {
      const site = DiveSite(id: 's1', name: 'Octopus', shoreBearingDeg: 275);
      expect(SiteDocumentBridge.fieldValue(site, 'shoreBearingDeg'), 275);
      expect(
        SiteDocumentBridge.fieldValue(
          const DiveSite(id: 's2', name: 'Reef'),
          'shoreBearingDeg',
        ),
        isNull,
      );
    });

    test('a document writes it into the library row', () async {
      final doc = SiteDocument(
        id: 's9',
        fields: {'name': 'Octopus Hole', 'shoreBearingDeg': 275},
        clocks: allClocks(),
      );
      await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');

      expect((await SiteRepository().getSiteById('s9'))!.shoreBearingDeg, 275);
    });

    test('a value off the compass from another member is wrapped', () async {
      final doc = SiteDocument(
        id: 's9',
        fields: {'name': 'Octopus Hole', 'shoreBearingDeg': 725},
        clocks: allClocks(),
      );
      await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');

      expect((await SiteRepository().getSiteById('s9'))!.shoreBearingDeg, 5);
    });
  });

  group('contact details and opening hours (issue #5073)', () {
    final hours = OpeningHours(alwaysOpen: true, note: 'Gate code 1234');

    test('a site reads them into its document', () {
      final site = DiveSite(
        id: 's1',
        name: 'Stoney Cove',
        address: 'LE9 4DW',
        phone: '123',
        email: 'a@b.co',
        website: 'b.co',
        openingHours: hours,
      );
      expect(SiteDocumentBridge.fieldValue(site, 'address'), 'LE9 4DW');
      expect(SiteDocumentBridge.fieldValue(site, 'phone'), '123');
      expect(SiteDocumentBridge.fieldValue(site, 'email'), 'a@b.co');
      expect(SiteDocumentBridge.fieldValue(site, 'website'), 'b.co');
      expect(
        SiteDocumentBridge.fieldValue(site, 'openingHours'),
        encodeOpeningHours(hours),
      );
    });

    test('a document writes them into the library row', () async {
      final doc = SiteDocument(
        id: 's9',
        fields: {
          'name': 'Stoney Cove',
          'address': 'LE9 4DW',
          'phone': '123',
          'email': 'a@b.co',
          'website': 'b.co',
          'openingHours': encodeOpeningHours(hours),
        },
        clocks: allClocks(),
      );
      await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');

      final site = (await SiteRepository().getSiteById('s9'))!;
      expect(site.address, 'LE9 4DW');
      expect(site.phone, '123');
      expect(site.email, 'a@b.co');
      expect(site.website, 'b.co');
      expect(site.openingHours, hours);
    });
  });

  group('dive types here (issue #2026)', () {
    test('a site reads its own list into its document', () {
      const own = DiveSite(id: 's1', name: 'Dos Ojos', diveTypeIds: ['cave']);
      expect(SiteDocumentBridge.fieldValue(own, 'diveTypeIds'), '["cave"]');
      const follows = DiveSite(id: 's2', name: 'Reef');
      expect(SiteDocumentBridge.fieldValue(follows, 'diveTypeIds'), isNull);
    });

    test('a document writes the list into the library row', () async {
      final doc = SiteDocument(
        id: 's9',
        fields: {'name': 'Dos Ojos', 'diveTypeIds': '["cave","cavern"]'},
        clocks: allClocks(),
      );
      await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');
      final site = (await SiteRepository().getSiteById('s9'))!;
      expect(site.diveTypeIds, ['cave', 'cavern']);
    });

    test('a malformed list from another member is stored as none', () async {
      final doc = SiteDocument(
        id: 's9',
        fields: {'name': 'Dos Ojos', 'diveTypeIds': 'oops'},
        clocks: allClocks(),
      );
      await bridge.apply(doc, libraryId: 'L', vocabularyDiverId: 'd1');
      final site = (await SiteRepository().getSiteById('s9'))!;
      expect(site.diveTypeIds, isNull);
    });
  });
}
