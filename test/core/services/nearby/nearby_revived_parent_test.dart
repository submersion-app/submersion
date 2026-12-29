import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/nearby/nearby_delta_reader.dart';
import 'package:submersion/core/services/nearby/nearby_export_planner.dart';
import 'package:submersion/core/services/nearby/nearby_peer_store.dart';
import 'package:submersion/core/services/nearby/nearby_sync_engine.dart';
import 'package:submersion/core/services/sync/changeset_log/peer_cursor_store.dart';
import 'package:submersion/core/services/sync/changeset_log/publish_state_store.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/sync_test_devices.dart';

/// A row's children go with it when a peer's removal takes it. A later edit
/// made elsewhere brings the row back over a nearby delta, which leaves out
/// whatever the clocks say this device has: also the children it lost.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dives = DiveRepository();
  final tags = TagRepository();
  final equipment = EquipmentRepository();
  final trips = TripRepository();
  final sync = SyncRepository();
  final serializer = SyncDataSerializer();
  late SyncTestDevices devices;
  late LibraryEpochStore epochs;

  Future<void> onDevice(String id) async {
    // Each device has a clock of its own, and acts later than the last.
    SyncClock.instance.reset();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await devices.use(id);
  }

  DatabaseNearbySyncEngine engine({int maxDeltaBlobBytes = 16 * 1024 * 1024}) =>
      DatabaseNearbySyncEngine(
        syncService: () =>
            SyncService(syncRepository: sync, serializer: serializer),
        serializer: serializer,
        syncRepository: sync,
        peerCursors: PeerCursorStore(devices.db),
        publishStates: PublishStateStore(devices.db),
        peers: NearbyPeerStore(devices.db),
        epochStore: epochs,
        database: devices.db,
        resolveIdentity: () async =>
            (id: await sync.getDeviceId(), name: null, appVersion: null),
        maxDeltaBlobBytes: maxDeltaBlobBytes,
      );

  /// Applies [payload], or names the rows it brings back whose children were
  /// not asked for yet ([childrenOf]).
  Future<Map<String, Set<String>>> receive(
    SyncPayload payload,
    String from, {
    Map<String, Set<String>>? childrenOf,
  }) async {
    final result = await engine().applyPayload(
      payload,
      peerDeviceId: from,
      childrenOf: childrenOf,
    );
    expect(result.recordsFailed, 0);
    return result.childrenMissingOf;
  }

  /// Everything [from] holds, as in a first sync.
  Future<void> sendAll(String from, String to) async {
    await onDevice(from);
    final payload = await serializer.exportChangeset(
      deviceId: from,
      hlcWatermark: null,
      deletions: await sync.getAllDeletions(),
    );
    await onDevice(to);
    await receive(payload, from);
  }

  /// What [from] sends [to] when each knows every writer of the other, and
  /// [to] asked for the children of [childrenOf]. Leaves [to] at hand.
  Future<SyncPayload> delta(
    String from,
    String to, {
    Map<String, Set<String>> childrenOf = const {},
  }) async {
    await onDevice(to);
    final theirs = await engine().watermarks();
    await onDevice(from);
    final read = await readNearbyDelta(
      engine(),
      theirs: theirs,
      lastSyncedAt: DateTime.now(),
      childrenOf: childrenOf,
    );
    expect(read.kind, NearbyExportKind.delta);
    await onDevice(to);
    return read.payload!;
  }

  /// Has [to] sync from [from], and returns the rows it asked for the
  /// children of.
  Future<Map<String, Set<String>>> sendDelta(String from, String to) async {
    final asked = await receive(
      await delta(from, to),
      from,
      childrenOf: const {},
    );
    if (asked.isNotEmpty) {
      final again = await delta(from, to, childrenOf: asked);
      expect(await receive(again, from, childrenOf: asked), isEmpty);
    }
    return asked;
  }

  const regulator = EquipmentItem(
    id: 'regulator',
    name: 'Regulator',
    type: EquipmentType.regulator,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    epochs = LibraryEpochStore(await SharedPreferences.getInstance());
    devices = SyncTestDevices()..open();
    await onDevice('phone');
    await equipment.createEquipment(regulator);
    await tags.createTag(Tag.create(id: 'tag', name: 'Reef'));
    await trips.createTrip(
      Trip(
        id: 'trip',
        name: 'Bonaire',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    const early = '000000000000001:000000:phone';
    await devices.insert('dive_sites', {'id': 'site', 'hlc': early});
    await devices.insert('trip_site_wishes', {
      'id': 'wish',
      'trip_id': 'trip',
      'site_id': 'site',
      'hlc': early,
    });
    await devices.insert('trip_checklists', {
      'id': 'list',
      'trip_id': 'trip',
      'hlc': early,
    });
    await devices.insert('trip_checklist_items', {
      'id': 'item',
      'checklist_id': 'list',
      'hlc': early,
    });
    for (final (i, id) in ['dive-1', 'dive-2'].indexed) {
      await dives.createDive(
        createTestDiveWithBottomTime(id: id, diveNumber: i + 1).copyWith(
          tanks: [DiveTank(id: 'tank-$id')],
          gear: looseGear([regulator]),
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 0),
            DiveProfilePoint(timestamp: 60, depth: 12),
          ],
        ),
      );
      await tags.addTagToDive(id, 'tag');
    }
    await sendAll('phone', 'laptop');
    await sendAll('phone', 'tablet');
    // The phone knows the tablet too, or it would be sent a full copy.
    await dives.createDive(
      createTestDiveWithBottomTime(id: 'dive-3', diveNumber: 3),
    );
    await sendAll('tablet', 'phone');
  });

  Future<void> editNotes(String id, String notes) async {
    final dive = (await dives.getDiveById(id))!;
    await dives.updateDive(dive.copyWith(notes: notes));
  }

  test('a removed dive that a later edit brings back is whole', () async {
    await onDevice('laptop');
    await dives.deleteDive('dive-1');
    await sendAll('laptop', 'phone');
    expect(await dives.getDiveById('dive-1'), isNull);
    await onDevice('tablet');
    await editNotes('dive-1', 'later');

    await sendDelta('tablet', 'phone');

    final dive = (await dives.getDiveById('dive-1'))!;
    expect(dive.notes, 'later');
    expect(dive.profile, hasLength(2));
    expect(dive.tanks.map((t) => t.id), ['tank-dive-1']);
    expect(dive.gear.map((g) => g.item.id), ['regulator']);
    expect(await tags.getTagsForDive('dive-1'), hasLength(1));
  });

  test('a removed trip comes back with the sites wished for', () async {
    await onDevice('laptop');
    await trips.deleteTrip('trip');
    await sendAll('laptop', 'phone');
    expect(await devices.ids('trip_site_wishes', const {}), isEmpty);
    await onDevice('tablet');
    final trip = (await trips.getTripById('trip'))!;
    await trips.updateTrip(trip.copyWith(notes: 'later'));

    await sendDelta('tablet', 'phone');

    expect((await trips.getTripById('trip'))!.notes, 'later');
    expect(await devices.ids('trip_site_wishes', const {}), ['wish']);
    // Deleting a trip deletes its checklists one by one: those stay deleted.
    expect(await devices.ids('trip_checklists', const {}), isEmpty);
  });

  test('what goes with a child in turn is sent too', () async {
    final payload = await engine().exportChildrenOf({
      'trips': {'trip'},
    });

    expect(payload.data.tripChecklists.map((r) => r['id']), ['list']);
    expect(payload.data.tripChecklistItems.map((r) => r['id']), ['item']);
  });

  test('an edit of a dive the receiver still has asks for nothing and sends '
      'no profile', () async {
    await onDevice('tablet');
    await editNotes('dive-1', 'later');

    final sent = await delta('tablet', 'phone');
    expect(sent.data.dives.map((d) => d['id']), ['dive-1']);
    expect(sent.data.diveProfileSeries, isEmpty);
    expect(await receive(sent, 'tablet', childrenOf: const {}), isEmpty);
    expect((await dives.getDiveById('dive-1'))!.notes, 'later');
  });

  test('a copy older than the removal asks for nothing', () async {
    await onDevice('tablet');
    await editNotes('dive-1', 'earlier');
    await onDevice('laptop');
    await dives.deleteDive('dive-1');
    await sendAll('laptop', 'phone');

    final sent = await delta('tablet', 'phone');
    expect(sent.data.dives, isNotEmpty);
    expect(await receive(sent, 'tablet', childrenOf: const {}), isEmpty);
    expect(await dives.getDiveById('dive-1'), isNull);
  });

  test('a removal that a running sync brings while the edit waits is seen, '
      'and nothing is applied without the children', () async {
    await onDevice('tablet');
    await editNotes('dive-1', 'older than the removal');
    await onDevice('laptop');
    await dives.deleteDive('dive-1');
    final removal = await serializer.exportChangeset(
      deviceId: 'laptop',
      hlcWatermark: null,
      deletions: await sync.getAllDeletions(),
    );
    await onDevice('tablet');
    await editNotes('dive-1', 'later');
    final edit = await delta('tablet', 'phone');
    expect(await dives.getDiveById('dive-1'), isNotNull);

    final running = receive(removal, 'laptop');
    final waiting = receive(edit, 'tablet', childrenOf: const {});

    await running;
    expect(await waiting, {
      'dives': {'dive-1'},
    });
    expect(await dives.getDiveById('dive-1'), isNull);
  });

  test('the samples of the children count toward what a delta may '
      'hold', () async {
    final samples = await engine().childrenBlobBytes({
      'dives': {'dive-1'},
    });
    expect(samples, greaterThan(0));

    final read = await readNearbyDelta(
      engine(maxDeltaBlobBytes: samples - 1),
      theirs: await engine().watermarks(),
      lastSyncedAt: DateTime.now(),
      childrenOf: {
        'dives': {'dive-1'},
      },
    );

    expect(read, (kind: NearbyExportKind.full, payload: null));
  });

  test('the pages of a document are left out: they have removals of their '
      'own', () async {
    await devices.insert('documents', {'id': 'manual'});
    await devices.insert('document_pages', {
      'id': 'page',
      'document_id': 'manual',
      'bytes': Uint8List(64),
    });
    const parents = {
      'documents': {'manual'},
    };

    expect(await engine().childrenBlobBytes(parents), 0);
    final payload = await engine().exportChildrenOf(parents);
    expect(payload.data.documentPages, isEmpty);
  });

  test('what is read at one moment has no write in between', () async {
    Future<String> notes() async => (await dives.getDiveById('dive-1'))!.notes;
    late Future<void> edit;

    final read = await engine().atOneMoment(() async {
      final first = await notes();
      edit = Zone.root.run(() => editNotes('dive-1', 'meanwhile'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return (first, await notes());
    });

    expect(read.$2, read.$1);
    await edit;
    expect(await notes(), 'meanwhile');
  });

  test('every table with a parent can be read by it', () async {
    final parents = {
      for (final refs in SyncService.parentRefs.values)
        for (final ref in refs)
          if (!ref.nullable) ref.parent: {'none'},
    };
    final payload = await engine().exportChildrenOf(parents);
    expect(
      payload.data.toJson().values.expand((rows) => rows as List),
      isEmpty,
    );
  });
}
