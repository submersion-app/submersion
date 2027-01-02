import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/dive_move_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_move_providers.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveMoveService service;
  const now = 1700000000000;

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveMoveService(database: db);
    await db.batch((batch) {
      batch.insertAll(db.divers, [
        DiversCompanion.insert(
          id: 'from',
          name: 'From',
          createdAt: now,
          updatedAt: now,
        ),
        DiversCompanion.insert(
          id: 'to',
          name: 'To',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      batch.insert(
        db.dives,
        DivesCompanion.insert(
          id: 'dive',
          diverId: const Value('from'),
          diveDateTime: now,
          diveNumber: const Value(1),
          createdAt: now,
          updatedAt: now,
        ),
      );
      batch.insert(
        db.tags,
        TagsCompanion.insert(
          id: 'tag',
          diverId: const Value('from'),
          name: 'Private tag',
          createdAt: now,
          updatedAt: now,
        ),
      );
      batch.insert(
        db.diveTags,
        DiveTagsCompanion.insert(
          id: 'link',
          diveId: 'dive',
          tagId: 'tag',
          createdAt: now,
        ),
      );
    });
  });

  tearDown(tearDownTestDatabase);

  test(
    'preflight reports private links and remove resolution is atomic',
    () async {
      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      expect(assessment.fromDiverId, 'from');
      expect(assessment.conflicts.single.kind, DiveMoveConflictKind.tag);

      await service.move(
        assessment: assessment,
        resolutions: {
          assessment.conflicts.single.key: DiveMoveResolution.remove,
        },
      );

      expect(
        (await (db.select(
          db.dives,
        )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
        'to',
      );
      expect(
        await (db.select(
          db.diveTags,
        )..where((l) => l.diveId.equals('dive'))).get(),
        isEmpty,
      );
    },
  );

  test(
    'missing resolution rolls the move back before changing the owner',
    () async {
      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      await expectLater(
        service.move(assessment: assessment, resolutions: const {}),
        throwsArgumentError,
      );
      expect(
        (await (db.select(
          db.dives,
        )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
        'from',
      );
      expect(
        await (db.select(
          db.diveTags,
        )..where((l) => l.diveId.equals('dive'))).get(),
        hasLength(1),
      );
    },
  );

  test('empty and unowned assessments cannot move', () async {
    expect(DiveMoveService(), isNotNull);
    final empty = await service.assess(diveIds: const [], toDiverId: 'to');
    expect(empty.canMove, isFalse);
    expect(empty.diveIds, isEmpty);

    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'unowned',
            diveDateTime: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    final unowned = await service.assess(
      diveIds: const ['dive', 'unowned'],
      toDiverId: 'to',
    );
    expect(unowned.fromDiverId, isNull);
    expect(unowned.canMove, isFalse);
    expect(
      (await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
      'from',
    );
  });

  test('the provider constructs the service from the active database', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(diveMoveServiceProvider), isA<DiveMoveService>());
  });

  test('owner change during the move aborts the transaction', () async {
    final assessment = await service.assess(
      diveIds: const ['dive'],
      toDiverId: 'to',
    );
    await (db.update(db.dives)..where((d) => d.id.equals('dive'))).write(
      const DivesCompanion(diverId: Value('to')),
    );

    await expectLater(
      service.move(
        assessment: assessment,
        resolutions: {
          for (final conflict in assessment.conflicts)
            conflict.key: DiveMoveResolution.remove,
        },
      ),
      throwsStateError,
    );
    expect(
      (await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
      'to',
    );
  });

  test('owned link disappearing during keep resolution rolls back', () async {
    await db
        .into(db.tags)
        .insert(
          TagsCompanion.insert(
            id: 'tag-disappears',
            diverId: const Value('from'),
            name: 'Disappearing tag',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db
        .into(db.diveTags)
        .insert(
          DiveTagsCompanion.insert(
            id: 'tag-disappears-link',
            diveId: 'dive',
            tagId: 'tag-disappears',
            createdAt: now,
          ),
        );
    final assessment = await service.assess(
      diveIds: const ['dive'],
      toDiverId: 'to',
    );
    await (db.update(db.tags)..where((t) => t.id.equals('tag-disappears')))
        .write(const TagsCompanion(diverId: Value('to')));

    await expectLater(
      service.move(
        assessment: assessment,
        resolutions: {
          for (final conflict in assessment.conflicts)
            conflict.key: DiveMoveResolution.keep,
        },
      ),
      throwsStateError,
    );
    expect(
      (await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle()).diverId,
      'from',
    );
  });

  test(
    'keeps every private link and shares equipment with the destination',
    () async {
      await db.batch((batch) {
        batch.insert(
          db.dives,
          DivesCompanion.insert(
            id: 'dive-2',
            diverId: const Value('from'),
            diveDateTime: now - 1000,
            diveNumber: const Value(2),
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveSites,
          DiveSitesCompanion.insert(
            id: 'site',
            diverId: const Value('from'),
            name: 'Private site',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.trips,
          TripsCompanion.insert(
            id: 'trip',
            diverId: const Value('from'),
            name: 'Private trip',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.buddies,
          BuddiesCompanion.insert(
            id: 'buddy',
            diverId: const Value('from'),
            name: 'Private buddy',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveTypes,
          DiveTypesCompanion.insert(
            id: 'type',
            diverId: const Value('from'),
            name: 'Private type',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.equipment,
          EquipmentCompanion.insert(
            id: 'gear',
            diverId: const Value('from'),
            name: 'Private gear',
            type: 'bcd',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveBuddies,
          DiveBuddiesCompanion.insert(
            id: 'buddy-link',
            diveId: 'dive',
            buddyId: 'buddy',
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveTags,
          DiveTagsCompanion.insert(
            id: 'tag-link-2',
            diveId: 'dive-2',
            tagId: 'tag',
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveDiveTypes,
          DiveDiveTypesCompanion.insert(
            id: 'type-link',
            diveId: 'dive',
            diveTypeId: 'type',
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveEquipment,
          DiveEquipmentCompanion.insert(diveId: 'dive', equipmentId: 'gear'),
        );
      });
      await (db.update(db.dives)..where((d) => d.id.equals('dive'))).write(
        const DivesCompanion(siteId: Value('site'), tripId: Value('trip')),
      );

      final assessment = await service.assess(
        diveIds: const ['dive', 'dive-2'],
        toDiverId: 'to',
      );
      expect(assessment.conflicts.map((c) => c.kind).toSet(), {
        DiveMoveConflictKind.site,
        DiveMoveConflictKind.trip,
        DiveMoveConflictKind.buddy,
        DiveMoveConflictKind.tag,
        DiveMoveConflictKind.diveType,
        DiveMoveConflictKind.equipment,
      });

      await service.move(
        assessment: assessment,
        resolutions: {
          for (final conflict in assessment.conflicts)
            conflict.key: DiveMoveResolution.keep,
        },
      );

      expect(
        await (db.select(db.dives)..where((d) => d.diverId.equals('to'))).get(),
        hasLength(2),
      );
      expect(
        (await (db.select(
          db.diveSites,
        )..where((s) => s.id.equals('site'))).getSingle()).diverId,
        'to',
      );
      expect(
        (await (db.select(
          db.trips,
        )..where((t) => t.id.equals('trip'))).getSingle()).diverId,
        'to',
      );
      expect(
        (await (db.select(
          db.buddies,
        )..where((b) => b.id.equals('buddy'))).getSingle()).diverId,
        'to',
      );
      expect(
        (await (db.select(
          db.tags,
        )..where((t) => t.id.equals('tag'))).getSingle()).diverId,
        'to',
      );
      expect(
        (await (db.select(
          db.diveTypes,
        )..where((t) => t.id.equals('type'))).getSingle()).diverId,
        'to',
      );
      expect(
        await (db.select(
          db.equipmentShares,
        )..where((s) => s.equipmentId.equals('gear'))).get(),
        hasLength(1),
      );
    },
  );

  test(
    'remove resolution clears every private link and tank equipment',
    () async {
      await db.batch((batch) {
        batch.insert(
          db.diveSites,
          DiveSitesCompanion.insert(
            id: 'site-remove',
            diverId: const Value('from'),
            name: 'Site remove',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.trips,
          TripsCompanion.insert(
            id: 'trip-remove',
            diverId: const Value('from'),
            name: 'Trip remove',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.buddies,
          BuddiesCompanion.insert(
            id: 'buddy-remove',
            diverId: const Value('from'),
            name: 'Buddy remove',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveTypes,
          DiveTypesCompanion.insert(
            id: 'type-remove',
            diverId: const Value('from'),
            name: 'Type remove',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.equipment,
          EquipmentCompanion.insert(
            id: 'gear-remove',
            diverId: const Value('from'),
            name: 'Gear remove',
            type: 'tank',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.equipment,
          EquipmentCompanion.insert(
            id: 'reg-remove',
            diverId: const Value('from'),
            name: 'Regulator remove',
            type: 'regulator',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveBuddies,
          DiveBuddiesCompanion.insert(
            id: 'buddy-remove-link',
            diveId: 'dive',
            buddyId: 'buddy-remove',
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveDiveTypes,
          DiveDiveTypesCompanion.insert(
            id: 'type-remove-link',
            diveId: 'dive',
            diveTypeId: 'type-remove',
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveEquipment,
          DiveEquipmentCompanion.insert(
            diveId: 'dive',
            equipmentId: 'gear-remove',
          ),
        );
        batch.insert(
          db.diveTanks,
          DiveTanksCompanion.insert(
            id: 'tank-remove',
            diveId: 'dive',
            equipmentId: const Value('gear-remove'),
            regulatorEquipmentId: const Value('reg-remove'),
            extraRegulatorIds: const Value('["gear-remove", "reg-remove"]'),
          ),
        );
      });
      await (db.update(db.dives)..where((d) => d.id.equals('dive'))).write(
        const DivesCompanion(
          siteId: Value('site-remove'),
          tripId: Value('trip-remove'),
        ),
      );

      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      await service.move(
        assessment: assessment,
        resolutions: {
          for (final conflict in assessment.conflicts)
            conflict.key: DiveMoveResolution.remove,
        },
      );

      final dive = await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle();
      expect(dive.diverId, 'to');
      expect(dive.siteId, isNull);
      expect(dive.tripId, isNull);
      expect(
        await (db.select(
          db.diveBuddies,
        )..where((l) => l.diveId.equals('dive'))).get(),
        isEmpty,
      );
      expect(
        await (db.select(
          db.diveDiveTypes,
        )..where((l) => l.diveId.equals('dive'))).get(),
        isEmpty,
      );
      expect(
        await (db.select(
          db.diveEquipment,
        )..where((l) => l.diveId.equals('dive'))).get(),
        isEmpty,
      );
      final tank = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals('tank-remove'))).getSingle();
      expect(tank.equipmentId, isNull);
      expect(tank.regulatorEquipmentId, isNull);
      expect(tank.extraRegulatorIds, isNull);
      expect(tank.hlc, isNotNull);
      expect(
        await (db.select(
          db.deletionLog,
        )..where((l) => l.entityType.equals('diveEquipment'))).get(),
        hasLength(1),
      );
      expect(
        await (db.select(
          db.syncRecords,
        )..where((r) => r.entityType.equals('diveTanks'))).get(),
        isNotEmpty,
      );
    },
  );

  test(
    'keeping a link used by another dive clones only the moved link',
    () async {
      await db.batch((batch) {
        batch.insert(
          db.dives,
          DivesCompanion.insert(
            id: 'other-dive',
            diverId: const Value('from'),
            diveDateTime: now + 1000,
            diveNumber: const Value(2),
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveTags,
          DiveTagsCompanion.insert(
            id: 'other-link',
            diveId: 'other-dive',
            tagId: 'tag',
            createdAt: now,
          ),
        );
      });
      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      await service.move(
        assessment: assessment,
        resolutions: {
          for (final conflict in assessment.conflicts)
            conflict.key: DiveMoveResolution.keep,
        },
      );
      final movedLink = await (db.select(
        db.diveTags,
      )..where((l) => l.diveId.equals('dive'))).getSingle();
      expect(movedLink.tagId, isNot('tag'));
      expect(
        (await (db.select(
          db.tags,
        )..where((t) => t.id.equals('tag'))).getSingle()).diverId,
        'from',
      );
      expect(
        (await (db.select(
          db.diveTags,
        )..where((l) => l.diveId.equals('other-dive'))).getSingle()).tagId,
        'tag',
      );
    },
  );

  test(
    'keeping links shared by another dive clones sites trips buddies and types',
    () async {
      await (db.into(db.dives)).insert(
        DivesCompanion.insert(
          id: 'other-dive',
          diverId: const Value('from'),
          diveDateTime: now + 1000,
          diveNumber: const Value(2),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await db.batch((batch) {
        batch.insert(
          db.diveSites,
          DiveSitesCompanion.insert(
            id: 'shared-site',
            diverId: const Value('from'),
            name: 'Shared site',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.trips,
          TripsCompanion.insert(
            id: 'shared-trip',
            diverId: const Value('from'),
            name: 'Shared trip',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.buddies,
          BuddiesCompanion.insert(
            id: 'shared-buddy',
            diverId: const Value('from'),
            name: 'Shared buddy',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveTypes,
          DiveTypesCompanion.insert(
            id: 'shared-type',
            diverId: const Value('from'),
            name: 'Shared type',
            createdAt: now,
            updatedAt: now,
          ),
        );
        batch.insert(
          db.diveBuddies,
          DiveBuddiesCompanion.insert(
            id: 'shared-buddy-moved',
            diveId: 'dive',
            buddyId: 'shared-buddy',
            role: const Value('diveLeader'),
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveBuddies,
          DiveBuddiesCompanion.insert(
            id: 'shared-buddy-outside',
            diveId: 'other-dive',
            buddyId: 'shared-buddy',
            role: const Value('buddy'),
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveDiveTypes,
          DiveDiveTypesCompanion.insert(
            id: 'shared-type-moved',
            diveId: 'dive',
            diveTypeId: 'shared-type',
            createdAt: now,
          ),
        );
        batch.insert(
          db.diveDiveTypes,
          DiveDiveTypesCompanion.insert(
            id: 'shared-type-outside',
            diveId: 'other-dive',
            diveTypeId: 'shared-type',
            createdAt: now,
          ),
        );
      });
      await (db.update(db.dives)..where((d) => d.id.equals('dive'))).write(
        const DivesCompanion(
          siteId: Value('shared-site'),
          tripId: Value('shared-trip'),
        ),
      );
      await (db.update(
        db.dives,
      )..where((d) => d.id.equals('other-dive'))).write(
        const DivesCompanion(
          siteId: Value('shared-site'),
          tripId: Value('shared-trip'),
        ),
      );
      final assessment = await service.assess(
        diveIds: const ['dive'],
        toDiverId: 'to',
      );
      await service.move(
        assessment: assessment,
        resolutions: {
          for (final c in assessment.conflicts) c.key: DiveMoveResolution.keep,
        },
      );
      final moved = await (db.select(
        db.dives,
      )..where((d) => d.id.equals('dive'))).getSingle();
      final outside = await (db.select(
        db.dives,
      )..where((d) => d.id.equals('other-dive'))).getSingle();
      expect(moved.siteId, isNot('shared-site'));
      expect(moved.tripId, isNot('shared-trip'));
      expect(outside.siteId, 'shared-site');
      expect(outside.tripId, 'shared-trip');
      final movedBuddy = await (db.select(
        db.diveBuddies,
      )..where((l) => l.diveId.equals('dive'))).getSingle();
      expect(movedBuddy.role, 'diveLeader');
      expect(movedBuddy.buddyId, isNot('shared-buddy'));
      expect(
        (await (db.select(
          db.diveBuddies,
        )..where((l) => l.diveId.equals('other-dive'))).getSingle()).buddyId,
        'shared-buddy',
      );
      final movedType = await (db.select(
        db.diveDiveTypes,
      )..where((l) => l.diveId.equals('dive'))).getSingle();
      expect(movedType.diveTypeId, isNot('shared-type'));
      expect(
        (await (db.select(
          db.diveDiveTypes,
        )..where((l) => l.diveId.equals('other-dive'))).getSingle()).diveTypeId,
        'shared-type',
      );
    },
  );
}
