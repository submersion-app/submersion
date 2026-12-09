import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/dive_centers/data/services/dive_center_edit_save_service.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_photos_sitting.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';
import 'package:submersion/features/media/presentation/editing/record_media_sitting.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/test_database.dart';

/// A dive center's own photos held in its page's sitting (issue #1744):
/// adds and unlinks wait for Save, Cancel writes nothing.
void main() {
  late DiveCenterRepository centers;
  late ProviderContainer container;

  setUp(() async {
    final db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    container = ProviderContainer();
    addTearDown(container.dispose);
    centers = DiveCenterRepository();
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, notes, created_at, updated_at) "
      "VALUES ('c1', 'Reef Divers', '', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dives (id, dive_date_time, created_at, updated_at) "
      "VALUES ('d1', 0, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO media (id, dive_center_id, file_path, created_at, "
      "updated_at) VALUES ('shop', 'c1', '/shop.jpg', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO media (id, dive_center_id, dive_id, file_path, "
      "created_at, updated_at) VALUES ('boat', 'c1', 'd1', '/boat.jpg', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<DiveCenter> stored() async => (await centers.getDiveCenterById('c1'))!;

  Future<Map<String, Object?>?> media(String id) async {
    final rows = await DatabaseService.instance.database
        .customSelect(
          // The first link of each kind (issue #5272).
          'SELECT m.id, (SELECT dive_center_id FROM media_owner_links '
          'WHERE media_id = m.id AND dive_center_id IS NOT NULL LIMIT 1) '
          'AS dive_center_id, (SELECT dive_id FROM media_owner_links '
          'WHERE media_id = m.id AND dive_id IS NOT NULL LIMIT 1) AS dive_id '
          'FROM media m WHERE m.id = ?',
          variables: [Variable.withString(id)],
        )
        .get();
    return rows.isEmpty ? null : rows.single.data;
  }

  Future<EditSession<DiveCenter>> sitting() async {
    final session = EditSession(await stored());
    addTearDown(session.dispose);
    holdDiveCenterPhotos(session, container.read);
    return session;
  }

  Future<void> save(
    EditSession<DiveCenter> session, {
    DiveCenterEditSaveService? service,
  }) => undoMediaOnFailure(
    session,
    () => (service ?? DiveCenterEditSaveService(centers)).save(
      centerId: 'c1',
      apply: session.applyTo,
      changedCardIds: session.changedCardIds,
      alsoWrite: session.hasHeldWrites ? session.runHeldWrites : null,
      alsoWriteIsAChange: session.hasHeldChanges,
    ),
  );

  HeldMediaAdd heldPhoto(String id) => HeldMediaRow((
    item: MediaItem(
      id: id,
      diveCenterId: 'c1',
      filePath: p.join('photos', '$id.jpg'),
      localPath: p.join('photos', '$id.jpg'),
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026, 1, 1),
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    ),
    enrichment: null,
  ));

  test('Save writes the photos a sitting added and unlinks those it '
      'removed', () async {
    final session = await sitting();
    addMediaToSitting(session, [heldPhoto('team')]);
    unlinkMediaInSitting(session, {'shop', 'boat'});

    expect(await media('team'), isNull, reason: 'held until Save');
    await save(session);

    expect((await media('team'))!['dive_center_id'], 'c1');
    expect(await media('shop'), isNull, reason: 'linked to the center only');
    final boat = (await media('boat'))!;
    expect(boat['dive_center_id'], isNull);
    expect(boat['dive_id'], 'd1', reason: 'the dive still shows it');
  });

  test('Cancel writes nothing', () async {
    final session = await sitting();
    addMediaToSitting(session, [heldPhoto('team')]);
    unlinkMediaInSitting(session, {'shop'});

    // Cancel: the sitting ends unsaved (disposed at tear-down).
    expect(await media('team'), isNull);
    expect((await media('shop'))!['dive_center_id'], 'c1');
  });

  test('a failed save takes back the media write', () async {
    final session = await sitting();
    addMediaToSitting(session, [heldPhoto('team')]);

    await expectLater(
      save(session, service: _FailingSave(centers)),
      throwsA(isA<StateError>()),
    );

    expect(await media('team'), isNull);
  });

  test("the viewer's Unlink on a center photo unlinks it from the center "
      'only', () async {
    final item = MediaItem(
      id: 'boat',
      diveCenterId: 'c1',
      diveId: 'd1',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    expect(viewerOffersUnlink(ViewerUnlinkScope.diveCenter, item), isTrue);
    expect(
      viewerOffersUnlink(
        ViewerUnlinkScope.diveCenter,
        item.copyWith(diveCenterId: null),
      ),
      isFalse,
    );

    await viewerUnlinkWriters(
      ViewerUnlinkScope.diveCenter,
      container.read,
      ownerId: 'c1',
    ).unlink(['boat']);

    final boat = (await media('boat'))!;
    expect(boat['dive_center_id'], isNull);
    expect(boat['dive_id'], 'd1');
  });
}

class _FailingSave extends DiveCenterEditSaveService {
  _FailingSave(super.centers);

  @override
  Future<({DiveCenter before, DiveCenter after})?> save({
    required String centerId,
    required DiveCenter Function(DiveCenter stored) apply,
    required Iterable<String> changedCardIds,
    Future<void> Function()? alsoWrite,
    bool alsoWriteIsAChange = false,
  }) =>
      // The real save writes in one transaction: a throw after the held
      // writes rolls them back.
      DatabaseService.instance.database.transaction(() async {
        await alsoWrite?.call();
        throw StateError('the write failed');
      });
}
