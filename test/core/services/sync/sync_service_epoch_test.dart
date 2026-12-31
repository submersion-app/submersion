import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/cloud_storage/cloud_storage_provider.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_codec.dart';
import 'package:submersion/core/services/sync/changeset_log/changeset_log_layout.dart';
import 'package:submersion/core/services/sync/changeset_log/peer_cursor_store.dart';
import 'package:submersion/core/services/sync/changeset_log/sync_temp_dir.dart';
import 'package:submersion/core/services/sync/crypto/crypto_errors.dart';
import 'package:submersion/core/services/sync/library_epoch.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/peer_device_name_store.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_initializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/l10n/l10n_extension.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// Coverage for the library epoch protocol on SyncService (restore Replace
/// mode): marker IO, the performSync gate, replace execution, and adoption,
/// all on the per-device changeset-log transport (ssv1.* files).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeCloudStorageProvider cloud;
  late LibraryEpochStore epochStore;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    epochStore = LibraryEpochStore(await SharedPreferences.getInstance());
    cloud = FakeCloudStorageProvider();
  });

  tearDown(() => DatabaseService.instance.resetForTesting());

  SyncService buildService() => SyncService(
    syncRepository: SyncRepository(),
    serializer: SyncDataSerializer(),
    cloudProvider: cloud,
    epochStore: epochStore,
  );

  /// Make a peer's changeset log discoverable under [peerDeviceId], optionally
  /// stamped with [epochId]. Use when a test needs the peer to merely EXIST
  /// (gating / wipe). For a peer whose DATA must be applied, use [seedPeerLog].
  Future<void> seedPeerFile({required String peerDeviceId, String? epochId}) =>
      seedPeerManifest(cloud, peerDeviceId, epochId: epochId);

  group('marker IO', () {
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1,
      deviceId: 'd1',
    );

    test('read returns null when no marker exists', () async {
      final service = buildService();
      expect(await service.readLibraryEpochMarker(cloud), isNull);
    });

    test('write then read round-trips', () async {
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final read = await service.readLibraryEpochMarker(cloud);
      expect(read?.epochId, 'e1');
    });

    test('marker file is invisible to changeset-log discovery', () async {
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final files = await cloud.listFiles(
        namePattern: ChangesetLogLayout.prefix,
      );
      expect(files.where((f) => f.name == libraryEpochFileName), isEmpty);
    });

    test('corrupt marker throws (read failure, not absence)', () async {
      await cloud.uploadFile(
        Uint8List.fromList(utf8.encode('not json')),
        libraryEpochFileName,
      );
      final service = buildService();
      expect(
        () => service.readLibraryEpochMarker(cloud),
        throwsA(isA<FormatException>()),
      );
    });

    // The marker listing is a sync's first cloud request, so it also pays for
    // the provider's cold start (an OAuth token refresh, the sync-folder
    // lookup). The HTTP layer alone allows 15 s to connect, so a cap below
    // that fails a slow but working connection (issue #2332).
    test('read waits out a slow first listing', () {
      final slow = _SlowEpochListCloud(const Duration(seconds: 20));
      fakeAsync((async) {
        slow.uploadFile(
          Uint8List.fromList(utf8.encode(jsonEncode(marker.toJson()))),
          libraryEpochFileName,
        );
        async.flushMicrotasks();

        LibraryEpochMarker? read;
        Object? error;
        buildService()
            .readLibraryEpochMarker(slow)
            .then(
              (m) {
                read = m;
              },
              onError: (Object e) {
                error = e;
              },
            );
        async.elapse(const Duration(seconds: 21));

        expect(error, isNull);
        expect(read?.epochId, 'e1');
      });
    });
  });

  group('executeLibraryReplace', () {
    const marker = LibraryEpochMarker(
      epochId: 'new-epoch',
      replacedAt: 1,
      deviceId: 'replacer',
    );

    test('a refused cloud call reports the account', () async {
      await epochStore.setPendingReplace(marker);
      cloud
        ..failLists = true
        ..readException = const CloudAccessRefusedException('refused');

      final result = await buildService().executeLibraryReplace(marker);

      expect(result.status, SyncResultStatus.authError);
      expect(result.accessRefused, isTrue);
      expect(result.message, 'refused');
    });

    test('wipes sync files, writes marker before wipe, publishes a stamped '
        'base, commits epoch', () async {
      // A local dive so the replace has a library to publish as the new base.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'keep-dive'),
      );
      // Seed a peer changeset log and a stray legacy file; both must be wiped.
      await seedPeerFile(peerDeviceId: 'peer-1');
      await cloud.uploadFile(
        Uint8List.fromList(utf8.encode('{"version":1}')),
        CloudStorageProviderMixin.canonicalSyncFileName,
      );
      await epochStore.setPendingReplace(marker);
      cloud.operationLog.clear();

      final service = buildService();
      final result = await service.executeLibraryReplace(marker);

      expect(result.isSuccess, isTrue);
      // Marker upload happens before any sync-file delete.
      final markerIdx = cloud.operationLog.indexWhere(
        (op) => op == 'upload:$libraryEpochFileName',
      );
      final firstDeleteIdx = cloud.operationLog.indexWhere(
        (op) => op.startsWith('delete:'),
      );
      expect(markerIdx, isNonNegative);
      expect(firstDeleteIdx, isNonNegative);
      expect(markerIdx, lessThan(firstDeleteIdx));

      // The peer's log and the legacy file are gone; our stamped base exists.
      expect(await hasPublishedLog(cloud, 'peer-1'), isFalse);
      expect(
        await cloud.fileExists(CloudStorageProviderMixin.canonicalSyncFileName),
        isFalse,
      );
      final deviceId = await SyncRepository().getDeviceId();
      expect((await ownManifest(cloud, deviceId))?.epochId, 'new-epoch');
      expect((await cloudBasePayload(cloud, deviceId))?.epochId, 'new-epoch');

      // Epoch committed to both anchors; intent cleared; lastSync set.
      expect(await SyncRepository().getLastAcceptedEpochId(), 'new-epoch');
      expect(epochStore.lastAcceptedEpochId, 'new-epoch');
      expect(epochStore.pendingReplace, isNull);
      expect(await SyncRepository().getLastSyncTime(), isNotNull);
    });

    test('upload failure keeps the pending intent for retry', () async {
      await epochStore.setPendingReplace(marker);
      cloud.failUploads = true;

      final service = buildService();
      final result = await service.executeLibraryReplace(marker);

      expect(result.isSuccess, isFalse);
      expect(epochStore.pendingReplace?.epochId, 'new-epoch');
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
    });
  });

  group('performSync epoch gating', () {
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1,
      deviceId: 'replacer',
    );

    test('pending intent executes the replace instead of merging', () async {
      await seedPeerFile(peerDeviceId: 'peer-1');
      await epochStore.setPendingReplace(marker);

      final result = await buildService().performSync();

      expect(result.isSuccess, isTrue);
      expect(epochStore.pendingReplace, isNull);
      expect(await SyncRepository().getLastAcceptedEpochId(), 'e1');
      // The peer log was wiped, not merged.
      expect(await hasPublishedLog(cloud, 'peer-1'), isFalse);
    });

    test(
      'no marker + no accepted epoch behaves as legacy (normal sync)',
      () async {
        final result = await buildService().performSync();
        expect(result.isSuccess, isTrue);
        expect(result.status, isNot(SyncResultStatus.awaitingAdoption));
      },
    );

    test(
      'marker matching accepted epoch proceeds and ignores stale-epoch data',
      () async {
        // A current-epoch peer carries fresh-dive; a stale (unstamped) peer
        // carries stale-dive. Only the current-epoch data may be merged.
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'fresh-dive', diveNumber: 1),
        );
        await seedPeerLog(cloud, 'fresh-peer', epochId: 'e1');
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'stale-dive', diveNumber: 2),
        );
        await seedPeerLog(cloud, 'stale-peer'); // no epoch -> stale

        final service = buildService();
        await service.writeLibraryEpochMarker(cloud, marker);
        await SyncRepository().setLastAcceptedEpochId('e1');
        await epochStore.setLastAccepted(marker);

        final result = await service.performSync();

        expect(result.isSuccess, isTrue);
        expect(
          await DiveRepository().getDiveById('fresh-dive'),
          isNotNull,
          reason: 'current-epoch peer data is merged',
        );
        expect(
          await DiveRepository().getDiveById('stale-dive'),
          isNull,
          reason: 'a stale-epoch peer is inert and must not leak back in',
        );
      },
    );

    test('marker mismatch halts before merge or upload', () async {
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      // This device never accepted e1.
      await seedPeerFile(peerDeviceId: 'peer-1', epochId: 'e1');
      cloud.operationLog.clear();

      final result = await service.performSync();

      expect(result.status, SyncResultStatus.awaitingAdoption);
      expect(result.replaceMarker?.epochId, 'e1');
      // No upload of our own file happened.
      expect(
        cloud.operationLog.where((op) => op.startsWith('upload:')),
        isEmpty,
      );
    });

    test('missing marker with accepted epoch self-heals the marker', () async {
      await SyncRepository().setLastAcceptedEpochId('e1');
      await epochStore.setLastAccepted(marker);

      final service = buildService();
      final result = await service.performSync();

      expect(result.isSuccess, isTrue);
      expect((await service.readLibraryEpochMarker(cloud))?.epochId, 'e1');
    });

    test(
      'missing marker with an unprovable epoch drops back to pre-epoch',
      () async {
        // No marker in the cloud AND no mirror to re-write one from: this
        // device holds an epoch it can neither prove nor republish. Staying on
        // it fences off every peer permanently while the peers (all on the
        // pre-epoch world) merge us happily -- sync silently goes one-way.
        // A missing marker means the fence is already gone fleet-wide, so the
        // only safe move is to rejoin the pre-epoch world.
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'peer-dive', diveNumber: 1),
        );
        await seedPeerLog(cloud, 'peer-1'); // unstamped, as a pre-epoch peer is
        await SyncRepository().setLastAcceptedEpochId('e1');
        // Deliberately no epochStore.setLastAccepted: the mirror is gone.

        final result = await buildService().performSync();

        expect(result.isSuccess, isTrue);
        expect(result.skippedPeerDeviceIds, isEmpty);
        expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
        expect(
          await DiveRepository().getDiveById('peer-dive'),
          isNotNull,
          reason: 'an unprovable epoch must not fence off every peer',
        );
      },
    );

    test('unreadable marker fails the sync closed', () async {
      await cloud.uploadFile(
        Uint8List.fromList(utf8.encode('not json')),
        libraryEpochFileName,
      );
      final result = await buildService().performSync();
      expect(result.status, SyncResultStatus.error);
      expect(
        result.message,
        l10nForLocaleTag('en').settings_cloudSync_result_epochMarkerUnreadable,
      );
    });

    // The marker read is the first real cloud request of a sync, so it is
    // where a dead connection or an expired sign-in shows up first. Those
    // must still halt the sync, but under their own message: blaming the
    // marker sends the user hunting for a corrupt file that does not exist
    // (issue #2332).
    test('a refused read returns authError with its message', () async {
      cloud = _EpochListFailCloud(
        const CloudAccessRefusedException('Dropbox authorization expired.'),
      );
      cloud.operationLog.clear();

      final result = await buildService().performSync();

      expect(result.status, SyncResultStatus.authError);
      expect(result.message, 'Dropbox authorization expired.');
    });

    test('a cloud error reading the marker halts with the provider message, '
        'not an unreadable marker', () async {
      cloud = _EpochListFailCloud(
        const CloudStorageException(
          'Google Drive sign-in expired. Please sign in again.',
        ),
      );
      cloud.operationLog.clear();

      final result = await buildService().performSync();

      expect(result.status, SyncResultStatus.networkError);
      expect(
        result.message,
        'Google Drive sign-in expired. Please sign in again.',
      );
      expect(
        cloud.operationLog.where((op) => op.startsWith('upload:')),
        isEmpty,
        reason: 'the gate still fails closed',
      );
    });

    // Providers put their own HTTP deadlines on every request and report a
    // miss the way they report any failure, as a CloudStorageException
    // around the TimeoutException. It is still a timeout and must read as
    // one, not as "List files failed: TimeoutException after ..." (#2332).
    test('a provider error caused by a timeout halts as a timeout', () async {
      cloud = _EpochListFailCloud(
        CloudStorageException(
          'List files failed: TimeoutException after 0:00:30.000000',
          TimeoutException('response'),
        ),
      );

      final result = await buildService().performSync();

      expect(result.status, SyncResultStatus.networkError);
      expect(
        result.message,
        l10nForLocaleTag('en').settings_cloudSync_result_timedOut,
      );
    });

    test('a timed-out marker read halts as a timeout, '
        'not an unreadable marker', () async {
      cloud = _EpochListFailCloud(TimeoutException('epoch list'));
      cloud.operationLog.clear();
      final logged = <String>[];
      final subscription = LoggerService.logStream.listen(
        (e) => logged.add(e.message),
      );
      addTearDown(subscription.cancel);

      final result = await buildService().performSync();
      await pumpEventQueue();

      expect(
        logged,
        contains(allOf(contains('Sync timed out'), contains('epoch list'))),
        reason: 'the log says which call timed out (#6290)',
      );

      expect(result.status, SyncResultStatus.networkError);
      expect(
        result.message,
        l10nForLocaleTag('en').settings_cloudSync_result_timedOut,
      );
      expect(
        cloud.operationLog.where((op) => op.startsWith('upload:')),
        isEmpty,
        reason: 'the gate still fails closed',
      );
    });
  });

  group('adoptReplacedLibrary', () {
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1,
      deviceId: 'replacer',
    );

    test('a refused cloud call reports the account', () async {
      cloud
        ..failLists = true
        ..readException = const CloudAccessRefusedException('refused');

      final result = await buildService().adoptReplacedLibrary();

      expect(result.status, SyncResultStatus.authError);
      expect(result.accessRefused, isTrue);
      expect(result.message, 'refused');
    });

    test('aborts when a current-epoch replace is still uploading', () async {
      final service = buildService();
      // FRESH marker, no base landed yet: a replace in flight. Adopt must
      // wait, not wipe local to empty (and not mistake it for orphaned).
      await service.writeLibraryEpochMarker(
        cloud,
        LibraryEpochMarker(
          epochId: 'e1',
          replacedAt: DateTime.now().millisecondsSinceEpoch,
          deviceId: 'replacer',
        ),
      );
      final result = await service.adoptReplacedLibrary();
      expect(result.isSuccess, isFalse);
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
    });

    test('adopt never records this device as its own peer', () async {
      // Unlike a pull, the adopt scan reads every manifest in the folder,
      // and this device's own is one of them. PeerDeviceNameStore documents
      // that this device is never in the map, so anything listing it would
      // otherwise show the device as a peer of itself.
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final names = PeerDeviceNameStore(await SharedPreferences.getInstance());
      addTearDown(names.dispose);
      final service = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
        epochStore: epochStore,
        peerNames: names,
      );

      // Publish, so this device has a manifest in the folder, and give it a
      // name worth recording. It needs something of its own to publish.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'mine-1'),
      );
      expect((await service.performSync()).isSuccess, isTrue);
      final me = await SyncRepository().getDeviceId();
      await restampPeerDeviceName(cloud, me, deviceName: "Eric's MacBook");
      await service.writeLibraryEpochMarker(cloud, marker);

      await service.adoptReplacedLibrary();

      expect(names.nameFor(me), isNull);
      expect(names.all().keys, isNot(contains(me)));
    });

    test(
      'adopt re-establishes from local when the marked library is unreadable',
      () async {
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'mine-1'),
        );
        final service = buildService();
        await service.writeLibraryEpochMarker(
          cloud,
          const LibraryEpochMarker(
            epochId: 'stale',
            replacedAt: 1,
            deviceId: 'old',
          ),
        );
        // Only old-format data on the backend (a pre-changeset app version).
        await cloud.uploadFile(
          Uint8List.fromList(utf8.encode('{"version":1}')),
          '${CloudStorageProviderMixin.syncFilePrefix}old-device'
          '${CloudStorageProviderMixin.syncFileExtension}',
        );

        final result = await service.adoptReplacedLibrary();

        expect(result.isSuccess, isTrue);
        expect(await SyncRepository().getLastAcceptedEpochId(), 'stale');
        // The local library is retained (not wiped to match a missing cloud).
        expect(
          await SyncDataSerializer().fetchRecord('dives', 'mine-1'),
          isNotNull,
        );
      },
    );

    test(
      'applies the restored library wholesale and commits the epoch',
      () async {
        final serializer = SyncDataSerializer();

        // The replacer's current-epoch log carries 'cloud-dive'; after the
        // seed (which resets the DB) the local library holds only
        // 'local-only-dive'. Adoption must converge to the cloud library.
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'cloud-dive', maxDepth: 20),
        );
        await seedPeerLog(cloud, 'replacer', epochId: 'e1');
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'local-only-dive', maxDepth: 30),
        );

        final service = buildService();
        await service.writeLibraryEpochMarker(cloud, marker);

        final result = await service.adoptReplacedLibrary();

        expect(result.isSuccess, isTrue);
        expect(await SyncRepository().getLastAcceptedEpochId(), 'e1');
        expect(epochStore.lastAcceptedEpochId, 'e1');
        // Local-only row is gone; cloud row is present.
        expect(
          await serializer.fetchRecord('dives', 'local-only-dive'),
          isNull,
        );
        expect(await serializer.fetchRecord('dives', 'cloud-dive'), isNotNull);
      },
    );

    test('an adopted dive without its data source gets one', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive').copyWith(
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 0),
            DiveProfilePoint(timestamp: 60, depth: 18),
          ],
        ),
      );
      await DatabaseService.instance.database.customStatement(
        'DELETE FROM dive_data_sources',
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      expect((await service.adoptReplacedLibrary()).isSuccess, isTrue);

      final db = DatabaseService.instance.database;
      expect((await db.select(db.diveDataSources).get()).map((s) => s.diveId), [
        'cloud-dive',
      ]);
      expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);
    });

    test('a joined library is left to the next open to repair', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'peer');
      final service = buildService();
      final step = await service.prepareReplaceJoin();
      final db = DatabaseService.instance.database;

      // The mark goes with the rows: a join that fails leaves neither.
      await expectLater(
        service.applyReplaceJoin(
          step.prepared!,
          afterApplyForTest: () => throw StateError('interrupted'),
        ),
        throwsStateError,
      );
      expect((await OpenCheckStore.read(db)).repairsOwed, isFalse);

      final again = await service.prepareReplaceJoin();
      await service.applyReplaceJoin(again.prepared!);
      expect((await OpenCheckStore.read(db)).repairsOwed, isTrue);
    });

    test(
      'adoption records peer cursors so the next sync does not re-pull the base',
      () async {
        // seedPeerLog publishes 'replacer' as a base at seq 1 (no changesets).
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'cloud-dive'),
        );
        await seedPeerLog(cloud, 'replacer', epochId: 'e1');
        final service = buildService();
        await service.writeLibraryEpochMarker(cloud, marker);

        await service.adoptReplacedLibrary();

        // resetSyncState wipes cursors; without recording what adopt applied,
        // the next sync cold-starts and re-downloads the whole adopted base.
        final cursor = await PeerCursorStore(
          DatabaseService.instance.database,
        ).get('replacer', cloud.providerId);
        expect(
          cursor,
          isNotNull,
          reason: 'adopt must record the replacer cursor',
        );
        expect(cursor!.lastSeqApplied, 1);
        expect(cursor.baseSeqApplied, 1);
      },
    );

    /// Publishes [dive] as 'replacer's changeset at seq 2, on top of a seeded
    /// base, with a head that claims it. [checksum] replaces the real one, for
    /// a test of a changeset that fails it.
    Future<void> seedChangesetAfterBase(
      Map<String, dynamic> dive, {
      String? checksum,
    }) async {
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final folder = await cloud.getOrCreateSyncFolder();
      final data = SyncData(dives: [dive]);
      await cloud.uploadFile(
        await const ChangesetCodec().encodeChangeset(
          SyncPayload(
            version: syncFormatVersion,
            exportedAt: 1,
            deviceId: 'replacer',
            checksum: checksum ?? SyncDataSerializer.checksumOf(data),
            data: data,
            deletions: const {},
            seq: 2,
          ),
        ),
        ChangesetLogLayout.changesetName('replacer', 2),
        folderId: folder,
      );
      final manifest = (await ownManifest(cloud, 'replacer'))!;
      final manifestJson =
          jsonDecode(utf8.decode(manifest.toBytes())) as Map<String, dynamic>;
      await cloud.uploadFile(
        Uint8List.fromList(
          utf8.encode(jsonEncode({...manifestJson, 'headSeq': 2})),
        ),
        ChangesetLogLayout.manifestName('replacer'),
        folderId: folder,
      );
    }

    test('adoption applies a changeset published after the base', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      final row = await SyncDataSerializer().fetchRecord('dives', 'cloud-dive');
      await seedChangesetAfterBase({...row!, 'id': 'later'});
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      await service.adoptReplacedLibrary();

      final cursor = await PeerCursorStore(
        DatabaseService.instance.database,
      ).get('replacer', cloud.providerId);
      expect(cursor!.lastSeqApplied, 2);
      expect(
        await SyncDataSerializer().fetchRecord('dives', 'later'),
        isNotNull,
      );
    });

    test('adoption stops at a changeset that fails its checksum', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      final row = await SyncDataSerializer().fetchRecord('dives', 'cloud-dive');
      // A whole row and a head that claims it, so only the checksum can
      // refuse it.
      await seedChangesetAfterBase({
        ...row!,
        'id': 'injected',
      }, checksum: 'not the checksum');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      await service.adoptReplacedLibrary();

      final cursor = await PeerCursorStore(
        DatabaseService.instance.database,
      ).get('replacer', cloud.providerId);
      expect(cursor!.lastSeqApplied, 1);
      expect(
        await SyncDataSerializer().fetchRecord('dives', 'injected'),
        isNull,
      );
    });

    test('adoption stops at a changeset whose envelope is corrupt', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      final row = await SyncDataSerializer().fetchRecord('dives', 'cloud-dive');
      await seedChangesetAfterBase({...row!, 'id': 'sealed'});
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final changeset = ChangesetLogLayout.changesetName('replacer', 2);
      cloud
        ..failDownloadsWhere = ((id) => id.endsWith(changeset))
        ..downloadFailure = const EnvelopeCorruptException('bad tag');

      final result = await service.adoptReplacedLibrary();

      // Held in the cloud but unusable here, as a failed checksum is, so the
      // library is adopted up to it and pull retries from there.
      expect(result.isSuccess, isTrue);
      final cursor = await PeerCursorStore(
        DatabaseService.instance.database,
      ).get('replacer', cloud.providerId);
      expect(cursor!.lastSeqApplied, 1);
      expect(await SyncDataSerializer().fetchRecord('dives', 'sealed'), isNull);
    });

    test('a dropped connection reports failure and recovers nothing', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'peer-1', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'mine-1', diveNumber: 2),
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      cloud.failDownloadsWhere = (id) => id.contains('.base.');

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isFalse);
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
      expect(await service.readLibraryEpochMarker(cloud), isNotNull);
      expect(
        await SyncDataSerializer().fetchRecord('dives', 'mine-1'),
        isNotNull,
      );
    });

    test('a dropped manifest read does not read as no library', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'peer-1', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'mine-1', diveNumber: 2),
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final manifest = ChangesetLogLayout.manifestName('peer-1');
      cloud.failDownloadsWhere = (id) => id.endsWith(manifest);

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isFalse);
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
    });

    test('a dropped manifest read wipes nothing from the cloud', () async {
      // Past its grace window, an epoch with no readable library gets every
      // sync file deleted and rebuilt from this device. A read that failed is
      // not evidence of that.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'peer-1', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final manifest = ChangesetLogLayout.manifestName('peer-1');
      cloud.failDownloadsWhere = (id) => id.endsWith(manifest);

      final interrupted = await service.performSync();

      expect(interrupted.isSuccess, isFalse);
      expect([
        for (final f in await cloud.listFiles()) f.name,
      ], contains(manifest));
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);

      cloud.failDownloadsWhere = null;
      final retried = await service.performSync();

      expect(retried.status, SyncResultStatus.awaitingAdoption);
    });

    for (final (name, failure) in <(String, Object)>[
      ('a tampered', const EnvelopeCorruptException('bad tag')),
      ('a locked', const SyncEncryptionRequired(message: 'other key')),
    ]) {
      test('$name manifest counts as no readable library', () async {
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
        );
        await seedPeerLog(cloud, 'peer-1', epochId: 'e1');
        final service = buildService();
        await service.writeLibraryEpochMarker(cloud, marker);
        final manifest = ChangesetLogLayout.manifestName('peer-1');
        cloud
          ..failDownloadsWhere = ((id) => id.endsWith(manifest))
          ..downloadFailure = failure;

        final result = await service.adoptReplacedLibrary();

        // Held in the cloud but unusable here, unlike a read that failed: the
        // answer is "no library this device can read", so recovery runs.
        expect(result.isSuccess, isTrue);
        expect(await SyncRepository().getLastAcceptedEpochId(), 'e1');
      });
    }

    test('a corrupt manifest still counts as no readable library', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'mine-1', diveNumber: 1),
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      await cloud.uploadFile(
        Uint8List.fromList(utf8.encode('not json')),
        ChangesetLogLayout.manifestName('peer-1'),
      );

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isTrue);
      expect(await SyncRepository().getLastAcceptedEpochId(), 'e1');
    });

    test('a device that cannot be fetched aborts the whole refill', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'fetch-peer-1', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-2', diveNumber: 2),
      );
      await seedPeerLog(cloud, 'fetch-peer-2', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'mine-1', diveNumber: 3),
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      // Whichever device comes second, so the first has a temp file by then.
      final fetched = <String?>{};
      cloud.failDownloadsWhere = (id) {
        if (!id.contains('.base.')) return false;
        fetched.add(ChangesetLogLayout.deviceIdOf(p.basename(id)));
        return fetched.length > 1;
      };
      final tempDir = await resolveSyncTempDir();
      List<String> leftovers() => [
        for (final f in tempDir.listSync())
          if (p.basename(f.path).startsWith('ssv1_adopt_fetch-peer-')) f.path,
      ];

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isFalse);
      expect(fetched, hasLength(2));
      expect(leftovers(), isEmpty);
      expect(
        await SyncDataSerializer().fetchRecord('dives', 'mine-1'),
        isNotNull,
      );
      expect(await SyncDataSerializer().fetchRecord('dives', 'lib-1'), isNull);
    });

    test('a changeset that cannot be fetched leaves no temp files', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
      );
      await publishOwnLog(cloud, 'cs-peer', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-2', diveNumber: 2),
      );
      await publishOwnLog(cloud, 'cs-peer', epochId: 'e1');
      await tearDownTestDatabase();
      await setUpTestDatabase();
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final names = [for (final f in await cloud.listFiles()) f.name];
      expect(names.where((n) => n.contains('.cs.')), isNotEmpty);
      cloud.failDownloadsWhere = (id) => id.contains('.cs.');
      final tempDir = await resolveSyncTempDir();

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isFalse);
      expect([
        for (final f in tempDir.listSync())
          if (p.basename(f.path).startsWith('ssv1_adopt_cs-peer')) f.path,
      ], isEmpty);
    });

    test('a base gone from the cloud still skips only that device', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-1', diveNumber: 1),
      );
      await seedPeerLog(cloud, 'whole-peer', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'lib-2', diveNumber: 2),
      );
      await seedPeerLog(cloud, 'gone-peer', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      for (final f in await cloud.listFiles(
        namePattern: ChangesetLogLayout.prefix,
      )) {
        if (f.name.contains('gone-peer') && f.name.contains('.base.')) {
          await cloud.deleteFile(f.id);
        }
      }

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isTrue);
      expect(
        await SyncDataSerializer().fetchRecord('dives', 'lib-1'),
        isNotNull,
      );
    });

    test('the sync after adoption does not re-apply the adopted base', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      await service.adoptReplacedLibrary();

      // The cursor adopt recorded makes the follow-up pull skip 'replacer', so
      // nothing is re-applied. Without the fix this cold-started and re-pulled
      // the entire adopted base.
      final result = await service.performSync();
      expect(result.isSuccess, isTrue);
      expect(
        result.recordsSynced,
        0,
        reason: 'the base just adopted must not be re-pulled',
      );
    });

    test(
      'after adoption with no local changes, performSync defers the self-base '
      'publish',
      () async {
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'cloud-dive'),
        );
        await seedPeerLog(cloud, 'replacer', epochId: 'e1');
        final service = buildService();
        await service.writeLibraryEpochMarker(cloud, marker);
        await service.adoptReplacedLibrary();

        final result = await service.performSync();

        // The sync itself succeeds (guards against a vacuous pass from an early
        // error): our library == the adopted epoch (already published by
        // 'replacer') and we have no local changes, so re-uploading our own
        // full base would be pure redundancy -- the publish is deferred (no own
        // manifest is written).
        expect(result.isSuccess, isTrue);
        final deviceId = await SyncRepository().getDeviceId();
        expect(await hasPublishedLog(cloud, deviceId), isFalse);
      },
    );

    test('after adoption, a local change publishes a changeset against the '
        'adopted watermark -- NOT a redundant full base', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      await service.adoptReplacedLibrary();

      // A local edit means we now have something of our own to contribute.
      // Publishing it as a full base would re-upload the whole adopted
      // library and force every peer to re-download it -- the post-#450
      // "changes don't show up until the base lands" unreliability. The
      // edit must go out as a small changeset instead.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'my-dive', maxDepth: 42),
      );
      await service.performSync();

      final deviceId = await SyncRepository().getDeviceId();
      expect(await hasPublishedLog(cloud, deviceId), isTrue);
      final manifest = await ownManifest(cloud, deviceId);
      expect(
        manifest!.baseSeq,
        isNull,
        reason:
            'the adopted library is already published by the peers; '
            'only the delta may be uploaded',
      );
      expect(manifest.headSeq, 1);
      expect(manifest.epochId, 'e1');

      final files = await cloud.listFiles(
        namePattern: ChangesetLogLayout.prefix,
      );
      expect(
        files.any(
          (f) =>
              ChangesetLogLayout.deviceIdOf(f.name) == deviceId &&
              ChangesetLogLayout.basePartOf(f.name) != null,
        ),
        isFalse,
        reason: 'no base part may be uploaded on the first post-adopt edit',
      );

      final csFile = files
          .where((f) => f.name == ChangesetLogLayout.changesetName(deviceId, 1))
          .single;
      final payload = (await const ChangesetCodec().decodeVerifiedChangeset(
        await cloud.downloadFile(csFile.id),
      )).payload;
      final diveIds = payload.data.dives.map((d) => d['id']).toSet();
      expect(diveIds.contains('my-dive'), isTrue);
      expect(
        diveIds.contains('cloud-dive'),
        isFalse,
        reason: 'adopted rows sit at or below the watermark',
      );
    });

    test('a deferred sync must not clear pending records that appeared after '
        'the deferral check (the lost-edit race)', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      await service.adoptReplacedLibrary();

      // Emulate an edit landing between the deferral check and the
      // end-of-sync cleanup: the gate cannot see the pending row (the
      // blind repository reports zero), but the row is real in the DB.
      await SyncRepository().markRecordPending(
        entityType: 'dives',
        recordId: 'raced-dive',
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      final racedService = SyncService(
        syncRepository: _GateBlindSyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: cloud,
        epochStore: epochStore,
      );
      final result = await racedService.performSync();

      expect(result.isSuccess, isTrue);
      final deviceId = await SyncRepository().getDeviceId();
      expect(
        await hasPublishedLog(cloud, deviceId),
        isFalse,
        reason: 'the gate saw no changes, so the publish deferred',
      );
      expect(
        await SyncRepository().getPendingCount(),
        1,
        reason:
            'a sync that published nothing must not clear pending '
            'records -- wiping them makes the next sync defer again and '
            'the edit never publishes',
      );
    });

    test('adoption preserves device identity', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final repo = SyncRepository();
      final before = await repo.getDeviceId();
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      await service.adoptReplacedLibrary();
      expect(await repo.getDeviceId(), before);
    });

    test('adoption is idempotent', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      final first = await service.adoptReplacedLibrary();
      final second = await service.adoptReplacedLibrary();
      expect(first.isSuccess, isTrue);
      expect(second.isSuccess, isTrue);
    });

    test('adopt surfaces an error when sync files cannot be listed', () async {
      // Fail the changeset-log listing that adoption depends on.
      final listFail = _SyncListFailCloud(ChangesetLogLayout.prefix);
      final service = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: listFail,
        epochStore: epochStore,
      );
      await service.writeLibraryEpochMarker(listFail, marker);

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isFalse);
      expect(result.message, contains('Failed to adopt'));
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
    });
  });

  group('adoptReplacedLibrary compatibility floor (#1341)', () {
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1,
      deviceId: 'replacer',
    );
    final heldMessage = l10nForLocaleTag(
      'en',
    ).settings_cloudSync_result_cloudLibraryNewerSchema;

    Future<bool> hasDive(String id) async =>
        await SyncDataSerializer().fetchRecord('dives', id) != null;

    /// The replacer's current-epoch log carries 'cloud-dive'; after the seed
    /// (which resets the DB) the local library holds only 'local-only-dive'.
    Future<void> seedReplacerAndLocal() async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'local-only-dive'),
      );
    }

    test('holds, wiping nothing, when the replaced library was published from '
        'a newer schema', () async {
      await seedReplacerAndLocal();
      await restampPeerSchemaVersion(
        cloud,
        'replacer',
        schemaVersion: AppDatabase.currentSchemaVersion + 1,
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      final result = await service.adoptReplacedLibrary();

      expect(result.status, SyncResultStatus.error);
      expect(result.message, heldMessage);
      expect(result.newerSchemaPeerDeviceIds, {'replacer'});
      // Adopt is delete-all-refill, so a held base must leave the local
      // library and the epoch bookkeeping exactly as they were.
      expect(await hasDive('local-only-dive'), isTrue);
      expect(await hasDive('cloud-dive'), isFalse);
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
      expect(epochStore.lastAcceptedEpochId, isNull);
    });

    test('one held base aborts the whole adopt, not just that base', () async {
      // Two epoch devices: 'replacer' on this build, 'newer' ahead of it.
      // Pull may hold one peer and merge the rest because it is additive;
      // adopt may not, because a partial refill drops every row that lives
      // only in the held base.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'cloud-dive'),
      );
      await seedPeerLog(cloud, 'replacer', epochId: 'e1');
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'newer-dive'),
      );
      await seedPeerLog(cloud, 'newer', epochId: 'e1');
      await restampPeerSchemaVersion(
        cloud,
        'newer',
        schemaVersion: AppDatabase.currentSchemaVersion + 1,
      );
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'local-only-dive'),
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      final result = await service.adoptReplacedLibrary();

      expect(result.status, SyncResultStatus.error);
      expect(result.newerSchemaPeerDeviceIds, {'newer'});
      expect(await hasDive('local-only-dive'), isTrue);
      expect(await hasDive('cloud-dive'), isFalse);
      expect(await hasDive('newer-dive'), isFalse);
      expect(await SyncRepository().getLastAcceptedEpochId(), isNull);
    });

    test('a floor at exactly this schema adopts', () async {
      await seedReplacerAndLocal();
      await restampPeerSchemaVersion(
        cloud,
        'replacer',
        schemaVersion: AppDatabase.currentSchemaVersion,
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isTrue);
      expect(result.newerSchemaPeerDeviceIds, isEmpty);
      expect(await hasDive('cloud-dive'), isTrue);
      expect(await hasDive('local-only-dive'), isFalse);
    });

    test('a legacy manifest with no floor adopts', () async {
      await seedReplacerAndLocal();
      await restampPeerSchemaVersion(cloud, 'replacer', schemaVersion: null);
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);

      final result = await service.adoptReplacedLibrary();

      expect(result.isSuccess, isTrue);
      expect(await hasDive('cloud-dive'), isTrue);
    });
  });

  group('failure tolerance', () {
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1,
      deviceId: 'd1',
    );

    test('a failed marker self-heal does not block the sync attempt', () async {
      await SyncRepository().setLastAcceptedEpochId('e1');
      await epochStore.setLastAccepted(marker);
      cloud.failUploads = true; // self-heal rewrite (and any upload) fails

      final result = await buildService().performSync();

      // The gate proceeded as current-epoch; only the upload itself failed.
      expect(result.status, isNot(SyncResultStatus.awaitingAdoption));
    });

    test('a stale-epoch peer is tolerated and left inert', () async {
      final service = buildService();
      await service.writeLibraryEpochMarker(cloud, marker);
      await SyncRepository().setLastAcceptedEpochId('e1');
      await epochStore.setLastAccepted(marker);
      await seedPeerFile(peerDeviceId: 'stale-peer'); // unstamped = stale

      final result = await service.performSync();

      expect(result.isSuccess, isTrue);
      // The reader skips a stale-epoch peer without deleting it; it simply
      // stays in the cloud, inert to every current-epoch device.
      expect(await hasPublishedLog(cloud, 'stale-peer'), isTrue);
    });

    test(
      'replace tolerates per-file delete failures during the wipe',
      () async {
        await seedPeerFile(peerDeviceId: 'peer-1');
        cloud.failDeletes = true;

        final result = await buildService().executeLibraryReplace(marker);

        expect(result.isSuccess, isTrue);
        expect(await SyncRepository().getLastAcceptedEpochId(), 'e1');
      },
    );

    test('replace tolerates a listing failure during the wipe', () async {
      // Fail only the LEGACY wipe listing; the changeset listing the publish
      // needs still works, so the replace completes.
      final listFail = _SyncListFailCloud(
        CloudStorageProviderMixin.syncFileStem,
      );
      final service = SyncService(
        syncRepository: SyncRepository(),
        serializer: SyncDataSerializer(),
        cloudProvider: listFail,
        epochStore: epochStore,
      );

      final result = await service.executeLibraryReplace(marker);

      expect(result.isSuccess, isTrue);
      expect(epochStore.lastAcceptedEpochId, 'e1');
    });

    test(
      'replace records the upload nonce when an initializer is wired',
      () async {
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'd-replace'),
        );
        final initializer = SyncInitializer(
          syncRepository: SyncRepository(),
          prefs: await SharedPreferences.getInstance(),
        );
        final service = SyncService(
          syncRepository: SyncRepository(),
          serializer: SyncDataSerializer(),
          cloudProvider: cloud,
          syncInitializer: initializer,
          epochStore: epochStore,
        );

        final result = await service.executeLibraryReplace(marker);

        expect(result.isSuccess, isTrue);
        final deviceId = await SyncRepository().getDeviceId();
        final manifest = await ownManifest(cloud, deviceId);
        // An empty ring reads nothing as foreign, which would prove nothing.
        await initializer.recordUploadNonce(
          'another-of-ours',
          cloud.providerId,
        );
        expect(manifest!.uploadNonce, isNotNull);
        expect(
          await initializer.isForeignUploadNonce(
            manifest.uploadNonce,
            cloud.providerId,
          ),
          isFalse,
          reason:
              'a replace is an upload like any other: the next sync must '
              'read this manifest as our own',
        );
      },
    );
  });

  // The library epoch is committed per-device (lastAcceptedEpochId), but the
  // marker lives per-backend. These tests pin how a device that accepted an
  // epoch on one backend behaves when it first syncs against a DIFFERENT one
  // -- the interaction between backend switching (concern) and the epoch
  // protocol.
  group('epoch across a backend switch', () {
    const marker = LibraryEpochMarker(
      epochId: 'e1',
      replacedAt: 1,
      deviceId: 'replacer',
    );

    SyncService serviceFor(FakeCloudStorageProvider provider) => SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: provider,
      epochStore: epochStore,
    );

    test('a device carrying an accepted epoch self-heals the marker onto a '
        'fresh new backend and stamps its upload', () async {
      // The device accepted e1 (on the old backend) and switched to a new,
      // empty backend that carries no marker yet.
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'carried-dive'),
      );
      await SyncRepository().setLastAcceptedEpochId('e1');
      await epochStore.setLastAccepted(marker);
      final newBackend = FakeCloudStorageProvider(
        providerId: 'icloud',
        providerName: 'iCloud',
      );

      final result = await serviceFor(newBackend).performSync();

      expect(result.isSuccess, isTrue);
      expect(
        (await serviceFor(
          newBackend,
        ).readLibraryEpochMarker(newBackend))?.epochId,
        'e1',
        reason: 'the accepted epoch must be re-stamped onto the new backend',
      );
      final deviceId = await SyncRepository().getDeviceId();
      expect(
        (await cloudBasePayload(newBackend, deviceId))?.epochId,
        'e1',
        reason: 'our base published to the new backend is epoch-stamped',
      );
    });

    test('a conflicting epoch already on the new backend halts for adoption '
        'rather than merging across generations', () async {
      // The device accepted e1 on the old backend; the new backend was
      // independently replaced under e2 by some other device.
      await SyncRepository().setLastAcceptedEpochId('e1');
      await epochStore.setLastAccepted(marker);
      final newBackend = FakeCloudStorageProvider(
        providerId: 'icloud',
        providerName: 'iCloud',
      );
      await serviceFor(newBackend).writeLibraryEpochMarker(
        newBackend,
        const LibraryEpochMarker(
          epochId: 'e2',
          replacedAt: 2,
          deviceId: 'other',
        ),
      );
      // The other device actually published an e2 library, so this is a
      // genuine adoptable conflict (not an orphaned marker).
      await seedPeerManifest(newBackend, 'other-device', epochId: 'e2');
      newBackend.operationLog.clear();

      final result = await serviceFor(newBackend).performSync();

      expect(result.status, SyncResultStatus.awaitingAdoption);
      expect(result.replaceMarker?.epochId, 'e2');
      expect(
        newBackend.operationLog.where((op) => op.startsWith('upload:')),
        isEmpty,
        reason: 'no file may be uploaded into a not-yet-adopted epoch',
      );
    });
  });

  // Switching to a backend whose marked library cannot be read (an older
  // pre-changeset app's full-file data, or a replace whose base never landed)
  // must NOT brick sync in an un-adoptable awaiting-adoption loop. The device
  // re-establishes the backend from its own library instead.
  group('unreadable / orphaned epoch recovery', () {
    test('a backend whose marked library is old-format (no ssv1) is '
        're-established from the local library, not bricked', () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'mine-1'),
      );
      final service = buildService();
      await service.writeLibraryEpochMarker(
        cloud,
        const LibraryEpochMarker(
          epochId: 'stale',
          replacedAt: 1,
          deviceId: 'old',
        ),
      );
      // Only OLD full-file data on the backend (a pre-changeset app version).
      await cloud.uploadFile(
        Uint8List.fromList(utf8.encode('{"version":1}')),
        '${CloudStorageProviderMixin.syncFilePrefix}old-device'
        '${CloudStorageProviderMixin.syncFileExtension}',
      );

      final result = await service.performSync();

      expect(
        result.status,
        isNot(SyncResultStatus.awaitingAdoption),
        reason: 'an unreadable marked library must not brick sync',
      );
      expect(result.isSuccess, isTrue);
      expect(await SyncRepository().getLastAcceptedEpochId(), 'stale');
      final deviceId = await SyncRepository().getDeviceId();
      final base = await cloudBasePayload(cloud, deviceId);
      expect(base?.epochId, 'stale');
      expect(base?.data.dives.map((d) => d['id']), contains('mine-1'));
      // The old full-file data was discarded.
      expect(
        await cloud.listFiles(
          namePattern: CloudStorageProviderMixin.syncFileStem,
        ),
        isEmpty,
      );
    });

    test(
      'an ancient orphaned marker with no library is re-established',
      () async {
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'mine-1'),
        );
        final service = buildService();
        // Marker written long ago, no ssv1 base ever landed (the replacer died
        // mid-replace): orphaned, must recover rather than brick forever.
        await service.writeLibraryEpochMarker(
          cloud,
          const LibraryEpochMarker(
            epochId: 'orphan',
            replacedAt: 1,
            deviceId: 'dead',
          ),
        );

        final result = await service.performSync();

        expect(result.isSuccess, isTrue);
        expect(await SyncRepository().getLastAcceptedEpochId(), 'orphan');
      },
    );

    test(
      'a fresh marker with no library yet still halts (replace in flight)',
      () async {
        await DiveRepository().createDive(
          createTestDiveWithBottomTime(id: 'mine-1'),
        );
        final service = buildService();
        // Marker written just now, base upload still in progress: must wait for
        // adoption, not clobber the in-flight replace.
        await service.writeLibraryEpochMarker(
          cloud,
          LibraryEpochMarker(
            epochId: 'inflight',
            replacedAt: DateTime.now().millisecondsSinceEpoch,
            deviceId: 'replacer',
          ),
        );

        final result = await service.performSync();

        expect(result.status, SyncResultStatus.awaitingAdoption);
      },
    );
  });
}

/// Reports zero pending records to the publish-deferral gate while the real
/// rows stay in the DB -- emulating an edit that lands AFTER the gate check
/// but before the end-of-sync cleanup (the lost-edit race window).
class _GateBlindSyncRepository extends SyncRepository {
  @override
  Future<int> getPendingCount() async => 0;
}

/// Fails only the listing for [failPattern], leaving other listings (and
/// marker IO) working, to exercise the wipe/adopt listing-failure branches.
class _SyncListFailCloud extends FakeCloudStorageProvider {
  _SyncListFailCloud(this.failPattern);

  final String failPattern;

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) {
    if (namePattern == failPattern) {
      throw const CloudStorageException('list failed (test)');
    }
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}

/// Fails only the epoch marker listing, with [error], so a test controls
/// exactly what the epoch gate's read sees.
class _EpochListFailCloud extends FakeCloudStorageProvider {
  _EpochListFailCloud(this.error);

  final Object error;

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async {
    operationLog.add('list');
    if (namePattern == libraryEpochFileName) throw error;
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}

/// Answers the epoch marker listing only after [delay], modelling a slow but
/// working first request.
class _SlowEpochListCloud extends FakeCloudStorageProvider {
  _SlowEpochListCloud(this.delay);

  final Duration delay;

  @override
  Future<List<CloudFileInfo>> listFiles({
    String? folderId,
    String? namePattern,
  }) async {
    if (namePattern == libraryEpochFileName) await Future.delayed(delay);
    return super.listFiles(folderId: folderId, namePattern: namePattern);
  }
}
