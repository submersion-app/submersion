import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_move_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_location_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_tag_repository.dart';
import 'package:submersion/features/equipment/data/repositories/service_schedule_repository.dart';
import 'package:submersion/features/equipment/data/services/equipment_clone_service.dart';
import 'package:submersion/features/equipment/data/services/gear_item_edit_save_service.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_location.dart';
import 'package:submersion/features/equipment/domain/entities/service_schedule.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_location_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_header_editor.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_new_sitting.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_service_sitting.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_clone_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_location_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_tag_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_location_picker_sheet.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart' as domain;
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_creating.dart';

import '../../../../helpers/mock_providers.dart' show Override;
import '../../../../helpers/test_database.dart';

/// A clone service whose extras fail at [failing].
class _FailingClone extends EquipmentCloneService {
  _FailingClone(this.failing);

  final Set<CloneExtrasStep> failing;

  @override
  Future<Set<CloneExtrasStep>> copyExtras({
    required String sourceId,
    required String cloneId,
    required EquipmentType cloneType,
    required String? diverId,
  }) async => failing;
}

/// A clone service that keeps the diver each copy of extras was made for.
class _RecordingClone extends EquipmentCloneService {
  final diverIds = <String?>[];
  final copies = <(String, String, EquipmentType)>[];

  @override
  Future<Set<CloneExtrasStep>> copyExtras({
    required String sourceId,
    required String cloneId,
    required EquipmentType cloneType,
    required String? diverId,
  }) async {
    diverIds.add(diverId);
    copies.add((sourceId, cloneId, cloneType));
    return const {};
  }
}

/// A new gear item's sitting (issue #4527, phase 3, plan 11): its seed, the
/// device lists' and Add part's seeds, and a clone's copy.
void main() {
  late AppDatabase db;
  late EquipmentRepository equipment;
  late ProviderContainer container;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    equipment = EquipmentRepository();
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('d1'),
            name: Value('D'),
            createdAt: Value(0),
            updatedAt: Value(0),
          ),
        );
    container = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
        defaultCurrencyProvider.overrideWithValue('EUR'),
      ],
    );
    addTearDown(container.dispose);
  });
  tearDown(tearDownTestDatabase);

  Future<EquipmentItem> seed() => newGearItemSeed(container.read, id: 'n1');

  test(
    'a seed is a regulator, active, in the default currency, no dot',
    () async {
      final item = await seed();

      expect(item.id, 'n1');
      expect(item.diverId, 'd1');
      expect(item.type, EquipmentType.regulator);
      expect(item.status, EquipmentStatus.active);
      expect(item.purchaseCurrency, 'EUR');
      expect(EditSession(item, isNew: true).isDirty, isFalse);
    },
  );

  test('a type and a serial from the device lists are changes', () async {
    final session = EditSession(await seed(), isNew: true);
    addTearDown(session.dispose);

    await applyNewGearItemPrefill(
      session,
      request: NewGearItemRequest.fromQuery(const {
        'type': 'transmitter',
        'serial': ' 0042 ',
      }),
      cloneService: EquipmentCloneService(),
    );

    expect(session.working.type, EquipmentType.transmitter);
    expect(session.working.serialNumber, '0042');
    expect(session.changedCardIds, containsAll(['header', 'details']));
  });

  test('the address names a catalogue record and a status (issue #5301)', () {
    final request = NewGearItemRequest.fromQuery(const {
      'catalogue': ' lumo-quad ',
      'status': 'wanted',
    });
    expect(request.catalogueId, 'lumo-quad');
    expect(request.status, EquipmentStatus.wanted);
    expect(
      NewGearItemRequest.fromQuery(const {'status': 'bogus'}).status,
      isNull,
    );
  });

  test(
    'a catalogue record sets the type, and the status is a change',
    () async {
      final session = EditSession(await seed(), isNew: true);
      addTearDown(session.dispose);

      await applyNewGearItemPrefill(
        session,
        request: const NewGearItemRequest(
          catalogueId: 'lumo-quad',
          status: EquipmentStatus.wanted,
        ),
        record: const EquipmentCatalogueRecord(
          id: 'lumo-quad',
          manufacturer: 'Lumo',
          model: 'Quad',
          type: EquipmentType.light,
        ),
        cloneService: EquipmentCloneService(),
      );

      expect(session.working.type, EquipmentType.light);
      expect(session.working.status, EquipmentStatus.wanted);
      // Brand and model wait for the review: nothing unreviewed is set.
      expect(session.working.brand, isNull);
      expect(session.working.model, isNull);
    },
  );

  test("a part's host is a change, dropped at Save for a type it cannot "
      'hold', () async {
    final host = await equipment.createEquipment(
      const EquipmentItem(
        id: 'rb',
        diverId: 'd1',
        name: 'Rebreather',
        type: EquipmentType.rebreather,
      ),
    );
    final session = EditSession(await seed(), isNew: true);
    addTearDown(session.dispose);
    await applyNewGearItemPrefill(
      session,
      request: NewGearItemRequest(parentId: host.id),
      cloneService: EquipmentCloneService(),
    );
    expect(session.working.parentEquipmentId, host.id);

    expect(
      await gearParentToSave(
        equipment,
        type: EquipmentType.o2Cell,
        parentId: host.id,
        diverId: 'd1',
      ),
      host.id,
    );
    expect(
      await gearParentToSave(
        equipment,
        type: EquipmentType.regulator,
        parentId: host.id,
        diverId: 'd1',
      ),
      isNull,
    );
    expect(
      await gearParentToSave(
        equipment,
        type: EquipmentType.o2Cell,
        parentId: 'gone',
        diverId: 'd1',
      ),
      isNull,
    );
  });

  test('a clone is named as a copy, with no serial, and reads null when '
      'gone', () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
        serialNumber: 'T-1',
        notes: 'Blue',
      ),
    );

    final clone = await readGearClone(
      container.read,
      'src',
      copyName: (n) => '$n (copy)',
    );

    expect(clone?.copy.name, 'Steel 12 (copy)');
    expect(clone?.copy.serialNumber, isNull);
    expect(clone?.copy.notes, 'Blue');
    expect(
      await readGearClone(container.read, 'gone', copyName: (n) => n),
      isNull,
    );
  });

  Future<EditSession<EquipmentItem>> cloneSitting(
    EquipmentCloneService cloneService,
  ) async {
    final clone = await readGearClone(
      container.read,
      'src',
      copyName: (n) => '$n (copy)',
    );
    final session = EditSession(await seed(), isNew: true);
    addTearDown(session.dispose);
    await applyNewGearItemPrefill(
      session,
      clone: clone,
      cloneService: cloneService,
    );
    return session;
  }

  Future<EquipmentItem> create(EditSession<EquipmentItem> session) =>
      GearItemEditSaveService(equipment, GearPhotoRepository()).create(
        item: gearItemToSave(session.stored, session.applyTo(session.stored)),
        changedCardIds: session.changedCardIds,
        alsoWrite: heldWritesForCreate(session),
      );

  test("a clone of a tank keeps one clock of each kind, the clone's, "
      'without a baseline', () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
      ),
    );
    final schedules = ServiceScheduleRepository();
    final sourceKinds = {
      for (final c in await schedules.getSchedulesForEquipment('src'))
        c.serviceKindId,
    };
    expect(sourceKinds, isNotEmpty);

    final created = await create(await cloneSitting(EquipmentCloneService()));

    final clocks = await schedules.getSchedulesForEquipment(created.id);
    expect({for (final c in clocks) c.serviceKindId}, sourceKinds);
    expect(clocks, hasLength(sourceKinds.length));
    expect(clocks.every((c) => c.anchorDate == null), isTrue);
    expect(created.name, 'Steel 12 (copy)');
  });

  for (final kept in [false, true]) {
    test('a clone of gear not owned keeps its switch, $kept (#3326)', () async {
      await equipment.createEquipment(
        EquipmentItem(
          id: 'src',
          diverId: 'd1',
          name: 'Hydros',
          type: EquipmentType.bcd,
          status: EquipmentStatus.rental,
          isActive: kept,
        ),
      );

      final created = await create(await cloneSitting(EquipmentCloneService()));

      expect(
        (created.status, created.isActive),
        (EquipmentStatus.rental, kept),
      );
    });
  }

  test('a failed set membership leaves no item, clock, move or tag', () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
      ),
    );

    await expectLater(
      create(await cloneSitting(_FailingClone({CloneExtrasStep.sets}))),
      throwsStateError,
    );

    expect(await equipment.getEquipmentById('n1'), isNull);
    expect(
      await ServiceScheduleRepository().getSchedulesForEquipment('n1'),
      isEmpty,
    );
  });
  // The page tracks the prefill, so Save waits for it (issue #4527, plan
  // 11): the prefill must not wait on itself.
  test("a tracked clone prefill ends, with the source's own tags", () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
      ),
    );
    await db.customStatement(
      'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
      "applies_to_equipment) VALUES ('t1', 'd1', 'Travel', 0, 0, 1)",
    );
    await EquipmentTagRepository().replaceTags('src', const ['t1']);
    final clone = await readGearClone(
      container.read,
      'src',
      copyName: (n) => '$n (copy)',
    );
    final session = EditSession(await seed(), isNew: true);
    addTearDown(session.dispose);
    gearItemTagsList.load(session);

    session.track(
      applyNewGearItemPrefill(
        session,
        clone: clone,
        cloneService: EquipmentCloneService(),
      ),
    );
    await session.settled().timeout(const Duration(seconds: 2));

    expect([for (final t in gearItemTagsList.current(session)!) t.id], ['t1']);
  });
  test("a clone's place is its held move, shown on Location and written "
      'once', () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
      ),
    );
    final shop = await EquipmentLocationRepository().createLocation(
      diverId: 'd1',
      name: 'Shop',
      kind: EquipmentLocationKind.serviceShop,
    );
    final moves = EquipmentLocationMoveRepository();
    await moves.recordMoves(
      equipmentIds: const ['src'],
      locationId: shop.id,
      movedAt: DateTime(2026),
    );

    final session = await cloneSitting(EquipmentCloneService());

    expect(
      heldGearItemMove(session)?.pick,
      isA<PlacePick>().having((p) => p.location.id, 'place', shop.id),
    );
    final created = await create(session);
    expect(
      [for (final m in await moves.getMovesFor(created.id)) m.locationId],
      [shop.id],
    );
  });

  test("a clone's extras are copied for the diver it is created for, the "
      'seed having none', () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
      ),
    );
    final clone = await readGearClone(
      container.read,
      'src',
      copyName: (n) => '$n (copy)',
    );
    final recording = _RecordingClone();
    // The diver could not be read as the page opened; Save takes it.
    final session = EditSession(
      const EquipmentItem(id: 'n1', name: '', type: EquipmentType.regulator),
      isNew: true,
    );
    addTearDown(session.dispose);
    await applyNewGearItemPrefill(
      session,
      clone: clone,
      cloneService: recording,
    );

    await GearItemEditSaveService(equipment, GearPhotoRepository()).create(
      item: gearItemToSave(
        session.stored,
        session.applyTo(session.stored),
      ).copyWith(diverId: 'd1'),
      changedCardIds: session.changedCardIds,
      alsoWrite: heldWritesForCreate(session),
    );

    expect(recording.diverIds, ['d1']);
    expect(recording.copies, [('src', 'n1', EquipmentType.tank)]);
  });
  test('a clock added to a new item, of a kind Save attaches itself, is one '
      "clock with the diver's settings", () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'probe',
        diverId: 'd1',
        name: 'Probe',
        type: EquipmentType.regulator,
      ),
    );
    final schedules = ServiceScheduleRepository();
    final attached = await schedules.getSchedulesForEquipment('probe');
    expect(attached, isNotEmpty);
    final kind = attached.first.serviceKindId;
    final session = EditSession(await seed(), isNew: true);
    addTearDown(session.dispose);
    final at = DateTime(2026);
    gearItemClocksList
      ..loadNone(session)
      ..set(session, [
        ServiceSchedule(
          id: 'held',
          equipmentId: 'n1',
          serviceKindId: kind,
          intervalDays: 99,
          createdAt: at,
          updatedAt: at,
        ),
      ]);

    final created = await create(session);

    final ofKind = [
      for (final c in await schedules.getSchedulesForEquipment(created.id))
        if (c.serviceKindId == kind) c,
    ];
    expect(ofKind, hasLength(1));
    expect(ofKind.single.intervalDays, 99);
  });

  Future<void> addDiver(String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion(
          id: Value(id),
          name: Value(id),
          createdAt: const Value(0),
          updatedAt: const Value(0),
        ),
      );

  test('a clone saved carries the brand and model and the source\'s tags, '
      'and leaves the source as it was', () async {
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Steel 12',
        type: EquipmentType.tank,
        brand: 'Faber',
        model: 'FX',
        serialNumber: 'T-1',
      ),
    );
    await db.customStatement(
      'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
      "applies_to_equipment) VALUES ('t1', 'd1', 'Travel', 0, 0, 1)",
    );
    final tags = EquipmentTagRepository();
    await tags.replaceTags('src', const ['t1']);

    final session = await cloneSitting(EquipmentCloneService());
    expect(session.working.brand, 'Faber');
    expect(session.working.model, 'FX');
    final created = await create(session);

    expect(
      [for (final t in await tags.getTagsForEquipment(created.id)) t.id],
      ['t1'],
    );
    final source = (await equipment.getEquipmentById('src'))!;
    expect(source.name, 'Steel 12');
    expect(source.serialNumber, 'T-1');
    expect(
      [for (final t in await tags.getTagsForEquipment('src')) t.id],
      ['t1'],
    );
  });

  test('a clone of sold gear saves its sale, linked (issue #6254)', () async {
    await db.customStatement(
      'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
      "VALUES ('anna', 'd1', 'Anna Berg', 0, 0)",
    );
    final sold = DateTime(2025, 6, 1);
    await equipment.createEquipment(
      EquipmentItem(
        id: 'src',
        diverId: 'd1',
        name: 'Reg',
        type: EquipmentType.regulator,
        status: EquipmentStatus.sold,
        isActive: false,
        buyerBuddyId: 'anna',
        salePrice: 250,
        saleCurrency: 'EUR',
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'src',
            key: 'buyer',
            valueText: 'Anna Berg',
          ),
          EquipmentAttribute.curated(
            equipmentId: 'src',
            key: 'ownership_end_date',
            valueNum: sold.millisecondsSinceEpoch.toDouble(),
          ),
        ],
      ),
    );

    final session = await cloneSitting(_RecordingClone());
    expect(session.valueOf(gearBuyerField), (
      buddyId: 'anna',
      centerId: null,
      name: 'Anna Berg',
    ));
    final saved = await create(session);

    final read = (await equipment.getEquipmentById(saved.id))!;
    expect(read.isSold, isTrue);
    expect(read.ownershipEndDate, sold);
    expect(read.salePrice, 250);
    expect(read.saleCurrency, 'EUR');
    expect(read.buyerBuddyId, 'anna');
    expect(read.buyer, 'Anna Berg');
  });

  group('a clone of gear bought from someone (issue #5140)', () {
    Future<void> buddy(String id, String diverId, String name) =>
        db.customStatement(
          'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
          "VALUES ('$id', '$diverId', '$name', 0, 0)",
        );

    Future<void> boughtFrom(
      String buddyId,
      String name, {
      String diver = 'd1',
    }) => equipment.createEquipment(
      EquipmentItem(
        id: 'src',
        diverId: diver,
        name: 'Reg',
        type: EquipmentType.regulator,
        sellerBuddyId: buddyId,
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'src',
            key: 'retailer',
            valueText: name,
          ),
        ],
      ),
    );

    test('shows the seller and saves it, linked', () async {
      await buddy('anna', 'd1', 'Anna Berg');
      await boughtFrom('anna', 'Anna Berg');

      final session = await cloneSitting(_RecordingClone());

      expect(session.valueOf(gearSellerField), (
        buddyId: 'anna',
        centerId: null,
        name: 'Anna Berg',
      ));
      final saved = await create(session);
      final read = await equipment.getEquipmentById(saved.id);
      expect(read!.sellerBuddyId, 'anna');
      expect(read.retailer, 'Anna Berg');
    });

    test('a cloned seller can be cleared', () async {
      await buddy('anna', 'd1', 'Anna Berg');
      await boughtFrom('anna', 'Anna Berg');

      final session = await cloneSitting(_RecordingClone());
      session.set(gearSellerField, (buddyId: null, centerId: null, name: ''));

      final saved = await create(session);
      final read = await equipment.getEquipmentById(saved.id);
      expect(read!.sellerBuddyId, isNull);
      expect(read.retailer, isNull);
    });

    test('a clone keeps a link to the diver\'s own dive centre', () async {
      await db.customStatement(
        'INSERT INTO dive_centers (id, diver_id, name, created_at, updated_at) '
        "VALUES ('anchor', 'd1', 'Anchor Dive', 0, 0)",
      );
      await equipment.createEquipment(
        EquipmentItem(
          id: 'src',
          diverId: 'd1',
          name: 'Wing',
          type: EquipmentType.bcd,
          sellerDiveCenterId: 'anchor',
          attributes: [
            EquipmentAttribute.curated(
              equipmentId: 'src',
              key: 'retailer',
              valueText: 'Anchor Dive',
            ),
          ],
        ),
      );

      final clone = await readGearClone(
        container.read,
        'src',
        copyName: (n) => n,
      );

      expect(clone!.copy.sellerDiveCenterId, 'anchor');
      expect(clone.copy.retailer, 'Anchor Dive');
    });

    test(
      "a clone of shared gear keeps the name, not the owner's buddy",
      () async {
        await addDiver('owner');
        await buddy('theirs', 'owner', 'Their Friend');
        await boughtFrom('theirs', 'Their Friend', diver: 'owner');
        await EquipmentShareRepository().shareMany(
          equipmentIds: const ['src'],
          diverIds: const ['d1'],
          actingDiverId: 'owner',
        );

        final clone = await readGearClone(
          container.read,
          'src',
          copyName: (n) => n,
        );

        expect(clone!.copy.sellerBuddyId, isNull);
        expect(clone.copy.retailer, 'Their Friend');
      },
    );

    test("a clone of shared Sold gear keeps the buyer's name, not the owner's "
        'buddy (issue #6254)', () async {
      await addDiver('owner');
      await buddy('theirs', 'owner', 'Their Friend');
      await equipment.createEquipment(
        EquipmentItem(
          id: 'src',
          diverId: 'owner',
          name: 'Reg',
          type: EquipmentType.regulator,
          status: EquipmentStatus.sold,
          isActive: false,
          salePrice: 250,
          saleCurrency: 'EUR',
          buyerBuddyId: 'theirs',
          attributes: [
            EquipmentAttribute.curated(
              equipmentId: 'src',
              key: 'buyer',
              valueText: 'Their Friend',
            ),
          ],
        ),
      );
      await EquipmentShareRepository().shareMany(
        equipmentIds: const ['src'],
        diverIds: const ['d1'],
        actingDiverId: 'owner',
      );

      final clone = await readGearClone(
        container.read,
        'src',
        copyName: (n) => n,
      );

      expect(clone!.copy.buyerBuddyId, isNull);
      expect(clone.copy.buyer, 'Their Friend');
      expect(clone.copy.salePrice, 250);
    });

    test("one contact that is not the diver's leaves the other linked "
        '(issue #6254)', () async {
      await addDiver('owner');
      await buddy('anna', 'd1', 'Anna Berg');
      await buddy('theirs', 'owner', 'Their Friend');
      for (final (id, seller, buyer) in const [
        ('own-seller', 'anna', 'theirs'),
        ('own-buyer', 'theirs', 'anna'),
      ]) {
        await equipment.createEquipment(
          EquipmentItem(
            id: id,
            diverId: 'd1',
            name: 'Reg',
            type: EquipmentType.regulator,
            status: EquipmentStatus.sold,
            isActive: false,
            sellerBuddyId: seller,
            buyerBuddyId: buyer,
          ),
        );
      }

      final links = [
        for (final id in ['own-seller', 'own-buyer'])
          (await readGearClone(container.read, id, copyName: (n) => n))!.copy,
      ].map((c) => (c.sellerBuddyId, c.buyerBuddyId));
      expect(links, [('anna', null), (null, 'anna')]);
    });
  });

  test("another diver's gear is cloned only once it is shared, and then "
      "without the owner's tags or place", () async {
    await addDiver('owner');
    await equipment.createEquipment(
      const EquipmentItem(
        id: 'src',
        diverId: 'owner',
        name: 'Their reg',
        type: EquipmentType.regulator,
      ),
    );
    await db.customStatement(
      'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
      "applies_to_equipment) VALUES ('t-own', 'owner', 'Theirs', 0, 0, 1), "
      "('t-free', NULL, 'Anyone', 0, 0, 1)",
    );
    await EquipmentTagRepository().replaceTags('src', const [
      't-own',
      't-free',
    ]);
    final theirPlace = await EquipmentLocationRepository().createLocation(
      diverId: 'owner',
      name: 'Their garage',
      kind: EquipmentLocationKind.storage,
    );
    await EquipmentLocationMoveRepository().recordMoves(
      equipmentIds: const ['src'],
      locationId: theirPlace.id,
      movedAt: DateTime(2026),
    );
    Future<GearCloneSource?> read() =>
        readGearClone(container.read, 'src', copyName: (n) => n);

    expect(await read(), isNull);

    await EquipmentShareRepository().shareMany(
      equipmentIds: const ['src'],
      diverIds: const ['d1'],
      actingDiverId: 'owner',
    );
    container.invalidate(cloneSourceProvider('src'));
    final clone = await read();

    expect(clone, isNotNull);
    expect([for (final t in clone!.ownTags) t.id], ['t-free']);
    expect(clone.ownPlace, isNull);
  });

  test('a tag typed on a new item is written with it', () async {
    final session = EditSession(await seed(), isNew: true);
    addTearDown(session.dispose);
    await db.customStatement(
      'INSERT INTO tags (id, diver_id, name, created_at, updated_at, '
      "applies_to_equipment) VALUES ('t1', 'd1', 'Travel', 0, 0, 1)",
    );
    session.set(gearNameField, 'Spare reg');
    gearItemTagsList
      ..loadNone(session)
      ..set(session, [
        domain.Tag(
          id: 't1',
          diverId: 'd1',
          name: 'Travel',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ]);

    final created = await create(session);

    expect(
      [
        for (final t in await EquipmentTagRepository().getTagsForEquipment(
          created.id,
        ))
          t.id,
      ],
      ['t1'],
    );
  });

  group('a part fitted from a deep link', () {
    test("is not saved into another diver's host", () async {
      await addDiver('owner');
      await equipment.createEquipment(
        const EquipmentItem(
          id: 'theirs',
          diverId: 'owner',
          name: 'Their loop',
          type: EquipmentType.rebreather,
        ),
      );

      expect(
        await gearParentToSave(
          equipment,
          type: EquipmentType.o2Cell,
          parentId: 'theirs',
          diverId: 'd1',
        ),
        isNull,
      );
    });

    test('is saved into a host shared with the diver', () async {
      await addDiver('owner');
      await equipment.createEquipment(
        const EquipmentItem(
          id: 'theirs',
          diverId: 'owner',
          name: 'Their loop',
          type: EquipmentType.rebreather,
        ),
      );
      await EquipmentShareRepository().shareMany(
        equipmentIds: const ['theirs'],
        diverIds: const ['d1'],
        actingDiverId: 'owner',
      );

      expect(
        await gearParentToSave(
          equipment,
          type: EquipmentType.o2Cell,
          parentId: 'theirs',
          diverId: 'd1',
        ),
        'theirs',
      );
    });
  });

  // A clone whose tags or place cannot be read still opens, without them,
  // as the form's did: losing those is better than losing the clone.
  group('when a starting pick cannot be read', () {
    Future<GearCloneSource?> readWith(List<Override> failing) async {
      await equipment.createEquipment(
        const EquipmentItem(
          id: 'src',
          diverId: 'd1',
          name: 'Steel 12',
          type: EquipmentType.tank,
        ),
      );
      final failingContainer = ProviderContainer(
        overrides: [
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'd1'),
          defaultCurrencyProvider.overrideWithValue('EUR'),
          ...failing,
        ],
      );
      addTearDown(failingContainer.dispose);
      return readGearClone(
        failingContainer.read,
        'src',
        copyName: (n) => '$n (copy)',
      );
    }

    test('a failed tag read leaves a clone without tags', () async {
      final clone = await readWith([
        tagsForEquipmentProvider(
          'src',
        ).overrideWith((ref) => Future.error(StateError('tags unreadable'))),
      ]);

      expect(clone?.copy.name, 'Steel 12 (copy)');
      expect(clone!.ownTags, isEmpty);
    });

    test('a failed place read leaves a clone without a place', () async {
      final clone = await readWith([
        currentEquipmentLocationsProvider.overrideWith(
          (ref) => Future.error(StateError('places unreadable')),
        ),
      ]);

      expect(clone?.copy.name, 'Steel 12 (copy)');
      expect(clone!.ownPlace, isNull);
    });
  });
}
