import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/nearby/nearby_export_planner.dart';
import 'package:submersion/core/services/nearby/nearby_peer_store.dart';
import 'package:submersion/core/services/nearby/nearby_sync_engine.dart';
import 'package:submersion/core/services/nearby/nearby_watermarks.dart';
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

  DatabaseNearbySyncEngine engine() => DatabaseNearbySyncEngine(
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
  );

  Future<void> receive(SyncPayload payload, String from) async {
    final result = await engine().applyPayload(payload, peerDeviceId: from);
    expect(result.recordsFailed, 0);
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

  /// Has [to] sync from [from] when each knows every writer of the other, and
  /// returns the delta sent first, before anything [to] asks for on top.
  Future<SyncPayload> sendDelta(String from, String to) async {
    await onDevice(to);
    final theirs = await engine().watermarks();
    await onDevice(from);
    final mine = await engine().watermarks();
    expect(
      NearbyExportPlanner.decide(mine: mine, peers: theirs),
      NearbyExportKind.delta,
    );
    final delta = await NearbyExportPlanner.filterByWriter(
      await engine().exportDelta(
        NearbyExportPlanner.deltaWatermark(mine: mine, peers: theirs)!,
      ),
      NearbyWatermarks(theirs.highByWriter),
    );
    await onDevice(to);
    final revived = await engine().parentsRevivedBy(delta);
    if (revived.isEmpty) {
      await receive(delta, from);
      return delta;
    }
    await onDevice(from);
    final children = await engine().exportChildrenOf(revived);
    await onDevice(to);
    await receive(await NearbyExportPlanner.joined(delta, children), from);
    return delta;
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

    final delta = await sendDelta('tablet', 'phone');

    expect(delta.data.dives.map((d) => d['id']), ['dive-1']);
    expect(delta.data.diveProfileSeries, isEmpty);
    expect(await engine().parentsRevivedBy(delta), isEmpty);
    expect((await dives.getDiveById('dive-1'))!.notes, 'later');
  });

  test('a copy older than the removal asks for nothing', () async {
    await onDevice('tablet');
    await editNotes('dive-1', 'earlier');
    await onDevice('laptop');
    await dives.deleteDive('dive-1');
    await sendAll('laptop', 'phone');

    final delta = await sendDelta('tablet', 'phone');

    expect(delta.data.dives, isNotEmpty);
    expect(await engine().parentsRevivedBy(delta), isEmpty);
    expect(await dives.getDiveById('dive-1'), isNull);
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
