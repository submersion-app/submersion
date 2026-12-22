import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_equipment_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';

DivingLogLogbook logbook(
  Map<int, DivingLogRawEquipment> equipment, {
  List<DivingLogRawDive> dives = const [],
  bool isDiveMate = false,
}) => DivingLogLogbook(
  dives: dives,
  capabilities: const DivingLogCapabilities(tables: {}, columns: {}),
  equipmentById: equipment,
  isDiveMate: isDiveMate,
);

void main() {
  group('DivingLogEquipmentMapper', () {
    test('reads the type from the item name', () {
      final book = logbook({
        3: const DivingLogRawEquipment(
          id: 3,
          object: 'Go Sport Fins',
          manufacturer: 'ScubaPro',
          serial: 'SN1',
          weightKg: 1.4968,
        ),
      });
      final item = DivingLogEquipmentMapper.entities(book).values.single;
      expect(item['name'], 'Go Sport Fins');
      expect(item['brand'], 'ScubaPro');
      expect(item['serialNumber'], 'SN1');
      // Weight rides as a curated attribute, not a top-level key: the
      // importer has no weight field and would drop it.
      final attrs = item['attributes'] as List;
      expect((attrs.single as Map)['valueNum'], closeTo(1.4968, 1e-9));
      expect(item['type'], 'fins');
    });

    group('DiveMate rows (#3110)', () {
      test('a row with only Name imports, named from it', () {
        final book = logbook({
          1: const DivingLogRawEquipment(id: 1, name: 'Main regulator'),
        });
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['name'], 'Main regulator');
        expect(item.containsKey('model'), isFalse);
      });

      test('the category types an item its name does not', () {
        final book = logbook({
          1: const DivingLogRawEquipment(
            id: 1,
            name: 'Left',
            object: 'Apeks MTX-R',
            category: 'Regulator',
          ),
        });
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['name'], 'Left');
        expect(item['model'], 'Apeks MTX-R');
        expect(item['type'], 'regulator');
      });

      test('shorts in a DiveMate suit category are shorts (#5548)', () {
        final book = logbook({
          1: const DivingLogRawEquipment(
            id: 1,
            name: 'Neo Shorts 1.5mm',
            category: 'Anzug',
          ),
        });
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], 'shorts');
        expect(item['thickness'], '1.5mm');
      });

      test('a category outside the German list is read as a name', () {
        final book = logbook({
          1: const DivingLogRawEquipment(
            id: 1,
            name: 'Black',
            category: 'Hood',
          ),
        });
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], 'hood');
      });

      test('a set is not gear; a dive using it gets its members', () {
        const dive = DivingLogRawDive(id: 1, equipmentIds: [10, 3]);
        final book = logbook(
          {
            3: const DivingLogRawEquipment(id: 3, name: 'Fins'),
            4: const DivingLogRawEquipment(id: 4, name: 'Mask'),
            10: const DivingLogRawEquipment(
              id: 10,
              name: 'Basic set',
              setMemberIds: [3, 4],
            ),
          },
          dives: [dive],
        );
        final names = DivingLogEquipmentMapper.entities(
          book,
        ).values.map((e) => e['name']);
        expect(names, unorderedEquals(['Fins', 'Mask']));
        expect(DivingLogEquipmentMapper.refsFor(book, dive), [
          'divinglog_gear_3',
          'divinglog_gear_4',
        ]);
        expect(DivingLogEquipmentMapper.unresolvedCount(book, dive), 0);
      });

      test('a set also becomes an equipment set of its members (#5944)', () {
        final book = logbook({
          3: const DivingLogRawEquipment(id: 3, name: 'Fins'),
          4: const DivingLogRawEquipment(id: 4, name: 'Mask'),
          10: const DivingLogRawEquipment(
            id: 10,
            name: 'Basic set',
            setMemberIds: [3, 4],
            comments: 'for the lake',
          ),
        });
        final set = DivingLogEquipmentMapper.sets(book).single;
        expect(set['name'], 'Basic set');
        expect(set['uddfId'], 'divinglog_set_10');
        expect(set['equipmentRefs'], ['divinglog_gear_3', 'divinglog_gear_4']);
        expect(set['description'], 'for the lake');
        expect(set.containsKey('includedSetRefs'), isFalse);
      });

      test('a set inside a set is included, not flattened', () {
        final book = logbook({
          3: const DivingLogRawEquipment(id: 3, name: 'Fins'),
          10: const DivingLogRawEquipment(
            id: 10,
            name: 'Basic set',
            setMemberIds: [3],
          ),
          11: const DivingLogRawEquipment(
            id: 11,
            name: 'Full set',
            setMemberIds: [10, 99],
          ),
        });
        final full = DivingLogEquipmentMapper.sets(
          book,
        ).singleWhere((s) => s['name'] == 'Full set');
        // 99 names no row, so the set keeps only what resolves.
        expect(full['equipmentRefs'], isEmpty);
        expect(full['includedSetRefs'], ['divinglog_set_10']);
      });

      test('a member DiveMate lists twice is in the set once', () {
        // A set row's Info can repeat an id; two links of one item to one
        // set break the importer's unique (set, item) key.
        final book = logbook({
          3: const DivingLogRawEquipment(id: 3, name: 'Fins'),
          4: const DivingLogRawEquipment(id: 4, name: 'Mask'),
          10: const DivingLogRawEquipment(
            id: 10,
            name: 'Basic set',
            setMemberIds: [3, 4, 3],
          ),
        });
        expect(DivingLogEquipmentMapper.sets(book).single['equipmentRefs'], [
          'divinglog_gear_3',
          'divinglog_gear_4',
        ]);
      });

      test('a nested set DiveMate lists twice is included once', () {
        final book = logbook({
          3: const DivingLogRawEquipment(id: 3, name: 'Fins'),
          10: const DivingLogRawEquipment(
            id: 10,
            name: 'Basic set',
            setMemberIds: [3],
          ),
          11: const DivingLogRawEquipment(
            id: 11,
            name: 'Full set',
            setMemberIds: [10, 10],
          ),
        });
        final full = DivingLogEquipmentMapper.sets(
          book,
        ).singleWhere((s) => s['name'] == 'Full set');
        expect(full['includedSetRefs'], ['divinglog_set_10']);
      });

      test('a nameless set is left out', () {
        final book = logbook({
          10: const DivingLogRawEquipment(id: 10, setMemberIds: [3]),
        });
        expect(DivingLogEquipmentMapper.sets(book), isEmpty);
      });
    });

    test('falls back to other when the name says nothing', () {
      final book = logbook({
        1: const DivingLogRawEquipment(id: 1, object: 'Teric'),
      });
      expect(
        DivingLogEquipmentMapper.entities(book).values.single['type'],
        'other',
      );
    });

    test('keeps the O2 service date in the item notes', () {
      final book = logbook({
        5: DivingLogRawEquipment(
          id: 5,
          object: 'S620Ti Regulator',
          o2ServiceDate: DateTime.utc(2024, 3, 17),
          comments: 'annual service due',
        ),
      });
      final item = DivingLogEquipmentMapper.entities(book).values.single;
      expect(item['notes'], contains('2024-03-17'));
      expect(item['notes'], contains('annual service due'));
    });

    test('carries weight as the curated dry weight attribute', () {
      // EquipmentItem has no weight field: the importer reads only the
      // direct fields plus `attributes`, so a top-level `weight` key is
      // dropped on the way in.
      final book = logbook({
        4: const DivingLogRawEquipment(
          id: 4,
          object: 'SeaHawk 2 w/BPI',
          weightKg: 3.6287,
        ),
      });
      final item = DivingLogEquipmentMapper.entities(book).values.single;
      final attrs = item['attributes'] as List;
      final weight = attrs.singleWhere(
        (a) => (a as Map)['key'] == EquipmentAttrKeys.dryWeightKg,
      );
      expect((weight as Map)['valueNum'], closeTo(3.6287, 1e-9));
    });

    test(
      'omits a zero weight rather than claiming the item weighs nothing',
      () {
        // 6 of the 31 items in the reference logbook carry Weight 0, which
        // means not recorded. Emitting it would feed a real zero to the
        // buoyancy maths.
        final book = logbook({
          1: const DivingLogRawEquipment(id: 1, object: 'Teric', weightKg: 0),
        });
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item.containsKey('attributes'), isFalse);
      },
    );

    test('omits a zero price rather than importing the item as free', () {
      // 3 of the 31 items in the reference logbook carry Price 0, which in
      // this format means not recorded.
      final book = logbook({
        2: const DivingLogRawEquipment(id: 2, object: 'MK25', price: 0),
      });
      final item = DivingLogEquipmentMapper.entities(book).values.single;
      expect(item.containsKey('purchasePrice'), isFalse);
    });

    test('marks an inactive item retired the way the importer reads it', () {
      // The importer reads `status` and `isActive`; `isRetired` reaches
      // nothing, so an inactive item would import as active.
      final book = logbook({
        7: const DivingLogRawEquipment(
          id: 7,
          object: 'Wet Suit (5mm full body)',
          inactive: true,
        ),
      });
      final item = DivingLogEquipmentMapper.entities(book).values.single;
      expect(item['status'], EquipmentStatus.retired.name);
      expect(item['isActive'], isFalse);
    });

    group('the gear a dive names as its computer (#2299)', () {
      // The dive's Computer column registers a dive computer, and a
      // registered computer mints its own gear twin unless it finds active
      // computer gear with the same identity. Typed `other` with no model,
      // this row is invisible to that search, so the logbook ends up with
      // the computer twice.
      test('is typed computer, with the brand stripped from its model', () {
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              object: 'Shearwater Teric',
              manufacturer: 'Shearwater',
              serial: 'T123',
            ),
          },
          dives: [const DivingLogRawDive(id: 1, computer: 'Shearwater Teric')],
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.computer.name);
        expect(item['name'], 'Shearwater Teric');
        expect(item['brand'], 'Shearwater');
        expect(item['model'], 'Teric');
        expect(item['serialNumber'], 'T123');
      });

      test('matches a Computer value that adds the manufacturer', () {
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              object: 'Teric',
              manufacturer: 'Shearwater',
            ),
          },
          dives: [const DivingLogRawDive(id: 1, computer: 'shearwater  TERIC')],
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.computer.name);
        expect(item['model'], 'Teric');
      });

      test('matches a Computer value that names only the model', () {
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              object: 'Teric',
              manufacturer: 'Shearwater',
            ),
          },
          dives: [const DivingLogRawDive(id: 1, computer: 'Teric')],
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.computer.name);
      });

      test('leaves gear no dive names as its computer untouched', () {
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              object: 'Teric',
              manufacturer: 'Shearwater',
            ),
          },
          dives: [const DivingLogRawDive(id: 1, computer: 'Perdix')],
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.other.name);
        expect(item.containsKey('model'), isFalse);
      });

      test('wins over a type the name alone would suggest', () {
        // "Console" reads as an instrument, but the logbook itself says this
        // row is the computer the dive was logged on, which is the stronger
        // evidence.
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              object: 'G2 Console',
              manufacturer: 'Scubapro',
            ),
          },
          dives: [
            const DivingLogRawDive(id: 1, computer: 'Scubapro G2 Console'),
          ],
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.computer.name);
      });

      test(
        'matches a DiveMate Computer value by its model, not its serial',
        () {
          // DiveMate writes the serial after the model, and the import
          // registers the computer under the model alone (#5943). Matched on
          // the whole text, this row would get no model and the registered
          // computer would mint a second gear item for the same device.
          final book = logbook(
            {
              1: const DivingLogRawEquipment(
                id: 1,
                object: 'Perdix AI',
                manufacturer: 'Shearwater',
              ),
            },
            dives: [
              const DivingLogRawDive(
                id: 1,
                computer: 'Shearwater Perdix AI 1A2B3C4D',
              ),
            ],
            isDiveMate: true,
          );
          final item = DivingLogEquipmentMapper.entities(book).values.single;
          expect(item['type'], EquipmentType.computer.name);
          expect(item['model'], 'Perdix AI');
        },
      );

      test('splits the serial off a DiveMate computer row named with it', () {
        // A row named like the computer text, serial included, is matched by
        // its model as the dive registers it, so the computer's gear twin
        // adopts it instead of minting a second item.
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              name: 'My Perdix',
              object: 'Perdix AI 1A2B3C4D',
              manufacturer: 'Shearwater',
            ),
          },
          dives: [
            const DivingLogRawDive(
              id: 1,
              computer: 'Shearwater Perdix AI 1A2B3C4D',
            ),
          ],
          isDiveMate: true,
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.computer.name);
        expect(item['model'], 'Perdix AI');
        expect(item['serialNumber'], '1A2B3C4D');
      });

      test('keeps a DiveMate computer row its own serial', () {
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              name: 'My Perdix',
              object: 'Perdix AI 1A2B3C4D',
              manufacturer: 'Shearwater',
              serial: 'SN-1',
            ),
          },
          dives: [
            const DivingLogRawDive(
              id: 1,
              computer: 'Shearwater Perdix AI 1A2B3C4D',
            ),
          ],
          isDiveMate: true,
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['model'], 'Perdix AI');
        expect(item['serialNumber'], 'SN-1');
      });

      test('leaves a serial-like word in other DiveMate gear alone', () {
        final book = logbook({
          1: const DivingLogRawEquipment(
            id: 1,
            name: 'Left',
            object: 'Apeks MTX-R 200300',
            category: 'Regulator',
          ),
        }, isDiveMate: true);
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['model'], 'Apeks MTX-R 200300');
        expect(item.containsKey('serialNumber'), isFalse);
      });

      test('keeps a Diving Log Computer value whole', () {
        // Only DiveMate appends a serial; a Diving Log model can end in a
        // hex-looking word of its own.
        final book = logbook(
          {
            1: const DivingLogRawEquipment(
              id: 1,
              object: 'Perdix AI',
              manufacturer: 'Shearwater',
            ),
          },
          dives: [
            const DivingLogRawDive(
              id: 1,
              computer: 'Shearwater Perdix AI 1A2B3C4D',
            ),
          ],
        );
        final item = DivingLogEquipmentMapper.entities(book).values.single;
        expect(item['type'], EquipmentType.other.name);
      });
    });

    test('emits no ref for a row that produces no entity', () {
      // A blank Object is skipped by entities(), so a ref to it would
      // dangle: the importer silently drops it and nothing counts the loss.
      final book = logbook(
        {
          3: const DivingLogRawEquipment(id: 3, object: 'Go Sport Fins'),
          8: const DivingLogRawEquipment(id: 8, object: '   '),
        },
        dives: [
          const DivingLogRawDive(id: 1, equipmentIds: [3, 8]),
        ],
      );
      expect(DivingLogEquipmentMapper.refsFor(book, book.dives.single), [
        'divinglog_gear_3',
      ]);
    });

    test('skips an item with no name', () {
      final book = logbook({1: const DivingLogRawEquipment(id: 1)});
      expect(DivingLogEquipmentMapper.entities(book), isEmpty);
    });

    test('resolves a dive UsedEquip list to refs, skipping unknown ids', () {
      final book = logbook(
        {
          3: const DivingLogRawEquipment(id: 3, object: 'Go Sport Fins'),
          7: const DivingLogRawEquipment(id: 7, object: 'Booties'),
        },
        dives: [
          const DivingLogRawDive(id: 1, equipmentIds: [3, 99, 7]),
        ],
      );
      expect(DivingLogEquipmentMapper.refsFor(book, book.dives.single), [
        'divinglog_gear_3',
        'divinglog_gear_7',
      ]);
    });
  });
}
