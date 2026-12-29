import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/transmitter_label_tank_name_repair.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_manifest.dart';
import 'package:submersion/core/services/sync/crypto/sync_envelope.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/core/view_only/trusted_writes.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/view_only_fleet.dart';

/// Issue #4165: how a view-only browser brings the logbook up to date.
/// `FleetDevice.sync` fails the test when the browser writes to the store.
void main() {
  late ViewOnlyFleet fleet;
  late FleetDevice phone;
  late FleetDevice browser;

  setUp(() async {
    fleet = ViewOnlyFleet();
    phone = await fleet.device();
    browser = await fleet.browser();
    await phone.addDive('a');
    await phone.addDive('b');
    await phone.sync();
  });
  tearDown(() => fleet.close());

  void expectUpToDate(SyncResult result) {
    expect(result.status, SyncResultStatus.success, reason: result.message);
    expect(result.behind, isNull);
  }

  Future<void> lastCompleteWas(Duration ago, {FleetDevice? of}) =>
      (of ?? browser).run(
        () => SyncRepository().updateLastSyncTime(
          DateTime.now().subtract(ago),
          providerId: fleet.store.providerId,
        ),
      );

  Future<void> writeMarker(String epochId) => phone.run(
    () => phone.service.writeLibraryEpochMarker(
      fleet.store,
      LibraryEpochMarker(epochId: epochId, replacedAt: 1, deviceId: 'x'),
    ),
  );

  Future<SyncManifest> phoneManifest() async =>
      (await ownManifest(fleet.store, await phone.id()))!;

  Future<void> removeParts(FleetDevice device) async {
    final id = await device.id();
    for (final f in await fleet.store.listFiles()) {
      if (f.name.contains(id) && f.name.contains('.base.')) {
        await fleet.store.deleteFile(f.id);
      }
    }
  }

  test('a first update brings the whole logbook', () async {
    final result = await browser.sync();

    expectUpToDate(result);
    expect(await browser.dives(), {'a', 'b'});
    expect(await browser.lastComplete(), isNotNull);
  });

  test('later updates bring edits and deletions', () async {
    await browser.sync();
    await browser.leaveStrayDive();
    await phone.addDive('c');
    await phone.note('a', 'Lovely');
    await phone.deleteDive('b');
    await phone.sync();

    expectUpToDate(await browser.sync());

    expect(await browser.dives(), {'a', 'c', 'stray'});
    expect(await browser.notesOf('a'), 'Lovely');
  });

  test('a change counts as missed from three past the last one read', () {
    bool missed(int? baseSeq, {String? epochId = 'e'}) =>
        SyncServiceViewOnly.missedChanges(
          acceptedEpochId: 'e',
          epochId: epochId,
          devices: [
            (baseSeq: 4, lastSeqRead: 9),
            (baseSeq: baseSeq, lastSeqRead: 5),
          ],
        );

    expect(
      [
        for (final seq in [null, 5, 6, 7, 8]) missed(seq),
      ],
      [false, false, false, false, true],
    );
    expect(missed(null, epochId: 'other'), isTrue);
  });

  group('reading the whole library again', () {
    test('happens after 21 days, not before', () async {
      await browser.sync();
      await browser.leaveStrayDive();

      await lastCompleteWas(const Duration(days: 20));
      await browser.sync();
      expect(await browser.dives(), {'a', 'b', 'stray'});

      await lastCompleteWas(const Duration(days: 22));
      expectUpToDate(await browser.sync());
      expect(await browser.dives(), {'a', 'b'});
      final last = (await browser.lastComplete())!;
      expect(DateTime.now().difference(last).inMinutes, 0);
    });

    test(
      'counts from the first partial update when none has finished',
      () async {
        final tablet = await fleet.device();
        await tablet.addDive('t');
        await tablet.publishFullCopy();
        final parts = {
          for (final f in await fleet.store.listFiles())
            if (f.name.contains(await tablet.id()) && f.name.contains('.base.'))
              f.name: await fleet.store.downloadFile(f.id),
        };
        await removeParts(tablet);
        expect((await browser.sync()).behind, ViewOnlyBehind.incomplete);
        expect(await browser.lastComplete(), isNull);
        await browser.leaveStrayDive();
        for (final MapEntry(key: name, value: bytes) in parts.entries) {
          await fleet.store.uploadFile(bytes, name);
        }
        await browser.db
            .customStatement('UPDATE sync_peer_cursors SET updated_at = ?', [
              DateTime.now()
                  .subtract(const Duration(days: 22))
                  .millisecondsSinceEpoch,
            ]);

        expectUpToDate(await browser.sync());

        expect(await browser.dives(), {'a', 'b', 't'});
      },
    );

    test('does not wait for a retired device whose files are gone', () async {
      final tablet = await fleet.device();
      await tablet.addDive('t');
      await tablet.sync();
      await browser.sync();
      await browser.leaveStrayDive();
      await removeParts(tablet);
      await fleet.store.uploadFile(
        Uint8List.fromList(utf8.encode('{}')),
        ChangesetLogLayout.retiredMarkerName(await tablet.id()),
      );

      await lastCompleteWas(const Duration(days: 22));
      expectUpToDate(await browser.sync());

      expect(await browser.dives(), isNot(contains('stray')));
    });

    test('does not happen when a sync folds its own change into a new full '
        'copy', () async {
      await browser.sync();
      await browser.leaveStrayDive();
      final before = await phoneManifest();

      await phone.addDive('c');
      await phone.sync();

      final after = await phoneManifest();
      expect(after.baseSeq, before.headSeq + 2, reason: 'change, then copy');
      expectUpToDate(await browser.sync());
      expect(await browser.dives(), {'a', 'b', 'c', 'stray'});
    });

    test('happens when changes were folded away unread', () async {
      await browser.sync();
      await browser.leaveStrayDive();

      await phone.addDive('c');
      await phone.sync();
      await phone.addDive('d');
      await phone.sync();
      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'a', 'b', 'c', 'd'});
    });

    test('drops a dive one device deleted and another still has in its '
        'older full copy', () async {
      final tablet = await fleet.device();
      await tablet.sync();
      await phone.deleteDive('b');
      await phone.sync();
      await browser.sync();
      expect(await browser.dives(), {'a'});

      await lastCompleteWas(const Duration(days: 22));
      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'a'});
    });

    test('keeps the newest edit, whichever full copy is newer', () async {
      final tablet = await fleet.device();
      await tablet.sync();
      await phone.note('a', 'Newest', at: DateTime.now());
      await phone.sync();
      // The tablet has not heard of the edit when it writes its copy.
      await tablet.publishFullCopy();
      await browser.sync();
      expect(await browser.notesOf('a'), 'Newest');

      await lastCompleteWas(const Duration(days: 22));
      await browser.sync();

      expect(await browser.notesOf('a'), 'Newest');
    });

    test("keeps an older device's transmitter labels off the cylinder "
        'names', () async {
      final tablet = await fleet.device();
      await tablet.run(
        () => tablet.db.customStatement(
          'INSERT INTO transmitters (id, transmitter_serial, label, '
          'tank_role, created_at, updated_at) '
          "VALUES ('swift', '173691', 'Swift GPS', 'backGas', 0, 0)",
        ),
      );
      await tablet.publishFullCopy();
      await browser.sync();
      Future<String?> name() async {
        final row = await browser.db
            .customSelect("SELECT tank_name FROM dive_tanks WHERE id = 't'")
            .getSingle();
        return row.readNullable<String>('tank_name');
      }

      // An older build files the label as the cylinder's name.
      await phone.run(
        () => phone.db.customStatement(
          'INSERT INTO dive_tanks (id, dive_id, tank_name, '
          "transmitter_serial) VALUES ('t', 'a', 'Swift GPS', '173691')",
        ),
      );
      await phone.publishFullCopy();
      await restampPeerWriterSchemaVersion(
        fleet.store,
        await phone.id(),
        writerSchemaVersion: transmitterLabelClearSchemaVersion - 1,
      );
      expectUpToDate(await browser.sync());
      expect(await name(), isNull, reason: 'an ordinary update clears it');

      // The tablet's copy, with the transmitter, is now read after the
      // phone's.
      await tablet.publishFullCopy();
      await browser.leaveStrayDive();
      await lastCompleteWas(const Duration(days: 22));
      expectUpToDate(await browser.sync());

      expect(await browser.dives(), isNot(contains('stray')));
      expect(await name(), isNull);
    });

    test('keeps the dives of a device that has no full copy', () async {
      final tablet = await fleet.device();
      await tablet.run(() async {
        final step = await tablet.service.prepareReplaceJoin();
        await tablet.service.applyReplaceJoin(step.prepared!);
      });
      await tablet.addDive('t');
      await tablet.sync();
      expect(
        (await ownManifest(fleet.store, await tablet.id()))!.baseSeq,
        isNull,
        reason: 'the tablet publishes changes only',
      );
      await browser.sync();
      expect(await browser.dives(), {'a', 'b', 't'});

      await lastCompleteWas(const Duration(days: 22));
      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'a', 'b', 't'});
    });
  });

  group('a re-read that cannot be trusted keeps what is here', () {
    late DateTime last;

    setUp(() async {
      await browser.sync();
      await browser.leaveStrayDive();
      await lastCompleteWas(const Duration(days: 22));
      last = (await browser.lastComplete())!;
    });

    Future<void> expectKept(ViewOnlyBehind behind) async {
      final result = await browser.sync();
      expect(result.behind, behind);
      expect(await browser.dives(), containsAll(['a', 'b', 'stray']));
      expect(await browser.lastComplete(), last, reason: 'not complete');
    }

    test('when a device\'s copy is incomplete', () async {
      await removeParts(phone);
      await expectKept(ViewOnlyBehind.incomplete);
    });

    test('when a manifest is damaged', () async {
      await fleet.store.uploadFile(
        Uint8List.fromList(utf8.encode('{broken')),
        ChangesetLogLayout.manifestName('tablet-1'),
      );
      await expectKept(ViewOnlyBehind.incomplete);
    });

    test('when a device publishes from a newer version', () async {
      await restampPeerSchemaVersion(
        fleet.store,
        await phone.id(),
        schemaVersion: AppDatabase.currentSchemaVersion + 1,
      );
      await expectKept(ViewOnlyBehind.newerVersion);
    });

    test('but still shows what the other devices add', () async {
      final tablet = await fleet.device();
      await tablet.addDive('t');
      await tablet.sync();
      await removeParts(phone);

      await expectKept(ViewOnlyBehind.incomplete);

      expect(await browser.dives(), contains('t'));
    });

    test('when one record cannot be applied, and undoes the rest', () async {
      await browser.run(
        () => trustedWrites(
          TrustedWriter.sync,
          () => browser.db.customStatement(
            'CREATE TRIGGER refuse_b BEFORE INSERT ON dives '
            "WHEN NEW.id = 'b' BEGIN SELECT RAISE(ABORT, 'refused'); END",
          ),
        ),
      );
      await phone.addDive('c');
      await phone.sync();

      final result = await browser.sync();

      expect(result.behind, ViewOnlyBehind.incomplete);
      // 'stray' shows the emptied library was put back, 'b' that the one
      // refused is still the old row.
      expect(await browser.dives(), containsAll(['a', 'b', 'stray']));
      expect(await browser.lastComplete(), last, reason: 'not complete');

      await browser.db.customStatement('DROP TRIGGER refuse_b');
      expectUpToDate(await browser.sync());
      expect(await browser.dives(), {'a', 'b', 'c'});
    });

    test('and downloads no full copy when files are missing', () async {
      final tablet = await fleet.device();
      await tablet.addDive('t');
      await tablet.publishFullCopy();
      await lastCompleteWas(const Duration(days: 1));
      await browser.sync();
      await lastCompleteWas(const Duration(days: 22));
      last = (await browser.lastComplete())!;
      await removeParts(phone);
      fleet.store.resetDownloadLog();

      await expectKept(ViewOnlyBehind.incomplete);

      expect(
        fleet.store.downloadedNames.where((n) => n.contains('.base.')),
        isEmpty,
      );
    });

    test('and reads nothing in part when changes were missed', () async {
      await lastCompleteWas(const Duration(days: 1));
      last = (await browser.lastComplete())!;
      await phone.addDive('d');
      await phone.sync();
      await phone.addDive('e');
      await phone.sync();
      final broken = await fleet.store.uploadFile(
        Uint8List.fromList(utf8.encode('{broken')),
        ChangesetLogLayout.manifestName('tablet-1'),
      );
      await expectKept(ViewOnlyBehind.incomplete);
      await fleet.store.deleteFile(broken.fileId);

      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {
        'a',
        'b',
        'd',
        'e',
      }, reason: 'the miss was still known, so the whole library was read');
    });

    test('and it tries again at the next update', () async {
      final parts = {
        for (final f in await fleet.store.listFiles())
          if (f.name.contains('.base.'))
            f.name: await fleet.store.downloadFile(f.id),
      };
      await removeParts(phone);
      await expectKept(ViewOnlyBehind.incomplete);
      for (final MapEntry(key: name, value: bytes) in parts.entries) {
        await fleet.store.uploadFile(bytes, name);
      }

      expectUpToDate(await browser.sync());
      expect(await browser.dives(), {'a', 'b'});
    });
  });

  group('a library that would be refused is not downloaded', () {
    late LibraryEpochStore memory;
    late FleetDevice reader;
    late FleetDevice laptop;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      memory = LibraryEpochStore(await SharedPreferences.getInstance());
      // After the phone, so the phone's full copy would be fetched first.
      laptop = await fleet.device();
      await laptop.addDive('l');
      await laptop.publishFullCopy();
      reader = await fleet.browser(memory: memory);
      expectUpToDate(await reader.sync());
      await lastCompleteWas(const Duration(days: 22), of: reader);
      fleet.store.resetDownloadLog();
    });

    Iterable<String> fullCopies() =>
        fleet.store.downloadedNames.where((n) => n.contains('.base.'));

    /// Damages the laptop's full copy; the result puts it right again.
    Future<Future<void> Function()> damageLaptop() async {
      final id = await laptop.id();
      final part = (await fleet.store.listFiles()).firstWhere(
        (f) => f.name.contains(id) && f.name.contains('.base.'),
      );
      final bytes = await fleet.store.downloadFile(part.id);
      await fleet.store.uploadFile(
        Uint8List.fromList(utf8.encode('damaged')),
        part.name,
      );
      fleet.store.resetDownloadLog();
      return () => fleet.store.uploadFile(bytes, part.name);
    }

    test('when a device publishes from a newer version', () async {
      await restampPeerSchemaVersion(
        fleet.store,
        await laptop.id(),
        schemaVersion: AppDatabase.currentSchemaVersion + 1,
      );
      fleet.store.resetDownloadLog();

      final result = await reader.sync();

      expect(result.behind, ViewOnlyBehind.newerVersion);
      expect(result.newerSchemaPeerDeviceIds, {await laptop.id()});
      expect(fullCopies(), isEmpty);
    });

    test('twice while the same files are damaged', () async {
      final repair = await damageLaptop();
      expect((await reader.sync()).behind, ViewOnlyBehind.incomplete);
      final id = await laptop.id();
      expect(
        fullCopies().where((n) => n.contains(id)),
        isNotEmpty,
        reason: 'read once to find out',
      );
      await phone.addDive('c');
      await phone.sync();
      fleet.store.resetDownloadLog();

      expect((await reader.sync()).behind, ViewOnlyBehind.incomplete);

      expect(fullCopies().where((n) => n.contains(id)), isEmpty);
      expect(await reader.dives(), contains('c'));

      await repair();
      expectUpToDate(await reader.sync());
      expect(await reader.dives(), {'a', 'b', 'c', 'l'});
      expect(memory.refusedRead, isNull);
    });

    test('until the device publishes a full copy that is whole', () async {
      await damageLaptop();
      await reader.sync();
      await laptop.publishFullCopy();

      expectUpToDate(await reader.sync());
    });

    test('for a day at most', () async {
      await damageLaptop();
      await reader.sync();
      await memory.setRefusedRead((
        at: DateTime.now().subtract(const Duration(hours: 25)),
        files: memory.refusedRead!.files,
      ));
      fleet.store.resetDownloadLog();

      await reader.sync();

      expect(fullCopies(), isNotEmpty);
    });
  });

  group('a replaced library', () {
    test('is taken without asking', () async {
      await browser.sync();
      final tablet = await fleet.device();
      await tablet.addDive('new');
      await tablet.publishFullCopy(epochId: 'e1');
      await writeMarker('e1');

      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'new'});
    });

    test('that cannot be read yet leaves the old one on screen', () async {
      await browser.sync();
      await writeMarker('e1');

      final result = await browser.sync();

      expect(result.behind, ViewOnlyBehind.incomplete);
      expect(await browser.dives(), {'a', 'b'});
    });

    test('at first contact, only the new library arrives', () async {
      final tablet = await fleet.device();
      await tablet.addDive('new');
      await tablet.publishFullCopy(epochId: 'e1');
      await writeMarker('e1');

      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'new'});
    });

    test('whose marker went missing is read on, and not repaired', () async {
      final tablet = await fleet.device();
      await tablet.addDive('new');
      await tablet.publishFullCopy(epochId: 'e1');
      await writeMarker('e1');
      await browser.sync();
      await fleet.store.deleteFile(
        (await fleet.store.listFiles(
          namePattern: libraryEpochFileName,
        )).single.id,
      );

      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'new'});
    });
  });

  // As after the browser's Google client id changed to one of another project
  // (issue #4167), which opens another library.
  group('another library, its sync records dropped,', () {
    Future<void> openAnother() async {
      await browser.run(
        () => SyncRepository().retireCursor(fleet.store.providerId),
      );
      for (final f in await fleet.store.listFiles()) {
        await fleet.store.deleteFile(f.id);
      }
    }

    test('takes the place of the old one', () async {
      await browser.sync();
      await openAnother();
      final tablet = await fleet.device();
      await tablet.addDive('new');
      await tablet.sync();

      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'new'});
    });

    test('also when the first update never finished', () async {
      final tablet = await fleet.device();
      await tablet.addDive('t');
      await tablet.publishFullCopy();
      await removeParts(tablet);
      await browser.sync();
      expect(await browser.lastComplete(), isNull);
      await openAnother();
      final laptop = await fleet.device();
      await laptop.addDive('new');
      await laptop.sync();

      expectUpToDate(await browser.sync());

      expect(await browser.dives(), {'new'});
    });

    test('leaves the old one on screen until it can be read', () async {
      await browser.sync();
      await openAnother();
      final tablet = await fleet.device();
      await tablet.addDive('new');
      await tablet.publishFullCopy();
      await removeParts(tablet);

      final result = await browser.sync();

      expect(result.behind, ViewOnlyBehind.incomplete);
      expect(await browser.dives(), {'a', 'b'});
    });
  });

  test('a locked library asks for the passphrase', () async {
    await fleet.store.uploadFile(
      await SyncEnvelope.seal(
        plaintext: Uint8List.fromList(utf8.encode('{}')),
        dataKey: SecretKey(List<int>.generate(32, (i) => i)),
        libraryKeyId: '8f14e45f-ceea-467f-ab37-a10a8d5f4c11',
        filename: libraryEpochFileName,
      ),
      libraryEpochFileName,
    );

    final result = await browser.sync();

    expect(result.status, SyncResultStatus.awaitingPassphrase);
    expect(await browser.dives(), isEmpty);
  });

  test('a library locked after the first update asks for the passphrase, and '
      'stays on screen', () async {
    await browser.sync();
    final name = ChangesetLogLayout.manifestName(await phone.id());
    await fleet.store.uploadFile(
      await SyncEnvelope.seal(
        plaintext: Uint8List.fromList(utf8.encode('{}')),
        dataKey: SecretKey(List<int>.generate(32, (i) => i)),
        libraryKeyId: '8f14e45f-ceea-467f-ab37-a10a8d5f4c11',
        filename: name,
      ),
      name,
    );

    final result = await browser.sync();

    expect(result.status, SyncResultStatus.awaitingPassphrase);
    expect(await browser.dives(), {'a', 'b'});
  });

  test('a damaged library marker keeps what is here', () async {
    await browser.sync();
    final last = await browser.lastComplete();
    await fleet.store.uploadFile(
      Uint8List.fromList(utf8.encode('{broken')),
      libraryEpochFileName,
    );
    await phone.addDive('c');

    final result = await browser.sync();

    expect(result.behind, ViewOnlyBehind.incomplete);
    expect(await browser.dives(), {'a', 'b'});
    expect(await browser.lastComplete(), last);
  });

  test('the store\'s copy wins over a later save made here', () async {
    await browser.sync();
    await phone.note('a', 'From the phone', at: DateTime.now());
    await browser.run(
      () => trustedWrites(TrustedWriter.computedResult, () async {
        await browser.db.customStatement("UPDATE dives SET notes = 'Here'");
        await SyncRepository().markRecordPending(
          entityType: 'dives',
          recordId: 'a',
          localUpdatedAt: DateTime.now().millisecondsSinceEpoch + 60000,
        );
      }),
      at: DateTime.now().add(const Duration(hours: 1)),
    );
    await browser.leaveStrayDive();
    await phone.sync();

    await browser.sync();

    expect(await browser.notesOf('a'), 'From the phone');
    expect(await browser.dives(), contains('stray'), reason: 'not a re-read');
  });

  test('two devices that disagree raise no conflict here', () async {
    final tablet = await fleet.device();
    await tablet.sync();
    await browser.sync();
    final now = DateTime.now();
    await phone.deleteDive('a', at: now);
    await tablet.note('a', 'Kept', at: now.add(const Duration(hours: 1)));
    await tablet.publishFullCopy();
    await browser.sync();
    await phone.publishFullCopy();

    final result = await browser.sync();

    expect(result.conflictsFound, 0);
    expect(await browser.run(() => SyncRepository().getConflictCount()), 0);
    expect(await browser.dives(), contains('a'));
    expect(await browser.notesOf('a'), 'Kept');
  });

  test('an update that fails on a replaced service is superseded, not its '
      'failure', () async {
    final cloud = FakeCloudStorageProvider();
    final result = await browser.run(() {
      final stale = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
      );
      stale.setProgressCallback((progress) {
        if (progress.phase != SyncPhase.preparing) return;
        // Credentials settled: another service holds the current sign-in.
        stale.retire();
        cloud.authenticated = false;
      });
      return stale.performSync();
    });

    expect(result.superseded, isTrue);
    expect(result.status, SyncResultStatus.error);
  });
}
