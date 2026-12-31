import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/transmitter_label_tank_name_repair.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/hlc.dart';

/// v430, issue #5353: until now a download and "Apply to dives" filed a
/// registry entry's label as the name of the cylinder it matched, so the
/// Cylinders card called a cylinder by its transmitter. A label names the
/// transmitter; what was filed is cleared.
void main() {
  Future<void> seedDiver(AppDatabase db, String id) => db
      .into(db.divers)
      .insert(
        DiversCompanion.insert(id: id, name: id, createdAt: 0, updatedAt: 0),
      );

  Future<void> seedComputer(AppDatabase db, String id) => db
      .into(db.diveComputers)
      .insert(
        DiveComputersCompanion.insert(
          id: id,
          name: id,
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> insertDive(AppDatabase db, String id, {String? diverId}) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diveDateTime: 0,
          diverId: Value(diverId),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> insertTransmitter(
    AppDatabase db,
    String id, {
    required String label,
    String? diverId = 'me',
    String? serial,
    String? computerId,
    int? channel,
    bool isConfigured = true,
    int updatedAt = 0,
    String? gearId,
  }) => db
      .into(db.transmitters)
      .insert(
        TransmittersCompanion.insert(
          id: id,
          diverId: Value(diverId),
          transmitterSerial: Value(serial),
          diveComputerId: Value(computerId),
          channelIndex: Value(channel),
          label: label,
          tankRole: 'backGas',
          isConfigured: Value(isConfigured),
          transmitterEquipmentId: Value(gearId),
          createdAt: 0,
          updatedAt: updatedAt,
        ),
      );

  Future<void> insertTank(
    AppDatabase db,
    String id, {
    String diveId = 'dive',
    String? name,
    String? serial,
    String? computerId,
    int? slot,
    String? hlc,
  }) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
          tankName: Value(name),
          transmitterSerial: Value(serial),
          computerId: Value(computerId),
          sourceTankIndex: Value(slot),
          hlc: Value(hlc),
        ),
      );

  Future<String?> nameOf(AppDatabase db, String id) async => (await (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals(id))).getSingle()).tankName;

  group('clearTransmitterLabelTankNames', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
      addTearDown(db.close);
      await seedDiver(db, 'me');
      await seedDiver(db, 'buddy');
      await seedComputer(db, 'perdix');
      await insertDive(db, 'dive', diverId: 'me');
    });

    test('a name that is its transmitter\'s label, matched by serial, is '
        'cleared', () async {
      // Dive #182 of #5353: the cylinder titled after its Swift GPS.
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'tank', name: 'Swift GPS', serial: ' 173691 ');

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'tank'), isNull);
    });

    test('matched by slot when the cylinder carries no serial', () async {
      await insertTransmitter(
        db,
        'e1',
        label: 'O2',
        computerId: 'perdix',
        channel: 1,
      );
      await insertTank(db, 'tank', name: 'O2', computerId: 'perdix', slot: 1);

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'tank'), isNull);
    });

    test('ignoring case and the spaces around it', () async {
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'tank', name: ' swift gps ', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 1);
    });

    test('a name the diver chose is kept', () async {
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'tank', name: 'Left', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'Left');
    });

    test('another transmitter\'s label is not this cylinder\'s', () async {
      await insertTransmitter(db, 'e1', label: 'Left', serial: '111');
      await insertTank(db, 'tank', name: 'Left', serial: '222');

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'Left');
    });

    test(
      'a slot on another computer or channel is not the cylinder\'s',
      () async {
        await seedComputer(db, 'teric');
        await insertTransmitter(
          db,
          'e1',
          label: 'O2',
          computerId: 'perdix',
          channel: 1,
        );
        await insertTank(db, 'other', name: 'O2', computerId: 'teric', slot: 1);
        await insertTank(
          db,
          'channel',
          name: 'O2',
          computerId: 'perdix',
          slot: 2,
        );

        expect(await clearTransmitterLabelTankNames(db), 0);
      },
    );

    test('an entry the app made from a download, not yet configured, never '
        'named a cylinder, so a name equal to its label is kept', () async {
      await insertTransmitter(
        db,
        'e1',
        label: 'Left',
        serial: '173691',
        isConfigured: false,
      );
      await insertTank(db, 'tank', name: 'Left', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'Left');
    });

    test('the slot is read only when the serial matches no entry, as an '
        'import reads it', () async {
      await insertTransmitter(db, 'bySerial', label: 'Swift', serial: '111');
      await insertTransmitter(
        db,
        'bySlot',
        label: 'Left',
        computerId: 'perdix',
        channel: 0,
      );
      // The serial's entry named this cylinder; the slot's never did.
      await insertTank(
        db,
        'mine',
        name: 'Left',
        serial: '111',
        computerId: 'perdix',
        slot: 0,
      );
      await insertTank(
        db,
        'filed',
        name: 'Swift',
        serial: '111',
        computerId: 'perdix',
        slot: 0,
      );

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'mine'), 'Left');
      expect(await nameOf(db, 'filed'), isNull);
    });

    test('of two entries on one serial, the newer is the one an import '
        'takes', () async {
      await insertTransmitter(
        db,
        'old',
        label: 'Left',
        serial: '111',
        updatedAt: 1,
      );
      await insertTransmitter(
        db,
        'new',
        label: 'Swift',
        serial: '111',
        updatedAt: 2,
      );
      await insertTank(db, 'mine', name: 'Left', serial: '111');
      await insertTank(db, 'filed', name: 'Swift', serial: '111');

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'mine'), 'Left');
      expect(await nameOf(db, 'filed'), isNull);
    });

    /// Puts Transmitter gear item [gearId] on a cylinder labelled [label] of
    /// one of the diver's configurations (issue #5323).
    Future<void> placeOnConfiguration(String gearId, String label) async {
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion.insert(
              id: gearId,
              name: gearId,
              type: 'transmitter',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await db
          .into(db.cylinderConfigs)
          .insert(
            CylinderConfigsCompanion.insert(
              id: 'config',
              diverId: const Value('me'),
              name: 'Doubles',
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      await db
          .into(db.cylinderConfigItems)
          .insert(
            CylinderConfigItemsCompanion.insert(
              id: 'item',
              configId: 'config',
              label: Value(label),
              tankRole: 'backGas',
              transmitterEquipmentId: Value(gearId),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }

    test('a transmitter on a configuration\'s cylinder gave the cylinder '
        'that cylinder\'s label, so a name equal to its own is kept', () async {
      await placeOnConfiguration('gps', 'Left');
      await insertTransmitter(
        db,
        'e1',
        label: 'Left',
        serial: '173691',
        gearId: 'gps',
      );
      await insertTank(db, 'tank', name: 'Left', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'Left');
    });

    test('a placed transmitter\'s own label, filed on its cylinder before '
        'it was placed, is still cleared', () async {
      await placeOnConfiguration('gps', 'Doubles left');
      await insertTransmitter(
        db,
        'e1',
        label: 'Swift GPS',
        serial: '173691',
        gearId: 'gps',
      );
      await insertTank(db, 'filed', name: 'Swift GPS', serial: '173691');
      await insertTank(db, 'config', name: 'Doubles left', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'filed'), isNull);
      expect(await nameOf(db, 'config'), 'Doubles left');
    });

    test('a key moved from a fixed entry to a placed one is the placed '
        'one\'s, as an import reads it', () async {
      await placeOnConfiguration('gps', 'Doubles left');
      await insertTransmitter(db, 'fixed', label: 'Swift', serial: '111');
      await insertTransmitter(
        db,
        'placed',
        label: 'GPS',
        serial: '111',
        gearId: 'gps',
        // Made by the app from a download: placing it configures it.
        isConfigured: false,
      );
      await insertTank(db, 'tank', name: 'Swift', serial: '111');

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'Swift');
    });

    test('a download from before source indices is matched as Apply to '
        'dives matched it: by its dive\'s computer and its order', () async {
      await db.customStatement(
        "UPDATE dives SET computer_id = 'perdix' WHERE id = 'dive'",
      );
      await insertTransmitter(
        db,
        'e1',
        label: 'O2',
        computerId: 'perdix',
        channel: 1,
      );
      await insertTank(db, 'tank', name: 'O2');
      await db.customStatement(
        "UPDATE dive_tanks SET tank_order = 1 WHERE id = 'tank'",
      );

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'tank'), isNull);
    });

    test('but never a cylinder a file import brought in, whose order is only '
        'its place in the file', () async {
      await db.customStatement(
        "UPDATE dives SET computer_id = 'perdix' WHERE id = 'dive'",
      );
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'source',
              diveId: 'dive',
              isPrimary: const Value(true),
              sourceFileFormat: const Value('uddf'),
              importedAt: DateTime.utc(2026),
              createdAt: DateTime.utc(2026),
            ),
          );
      await insertTransmitter(
        db,
        'e1',
        label: 'O2',
        computerId: 'perdix',
        channel: 1,
      );
      await insertTank(db, 'tank', name: 'O2');
      await db.customStatement(
        "UPDATE dive_tanks SET tank_order = 1 WHERE id = 'tank'",
      );

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'O2');
    });

    test('a serial of zeros is no transmitter', () async {
      await insertTransmitter(db, 'e1', label: 'T1', serial: '000');
      await insertTank(db, 'tank', name: 'T1', serial: '0');

      expect(await clearTransmitterLabelTankNames(db), 0);
      expect(await nameOf(db, 'tank'), 'T1');
    });

    // The builds that filed the names compared serials with their zeros
    // kept, so a label they never filed there is the diver's own word.
    test('a leading zero is another serial, as it was when names were filed '
        '(#3367)', () async {
      await insertTransmitter(db, 'e1', label: 'Zeagle', serial: '076287');
      await insertTank(db, 'typed', name: 'Zeagle', serial: '76287');
      await insertTank(db, 'filed', name: 'Zeagle', serial: ' 076287 ');

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'typed'), 'Zeagle');
      expect(await nameOf(db, 'filed'), isNull);
    });

    test('nor does a newer entry with the other spelling hide a filed label '
        '(#3367)', () async {
      await insertTransmitter(db, 'old', label: 'Left', serial: '076287');
      await insertTransmitter(
        db,
        'new',
        label: 'Right',
        serial: '76287',
        updatedAt: 1,
      );
      await insertTank(db, 'tank', name: 'Left', serial: '076287');

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'tank'), isNull);
    });

    test('another diver\'s transmitter is not the cylinder\'s', () async {
      await insertTransmitter(
        db,
        'e1',
        label: 'Swift GPS',
        serial: '173691',
        diverId: 'buddy',
      );
      await insertTank(db, 'tank', name: 'Swift GPS', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 0);
    });

    test('a dive with no diver matches only entries naming no diver: '
        'another diver\'s label never named its cylinders', () async {
      await insertDive(db, 'legacy');
      await insertTransmitter(db, 'mine', label: 'Swift GPS', serial: '111');
      await insertTransmitter(
        db,
        'ownerless',
        label: 'Left',
        serial: '222',
        diverId: null,
      );
      await insertTank(
        db,
        'kept',
        diveId: 'legacy',
        name: 'Swift GPS',
        serial: '111',
      );
      await insertTank(
        db,
        'filed',
        diveId: 'legacy',
        name: 'Left',
        serial: '222',
      );

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await nameOf(db, 'kept'), 'Swift GPS');
      expect(await nameOf(db, 'filed'), isNull);
    });

    test('a cylinder last written by a build past the rung keeps its name; '
        'one from an older or unknown writer, or with no clock, is '
        'cleared', () async {
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      for (final (id, hlc) in [
        ('current', const Hlc(1, 0, 'phone').toString()),
        ('older', const Hlc(1, 0, 'tablet').toString()),
        ('unknown', const Hlc(1, 0, 'laptop').toString()),
        ('unstamped', null),
      ]) {
        await insertTank(db, id, name: 'Swift GPS', serial: '173691', hlc: hlc);
      }

      final cleared = await clearTransmitterLabelTankNames(
        db,
        writerSchemas: {
          'phone': transmitterLabelClearSchemaVersion,
          'tablet': transmitterLabelClearSchemaVersion - 1,
        },
      );

      expect(cleared, 3);
      expect(await nameOf(db, 'current'), 'Swift GPS');
      expect(await nameOf(db, 'older'), isNull);
      expect(await nameOf(db, 'unknown'), isNull);
      expect(await nameOf(db, 'unstamped'), isNull);
    });

    test(
      'renamedTankIds names only a cylinder whose name changed to one',
      () async {
        await insertTank(db, 'same', name: 'Left');
        await insertTank(db, 'renamed', name: 'Left');
        await insertTank(db, 'cleared', name: 'Left');
        final before = await tankNamesOf(db, [
          'same',
          'renamed',
          'cleared',
          'new',
        ]);
        expect(before['new'], isNull);

        await db.customStatement(
          "UPDATE dive_tanks SET tank_name = 'Swift GPS' WHERE id = 'renamed'",
        );
        await db.customStatement(
          "UPDATE dive_tanks SET tank_name = NULL WHERE id = 'cleared'",
        );
        await insertTank(db, 'new', name: 'Swift GPS');

        expect(await renamedTankIds(db, before), {'renamed', 'new'});
      },
    );

    test('with known-older writers only, the name\'s own history decides: '
        'one an older peer\'s sync set is cleared, one set here, by a newer '
        'or unknown device, or kept when an older peer only edited the '
        'pressure', () async {
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      Future<void> sync(String device, String sql) => ChangeLogScope.run(
        db,
        source: ChangeLogSource.sync,
        deviceId: device,
        body: () => db.customStatement(sql),
      );
      String named(String id) =>
          "UPDATE dive_tanks SET tank_name = 'Swift GPS' WHERE id = '$id'";
      for (final id in ['older', 'newer', 'unknown', 'local', 'pressure']) {
        await insertTank(db, id, serial: '173691');
      }
      await sync('tablet', named('older'));
      await sync('phone', named('newer'));
      await sync('laptop', named('unknown'));
      await db.customStatement(named('local'));
      await db.customStatement(named('pressure'));
      await sync(
        'tablet',
        "UPDATE dive_tanks SET start_pressure = 210 WHERE id = 'pressure'",
      );

      final cleared = await clearTransmitterLabelTankNames(
        db,
        writerSchemas: {
          'tablet': transmitterLabelClearSchemaVersion - 1,
          'phone': transmitterLabelClearSchemaVersion,
        },
        knownOlderWritersOnly: true,
      );

      expect(cleared, 1);
      expect(await nameOf(db, 'older'), isNull);
      expect(await nameOf(db, 'newer'), 'Swift GPS');
      expect(await nameOf(db, 'unknown'), 'Swift GPS');
      expect(await nameOf(db, 'local'), 'Swift GPS');
      expect(await nameOf(db, 'pressure'), 'Swift GPS');
    });

    test('the registry stamp changes with a label or a configuration\'s '
        'diver, though counts and times stay', () async {
      await placeOnConfiguration('gps', 'Doubles left');
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '111');
      final first = await transmitterRegistryStamp(db);
      expect(await transmitterRegistryStamp(db), first);

      await db.customStatement(
        "UPDATE transmitters SET label = 'Swift' WHERE id = 'e1'",
      );
      final relabelled = await transmitterRegistryStamp(db);
      expect(relabelled, isNot(first));

      await db.customStatement(
        "UPDATE cylinder_configs SET diver_id = 'buddy' WHERE id = 'config'",
      );
      expect(await transmitterRegistryStamp(db), isNot(relabelled));
    });

    test('scoped to the cylinders it is given', () async {
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'restored', name: 'Swift GPS', serial: '173691');
      await insertTank(db, 'other', name: 'Swift GPS', serial: '173691');

      expect(
        await clearTransmitterLabelTankNames(
          db,
          diveIds: ['dive'],
          tankIds: ['restored'],
        ),
        1,
      );
      expect(await nameOf(db, 'other'), 'Swift GPS');
    });

    test('scoped to the dives it is given', () async {
      await insertDive(db, 'other', diverId: 'me');
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'here', name: 'Swift GPS', serial: '173691');
      await insertTank(
        db,
        'there',
        diveId: 'other',
        name: 'Swift GPS',
        serial: '173691',
      );

      expect(await clearTransmitterLabelTankNames(db, diveIds: ['dive']), 1);
      expect(await nameOf(db, 'here'), isNull);
      expect(await nameOf(db, 'there'), 'Swift GPS');
    });

    test('a second run finds nothing to do', () async {
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'tank', name: 'Swift GPS', serial: '173691');

      expect(await clearTransmitterLabelTankNames(db), 1);
      expect(await clearTransmitterLabelTankNames(db), 0);
    });

    test('a database without the registry is left alone', () async {
      await db.customStatement('DROP TABLE transmitters');

      expect(await clearTransmitterLabelTankNames(db), 0);
    });
  });

  group('the v430 rung', () {
    Future<int> changeLogEvents(AppDatabase db) async =>
        (await db
                .customSelect('SELECT COUNT(*) AS n FROM change_log_events')
                .getSingle())
            .read<int>('n');

    late int seededEvents;

    /// A database file at [userVersion], closed and ready to reopen, holding
    /// a cylinder named after the transmitter that fed it.
    Future<File> databaseAt(int userVersion, {bool synced = true}) async {
      final dir = Directory.systemTemp.createTempSync('v430_tank_name');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'submersion.db'));

      final db = AppDatabase(
        NativeDatabase(file, setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      await seedDiver(db, 'me');
      await insertDive(db, 'dive', diverId: 'me');
      await insertTransmitter(db, 'e1', label: 'Swift GPS', serial: '173691');
      await insertTank(db, 'tank', name: 'Swift GPS', serial: '173691');
      await insertTank(db, 'mine', name: 'Left', serial: '173691');
      await insertTank(db, 'own', name: 'Swift GPS', serial: '173691');
      await insertTank(db, 'peer', name: 'Swift GPS', serial: '173691');
      // A name a newer peer chose, brought in by sync, on a cylinder this
      // device then edited (a pressure), so its clock names this device.
      await insertTank(db, 'relayed', serial: '173691');
      await ChangeLogScope.run(
        db,
        source: ChangeLogSource.sync,
        deviceId: 'peer-device',
        body: () => db.customStatement(
          "UPDATE dive_tanks SET tank_name = 'Swift GPS' WHERE id = 'relayed'",
        ),
      );
      await db.customStatement(
        "UPDATE dive_tanks SET start_pressure = 210 WHERE id = 'relayed'",
      );
      // A name whose history the change log no longer holds.
      await insertTank(db, 'forgotten', name: 'Swift GPS', serial: '173691');
      await db.customStatement(
        'DELETE FROM change_log_fields WHERE event_id IN (SELECT id FROM '
        "change_log_events WHERE record_id = 'forgotten')",
      );
      await db.customStatement(
        "DELETE FROM change_log_events WHERE record_id = 'forgotten'",
      );
      await db.customStatement("UPDATE dive_tanks SET hlc = 'hlc-old'");
      await db
          .into(db.syncMetadata)
          .insert(
            SyncMetadataCompanion.insert(
              id: 'global',
              deviceId: 'this-device',
              lastSyncTimestamp: Value(synced ? 1 : null),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      // Last written here, and by a peer whose build this device cannot
      // know until it syncs.
      await db.customStatement(
        "UPDATE dive_tanks SET hlc = '${const Hlc(1, 0, 'this-device')}' "
        "WHERE id IN ('own', 'relayed', 'forgotten')",
      );
      await db.customStatement(
        "UPDATE dive_tanks SET hlc = '${const Hlc(1, 0, 'peer-device')}' "
        "WHERE id = 'peer'",
      );
      seededEvents = await changeLogEvents(db);
      await db.customStatement('PRAGMA user_version = $userVersion');
      await db.close();
      return file;
    }

    AppDatabase reopen(File file) {
      final db = AppDatabase(
        NativeDatabase(file, setup: registerAppSqlFunctions),
      );
      addTearDown(db.close);
      return db;
    }

    test('v430 is in the ladder and keeps the floor', () {
      expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(430));
      expect(AppDatabase.migrationVersions, contains(430));
      expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(430));
    });

    test('an upgrade clears the transmitter\'s label and keeps the diver\'s '
        'own name', () async {
      final db = reopen(await databaseAt(429));

      expect(await nameOf(db, 'tank'), isNull);
      expect(await nameOf(db, 'mine'), 'Left');
    });

    test('an upgrade clears this device\'s own rows and leaves a peer\'s for '
        'the first sync, which knows the peer\'s build', () async {
      final db = reopen(await databaseAt(429));

      expect(await nameOf(db, 'own'), isNull);
      expect(await nameOf(db, 'peer'), 'Swift GPS');
    });

    test('an upgrade leaves a name a sync brought in for the sweep, though '
        'this device wrote the row since', () async {
      final db = reopen(await databaseAt(429));

      expect(await nameOf(db, 'relayed'), 'Swift GPS');
    });

    test('an upgrade keeps a name whose history the change log no longer '
        'holds: it may be one a sync brought in', () async {
      final db = reopen(await databaseAt(429));

      expect(await nameOf(db, 'forgotten'), 'Swift GPS');
      expect(await nameOf(db, 'own'), isNull);
    });

    test(
      'a library that never synced holds no other device\'s rows, so its '
      'upgrade clears another id\'s too, as a restored backup carries',
      () async {
        final db = reopen(await databaseAt(429, synced: false));

        expect(await nameOf(db, 'own'), isNull);
        expect(await nameOf(db, 'peer'), isNull);
      },
    );

    test('the rung leaves the sync stamp and the change log alone', () async {
      final db = reopen(await databaseAt(429));

      final row = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals('tank'))).getSingle();
      expect(row.hlc, 'hlc-old');
      expect(seededEvents, greaterThan(0), reason: 'the triggers must be live');
      expect(await changeLogEvents(db), seededEvents);
    });
  });
}
