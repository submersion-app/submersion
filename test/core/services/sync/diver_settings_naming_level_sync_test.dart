import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../helpers/test_database.dart';

/// The marine life naming level syncs under its own clock (issue #5844).
/// Under the whole-row clock a device whose row was newer for any other
/// setting refused the older row that carried the level, while the other
/// device kept it, so the two devices counted different species to review
/// for good. Adopting a device's old level stamped the row clock too, which
/// let that device's stale copy of every other setting win.
void main() {
  late AppDatabase db;
  late String rowId;
  final repository = DiverSettingsRepository();
  const levelGroup = SyncFactGroups.diverSettingsNamingLevel;

  SyncPayload payloadWith(List<Map<String, dynamic>> rows) => SyncPayload(
    version: 1,
    exportedAt: 0,
    deviceId: 'peer',
    checksum: '',
    data: SyncData(diverSettings: rows),
    deletions: const {},
  );

  Future<void> apply(Map<String, dynamic> row) => SyncService(
    syncRepository: SyncRepository(),
    serializer: SyncDataSerializer(),
  ).debugApplyPayload(payloadWith([row]));

  Future<Map<String, dynamic>> local() async =>
      (await SyncDataSerializer().fetchRecord('diverSettings', rowId))!;

  Future<({String? level, String? levelClock, String? hlc, String? depth})>
  read() async {
    final row = await db
        .customSelect(
          'SELECT marine_life_naming_level, marine_life_naming_level_hlc, '
          'hlc, depth_unit FROM diver_settings WHERE id = ?',
          variables: [Variable.withString(rowId)],
        )
        .getSingle();
    return (
      level: row.read<String?>('marine_life_naming_level'),
      levelClock: row.read<String?>('marine_life_naming_level_hlc'),
      hlc: row.read<String?>('hlc'),
      depth: row.read<String?>('depth_unit'),
    );
  }

  Future<void> save(AppSettings Function(AppSettings) change) async {
    final current = (await repository.getSettingsForDiver('d1'))!;
    await repository.updateSettingsForDiver(
      'd1',
      change(current),
      previous: current,
    );
  }

  Future<String> laterClock() async {
    await SyncRepository().ensureSyncClockConfigured();
    return SyncClock.instance.issue()!;
  }

  setUp(() async {
    db = await setUpTestDatabase();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'd1',
            name: 'Test Diver',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await repository.createSettingsForDiver('d1');
    rowId = (await db.select(db.diverSettings).getSingle()).id;
  });
  tearDown(() async {
    DatabaseService.instance.resetForTesting();
    SyncClock.instance.reset();
  });

  group('registry', () {
    test('the level is its own group, unset while its clock is', () {
      expect(SyncFactGroups.of('diverSettings'), contains(levelGroup));
      expect(levelGroup.clockKey, 'marineLifeNamingLevelHlc');
      expect(levelGroup.clockColumn, 'marine_life_naming_level_hlc');
      expect(levelGroup.columns, {
        'marineLifeNamingLevel': 'marine_life_naming_level',
        'marineLifeNamingLevelAdopted': 'marine_life_naming_level_adopted',
      });
      expect(levelGroup.adoptedKey, 'marineLifeNamingLevelAdopted');
      expect(levelGroup.valueKeys, ['marineLifeNamingLevel']);
      expect(levelGroup.nullClockIsUnset, isTrue);
      expect(levelGroup.rowClockFallback, isFalse);
      expect(levelGroup.nullValueIsUnset, isTrue);
    });

    test('the clock and the column exist on the table and the row', () async {
      final table = db.allTables.firstWhere(
        (t) => t.actualTableName == 'diver_settings',
      );
      final sqlNames = table.$columns.map((c) => c.name).toSet();
      expect(
        sqlNames,
        containsAll([levelGroup.clockColumn, ...levelGroup.columns.values]),
      );
      final row = await local();
      expect(
        row.keys,
        containsAll([levelGroup.clockKey, ...levelGroup.columns.keys]),
      );
    });
  });

  group('choosing a level', () {
    test('stamps only the level clock', () async {
      final before = await read();

      await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));

      final after = await read();
      expect(after.level, 'surer');
      expect(after.levelClock, isNotNull);
      expect(after.hlc, before.hlc);
    });

    test('another setting stamps only the row clock', () async {
      await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));
      final before = await read();

      await save((s) => s.copyWith(depthUnit: DepthUnit.feet));

      final after = await read();
      expect(after.levelClock, before.levelClock);
      expect(after.hlc, isNot(before.hlc));
    });

    test('incremental export includes a row whose only change was the '
        'level', () async {
      final watermark = await laterClock();
      await save((s) => s.copyWith(marineLifeNamingLevel: 'balanced'));
      final payload = await SyncDataSerializer().exportChangeset(
        deviceId: 'me',
        hlcWatermark: watermark,
        deletions: const [],
      );
      expect(payload.data.diverSettings.map((r) => r['id']), [rowId]);
    });
  });

  // Review on #5846: a row from before the HLC rollout has no row clock. A
  // level chosen on it gets the row an honest clock, from when the row was
  // last written, so its stale settings never become the newest.
  test('choosing a level on a row with no row clock does not make its other '
      'settings the newest', () async {
    const writtenAt = 1000000;
    await db.customStatement(
      "UPDATE diver_settings SET hlc = NULL, updated_at = $writtenAt "
      "WHERE diver_id = 'd1'",
    );

    await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));

    final after = await read();
    expect(after.level, 'surer');
    expect(Hlc.parse(after.hlc!).physicalTime, writtenAt);
    expect(after.levelClock!.compareTo(after.hlc!), greaterThan(0));

    // A peer's settings, newer than this row's, still win; the level stays.
    final peer = await local();
    await apply({...peer, 'depthUnit': 'feet', 'hlc': await laterClock()});
    final merged = await read();
    expect(merged.depth, 'feet');
    expect(merged.level, 'surer');
  });

  group('adopting this device\'s old level', () {
    test('stamps only the level clock', () async {
      final before = await read();

      final adopted = await repository.adoptDeviceLocalValues(
        'd1',
        marineLifeNamingLevel: 'surer',
      );

      final after = await read();
      expect(adopted, isTrue);
      expect(after.level, 'surer');
      expect(after.levelClock, isNotNull);
      // The row clock does not move, so this device's copy of every other
      // setting never becomes the newest.
      expect(after.hlc, before.hlc);
    });

    test('on a row with no row clock gives it an honest clock, not a '
        'fresh one', () async {
      // A row from before the HLC rollout, never edited since. Review on
      // #5846: the old preference is kept, under a row clock from when the
      // row was last written, so its stale settings never become the newest.
      const writtenAt = 1000000;
      await db.customStatement(
        'UPDATE diver_settings SET hlc = NULL, updated_at = $writtenAt '
        "WHERE diver_id = 'd1'",
      );

      final adopted = await repository.adoptDeviceLocalValues(
        'd1',
        marineLifeNamingLevel: 'surer',
      );

      final after = await read();
      expect(adopted, isTrue);
      expect(after.level, 'surer');
      expect(Hlc.parse(after.hlc!).physicalTime, writtenAt);
      expect(after.levelClock!.compareTo(after.hlc!), greaterThan(0));
    });

    test('with another adopted value stamps the row clock too', () async {
      final before = await read();

      await repository.adoptDeviceLocalValues(
        'd1',
        pscrRatio: 40,
        marineLifeNamingLevel: 'surer',
      );

      final after = await read();
      expect(after.levelClock, isNotNull);
      expect(after.hlc, isNot(before.hlc));
    });
  });

  group('merging with a peer', () {
    test(
      'a level chosen on a peer reaches a device whose row is newer',
      () async {
        // The peer chose Surer. Before this device took that, it saved
        // another setting, so its row clock is the newer one.
        final peer = await local();
        final choiceClock = await laterClock();
        await save((s) => s.copyWith(depthUnit: DepthUnit.feet));

        await apply({
          ...peer,
          'marineLifeNamingLevel': 'surer',
          'marineLifeNamingLevelHlc': choiceClock,
          'hlc': choiceClock,
        });

        final row = await read();
        expect(row.level, 'surer');
        expect(row.levelClock, choiceClock);
        expect(row.depth, 'feet');
      },
    );

    test('a peer\'s newer row that never chose a level keeps the level '
        'here', () async {
      final peer = await local();
      await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));
      final clock = (await read()).levelClock;

      await apply({...peer, 'depthUnit': 'feet', 'hlc': await laterClock()});

      final row = await read();
      expect(row.depth, 'feet');
      expect(row.level, 'surer');
      expect(row.levelClock, clock);
    });

    test('a peer\'s newer clock with no level never clears the level '
        'here', () async {
      // Null means never chosen, and a level is never unset: a payload
      // pairing a newer clock with a null level carries no choice.
      await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));
      final clock = (await read()).levelClock;
      final peer = await local();

      await apply({
        ...peer,
        'marineLifeNamingLevel': null,
        'marineLifeNamingLevelHlc': await laterClock(),
      });

      final row = await read();
      expect(row.level, 'surer');
      // Nor does it advance the clock: a later real choice elsewhere, older
      // than that empty clock, must still win here.
      expect(row.levelClock, clock);
    });

    test('a peer\'s newer level wins over the one here', () async {
      await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));
      final peer = await local();

      await apply({
        ...peer,
        'marineLifeNamingLevel': 'balanced',
        'marineLifeNamingLevelHlc': await laterClock(),
      });

      expect((await read()).level, 'balanced');
    });

    test('a peer on an older build, which never knew the level, cannot take '
        'its clock by its row clock', () async {
      await save((s) => s.copyWith(marineLifeNamingLevel: 'surer'));
      final clock = (await read()).levelClock;
      final peer = Map<String, dynamic>.of(await local())
        ..remove('marineLifeNamingLevel')
        ..remove('marineLifeNamingLevelHlc');

      await apply({...peer, 'depthUnit': 'feet', 'hlc': await laterClock()});

      final row = await read();
      expect(row.depth, 'feet');
      expect(row.level, 'surer');
      // Had its row clock become the level clock, a level chosen elsewhere
      // before it would lose to this row's unchanged level.
      expect(row.levelClock, clock);
    });
  });

  group('adopting the library', () {
    // Adopt resolves a row by latest export wins. A later copy from a device
    // that never chose a level carries it as null, and must not erase the
    // level an earlier copy carried, as live sync does not.
    SyncPayload at(
      int exportedAt,
      Map<String, dynamic> diver,
      Map<String, dynamic> row,
    ) => SyncPayload(
      version: 1,
      exportedAt: exportedAt,
      deviceId: 'peer',
      checksum: '',
      data: SyncData(divers: [diver], diverSettings: [row]),
      deletions: const {},
    );

    Future<List<SyncPayload>> chosenThenUnset() async {
      final diver = (await SyncDataSerializer().fetchRecord('divers', 'd1'))!;
      final row = await local();
      final chosenClock = await laterClock();
      final chosen = {
        ...row,
        'marineLifeNamingLevel': 'surer',
        'marineLifeNamingLevelHlc': chosenClock,
        'hlc': chosenClock,
      };
      final unset = {
        ...row,
        'depthUnit': 'feet',
        'marineLifeNamingLevel': null,
        'marineLifeNamingLevelHlc': null,
        'hlc': await laterClock(),
      };
      return [at(1, diver, chosen), at(2, diver, unset)];
    }

    SyncService service() => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
    );

    // Two choices made concurrently: the newer level clock rides the older
    // export. [laterChoiceWins] flips which copy holds the newer choice.
    Future<List<SyncPayload>> twoChoices({
      required bool laterChoiceWins,
    }) async {
      final diver = (await SyncDataSerializer().fetchRecord('divers', 'd1'))!;
      final row = await local();
      final older = await laterClock();
      final newer = await laterClock();
      final first = {
        ...row,
        'marineLifeNamingLevel': 'surer',
        'marineLifeNamingLevelHlc': laterChoiceWins ? older : newer,
        'hlc': await laterClock(),
      };
      final second = {
        ...row,
        'depthUnit': 'feet',
        'marineLifeNamingLevel': 'balanced',
        'marineLifeNamingLevelHlc': laterChoiceWins ? newer : older,
        'hlc': await laterClock(),
      };
      return [at(1, diver, first), at(2, diver, second)];
    }

    Future<void> adoptStreaming(List<SyncPayload> payloads) async {
      // An empty base: the copies arrive as changesets.
      final dir = await Directory.systemTemp.createTemp('naming_level_adopt');
      addTearDown(() => dir.delete(recursive: true));
      final base = File('${dir.path}/base.json');
      await base.writeAsBytes(
        utf8.encode(
          jsonEncode(
            const SyncPayload(
              version: 1,
              exportedAt: 0,
              deviceId: 'peer',
              checksum: '',
              data: SyncData(),
              deletions: {},
            ).toJson(),
          ),
        ),
      );
      await service().debugAdoptStreaming([base.path], [0], payloads);
    }

    for (final streaming in [false, true]) {
      final path = streaming ? 'streaming' : 'in memory';
      Future<void> adopt(List<SyncPayload> p) =>
          streaming ? adoptStreaming(p) : service().debugAdoptInMemory(p);

      test('$path, a later copy with an older level clock keeps the newer '
          'choice', () async {
        await adopt(await twoChoices(laterChoiceWins: false));

        final row = await read();
        expect(row.depth, 'feet');
        expect(row.level, 'surer');
      });

      test('$path, a later copy with a newer level clock takes over', () async {
        await adopt(await twoChoices(laterChoiceWins: true));

        expect((await read()).level, 'balanced');
      });
    }

    test('in memory, a later unset copy keeps the chosen level', () async {
      await service().debugAdoptInMemory(await chosenThenUnset());

      final row = await read();
      expect(row.depth, 'feet');
      expect(row.level, 'surer');
      expect(row.levelClock, isNotNull);
    });

    test('streaming, a later unset copy keeps the chosen level', () async {
      final payloads = await chosenThenUnset();
      // An empty base: the copies arrive as changesets.
      final dir = await Directory.systemTemp.createTemp('naming_level_adopt');
      addTearDown(() => dir.delete(recursive: true));
      final base = File('${dir.path}/base.json');
      await base.writeAsBytes(
        utf8.encode(
          jsonEncode(
            const SyncPayload(
              version: 1,
              exportedAt: 0,
              deviceId: 'peer',
              checksum: '',
              data: SyncData(),
              deletions: {},
            ).toJson(),
          ),
        ),
      );

      await service().debugAdoptStreaming([base.path], [0], payloads);

      final row = await read();
      expect(row.depth, 'feet');
      expect(row.level, 'surer');
      expect(row.levelClock, isNotNull);
    });

    test('a library that never chose leaves the level unset', () async {
      // Adopt replaces this device's copy: its own level does not survive a
      // library whose every copy is unset.
      await save((s) => s.copyWith(marineLifeNamingLevel: 'balanced'));
      final diver = (await SyncDataSerializer().fetchRecord('divers', 'd1'))!;
      final unset = {
        ...await local(),
        'marineLifeNamingLevel': null,
        'marineLifeNamingLevelHlc': null,
        'hlc': await laterClock(),
      };

      await service().debugAdoptInMemory([at(1, diver, unset)]);

      final row = await read();
      expect(row.level, isNull);
      expect(row.levelClock, isNull);
    });
  });

  // Review on #5846: the value and its clock land together.
  test('a level whose clock cannot be stamped is not saved', () async {
    final failing = DiverSettingsRepository(
      syncRepository: _FailingStampSyncRepository(),
    );
    final current = (await failing.getSettingsForDiver('d1'))!;

    await expectLater(
      failing.updateSettingsForDiver(
        'd1',
        current.copyWith(marineLifeNamingLevel: 'surer'),
        previous: current,
      ),
      throwsStateError,
    );

    expect((await read()).level, isNull);
  });

  // Review on #5846: a level the diver chose outranks one carried over from
  // a device's old preference, whatever the clocks say.
  group('a chosen level outranks a carried-over one', () {
    Future<bool?> adopted() async =>
        (await db
                .customSelect(
                  'SELECT marine_life_naming_level_adopted AS a FROM diver_settings '
                  'WHERE id = ?',
                  variables: [Variable.withString(rowId)],
                )
                .getSingle())
            .read<bool?>('a');

    test('a choice is marked chosen, an adoption carried over', () async {
      await repository.adoptDeviceLocalValues(
        'd1',
        marineLifeNamingLevel: 'surer',
      );
      expect(await adopted(), isTrue);

      await save((s) => s.copyWith(marineLifeNamingLevel: 'balanced'));
      expect(await adopted(), isFalse);
    });

    test('a newer carried-over level never replaces a choice here', () async {
      await save((s) => s.copyWith(marineLifeNamingLevel: 'balanced'));
      final peer = await local();

      await apply({
        ...peer,
        'marineLifeNamingLevel': 'surer',
        'marineLifeNamingLevelAdopted': true,
        'marineLifeNamingLevelHlc': await laterClock(),
      });

      expect((await read()).level, 'balanced');
    });

    test('an older choice replaces a carried-over level here', () async {
      final choiceClock = await laterClock();
      await repository.adoptDeviceLocalValues(
        'd1',
        marineLifeNamingLevel: 'surer',
      );
      final peer = await local();

      await apply({
        ...peer,
        'marineLifeNamingLevel': 'balanced',
        'marineLifeNamingLevelAdopted': false,
        'marineLifeNamingLevelHlc': choiceClock,
      });

      final row = await read();
      expect(row.level, 'balanced');
      expect(await adopted(), isFalse);
    });

    test('adopting the library keeps a choice over a later carried-over '
        'copy', () async {
      final diver = (await SyncDataSerializer().fetchRecord('divers', 'd1'))!;
      final row = await local();
      final chosen = {
        ...row,
        'marineLifeNamingLevel': 'balanced',
        'marineLifeNamingLevelAdopted': false,
        'marineLifeNamingLevelHlc': await laterClock(),
      };
      final carried = {
        ...row,
        'marineLifeNamingLevel': 'surer',
        'marineLifeNamingLevelAdopted': true,
        'marineLifeNamingLevelHlc': await laterClock(),
        'hlc': await laterClock(),
      };
      SyncPayload at(int t, Map<String, dynamic> r) => SyncPayload(
        version: 1,
        exportedAt: t,
        deviceId: 'peer',
        checksum: '',
        data: SyncData(divers: [diver], diverSettings: [r]),
        deletions: const {},
      );

      await SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
      ).debugAdoptInMemory([at(1, chosen), at(2, carried)]);

      expect((await read()).level, 'balanced');
    });
  });

  // Review on #5846: two offline devices can each create a settings row for
  // the diver; cleaning up the twin must not drop the only level, nor give
  // it a new clock that would let an older choice beat a later one.
  test('dropping a twin settings row carries its level, with its own clock, '
      'to the row kept', () async {
    final twinClock = await laterClock();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 'twin',
            diverId: 'd1',
            createdAt: now,
            updatedAt: 0,
            hlc: const Value('000000000000001:000000:twin'),
            marineLifeNamingLevel: const Value('surer'),
            marineLifeNamingLevelAdopted: const Value(false),
            marineLifeNamingLevelHlc: Value(twinClock),
          ),
        );
    final watermark = await laterClock();

    // Loading the diver's settings collapses the twins.
    await repository.getOrCreateSettingsForDiver('d1');

    final rows = await db.select(db.diverSettings).get();
    expect(rows.map((r) => r.id), [rowId]);
    expect(rows.single.marineLifeNamingLevel, 'surer');
    expect(rows.single.marineLifeNamingLevelHlc, twinClock);
    // Exported though no clock moved past the watermark: it is pending.
    final payload = await SyncDataSerializer().exportChangeset(
      deviceId: 'me',
      hlcWatermark: watermark,
      deletions: const [],
    );
    final exported = payload.data.diverSettings.single;
    expect(exported['id'], rowId);
    expect(exported['marineLifeNamingLevel'], 'surer');
    expect(exported['marineLifeNamingLevelHlc'], twinClock);
  });
}

/// A sync repository whose fact clock stamp fails, as a full disk would.
class _FailingStampSyncRepository extends SyncRepository {
  @override
  Future<void> markFactsPending({
    required String entityType,
    required String recordId,
    required int localUpdatedAt,
    required SyncFactGroup group,
  }) async => throw StateError('stamp failed');
}
