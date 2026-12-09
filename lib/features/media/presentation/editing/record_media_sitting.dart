import 'package:flutter/foundation.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/equipment/presentation/helpers/gear_expansion.dart';
import 'package:submersion/features/media/data/repositories/media_trip_links.dart';
import 'package:submersion/features/media/data/services/media_import_service.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/data/services/network_fetch_pipeline.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/site_attachment_category.dart';
import 'package:submersion/features/media/domain/services/media_repair_types.dart';
import 'package:submersion/features/media/presentation/helpers/media_hold.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_repair_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/site_media_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/held_write_undo.dart';

/// The held change of the Media card, on a dive or a site (issue #4527).
const String mediaKey = 'media';

const String _noteKey = 'media.held';
const String _cardKey = 'media.card';
const String _writersKey = 'media.writers';
const String _createdKey = 'media.created';
const String _afterKey = 'media.after';
const String _undoKey = 'media.undo';

/// How a sitting's media are written at Save.
@immutable
class SittingMediaWriters {
  const SittingMediaWriters({
    required this.writeRows,
    required this.insertNetwork,
    required this.unlink,
    required this.replace,
    required this.drainDeletes,
    required this.enqueueUpload,
    this.setCategories,
    this.moveToDive,
  });

  /// The app's own: the import service, the fetch pipeline, the unlink
  /// service (which deletes a row that belongs to nothing else, its remote
  /// delete held for the commit), the repair service (what it does outside
  /// the database left for the commit), and the media store's upload
  /// queue. Each is read only when
  /// it is used: a sitting starts on every unlock, and most never write
  /// media. [read] must outlive the page (the provider container's), since
  /// a save can finish after the page has gone.
  factory SittingMediaWriters.forDive(
    ProviderRead read, {
    required String diveId,
  }) => SittingMediaWriters._app(
        read,
        unlinkFrom: (service, ids) =>
            service.unlinkFromDive(ids, diveId: diveId),
        replace: (proposals, afterCommit, onRollback) async => read(
          mediaRepairServiceProvider,
        ).apply(proposals, afterCommit: afterCommit, onRollback: onRollback),
      );

  /// A site's (issue #4527, phase 2): as [SittingMediaWriters.forDive],
  /// unlinking from the site.
  factory SittingMediaWriters.forSite(
    ProviderRead read, {
    required String siteId,
  }) => SittingMediaWriters._app(
        read,
        unlinkFrom: (service, ids) =>
            service.unlinkFromSite(ids, siteId: siteId),
        // A site's attachments are not relinked from a sitting.
        replace: (_, _, _) async =>
            throw UnsupportedError('a site sitting relinks no media'),
        // The card's bulk Set category, one write per category.
        setCategories: (categories) async {
          final byCategory = <SiteAttachmentCategory?, List<String>>{};
          for (final e in categories.entries) {
            (byCategory[e.value] ??= []).add(e.key);
          }
          final repository = read(siteAttachmentRepositoryProvider);
          for (final e in byCategory.entries) {
            await repository.setSiteCategory(e.value, e.key);
          }
        },
      );

  /// A gear item's (issue #4527, phase 3, plan 6): as
  /// [SittingMediaWriters.forSite], unlinking from the item, which also
  /// clears a cover that named an unlinked photo.
  factory SittingMediaWriters.forEquipment(
    ProviderRead read, {
    required String equipmentId,
  }) => SittingMediaWriters._app(
        read,
        unlinkFrom: (service, ids) =>
            service.unlinkFromEquipment(ids, equipmentId: equipmentId),
        // A gear item's photos are not relinked from a sitting.
        replace: (_, _, _) async =>
            throw UnsupportedError('a gear item sitting relinks no media'),
      );

  /// A dive center's (issue #1744): as [SittingMediaWriters.forEquipment],
  /// unlinking from the center. A row a dive, site or piece of gear still
  /// needs keeps it; the original file is never touched.
  ///
  /// A photo no longer on [centerId] (moved since, by sync say) is left
  /// alone.
  factory SittingMediaWriters.forDiveCenter(
    ProviderRead read, {
    required String centerId,
  }) => SittingMediaWriters._app(
    read,
    unlinkFrom: (service, ids) =>
        service.unlinkFromDiveCenter(ids, centerId: centerId),
    // A center's photos are not relinked from a sitting.
    replace: (_, _, _) async =>
        throw UnsupportedError('a dive center sitting relinks no media'),
  );

  /// The library's, for the photo viewer's held Unlink opened from the
  /// library or the map (issue #5126): every link of the photo goes, and a
  /// gear cover naming it is cleared, as the library's own Unlink does.
  factory SittingMediaWriters.forLibrary(ProviderRead read) =>
      SittingMediaWriters._app(
        read,
        unlinkFrom: (service, ids) => service.unlinkEverywhere(ids),
        replace: (_, _, _) async =>
            throw UnsupportedError('a library viewer relinks no media'),
      );

  /// A trip's (issue #4527, phase 3, plan 10): its scans hold photos for
  /// several of its dives, each row naming its own dive, and photos on the
  /// trip itself (issue #1746). An unlink takes a photo off the trip, and a
  /// move takes a trip photo to the dive it now falls in. A trip's sitting
  /// relinks nothing.
  factory SittingMediaWriters.forTrip(
    ProviderRead read, {
    required String tripId,
  }) => SittingMediaWriters._app(
        read,
        unlinkFrom: (service, ids) =>
            service.unlinkFromTripPhotos(ids, tripId: tripId),
        replace: (_, _, _) async =>
            throw UnsupportedError('a trip sitting relinks no media'),
        moveToDive: (diveByMediaId) => moveTripMediaToDive(
          DatabaseService.instance.database,
          SyncRepository(),
          diveByMediaId,
        ),
      );

  /// The app's writers, every record's alike but for what an unlink
  /// unlinks from ([unlinkFrom]) and how a link is replaced ([replace]).
  factory SittingMediaWriters._app(
    ProviderRead read, {
    required Future<void> Function(MediaUnlinkService service, List<String> ids)
    unlinkFrom,
    required Future<void> Function(
      List<RepairProposal> proposals,
      List<Future<void> Function()> afterCommit,
      List<Future<void> Function()> onRollback,
    )
    replace,
    Future<void> Function(Map<String, SiteAttachmentCategory?> categories)?
    setCategories,
    Future<void> Function(Map<String, String> diveByMediaId)? moveToDive,
  }) => SittingMediaWriters(
    writeRows: (prepared) async => [
      for (final row in await read(
        mediaImportServiceProvider,
      ).writePrepared(prepared))
        row.id,
    ],
    insertNetwork: (requests) =>
        read(networkFetchPipelineProvider).insertResolved(requests),
    unlink: (ids) => unlinkFrom(
      MediaUnlinkService(
        repository: read(mediaRepositoryProvider),
        deleteMedia: (ids) => read(
          mediaDeletionCoordinatorProvider,
        ).deleteMultipleMedia(ids, holdRemoteDelete: true),
      ),
      ids,
    ),
    replace: replace,
    drainDeletes: () =>
        read(mediaDeletionCoordinatorProvider).drainHeldDeletes(),
    enqueueUpload: (mediaId) => read(mediaStoreEnqueueProvider)(mediaId),
    setCategories: setCategories,
    moveToDive: moveToDive,
  );

  final Future<List<String>> Function(List<PreparedMedia> prepared) writeRows;
  final Future<List<String>> Function(List<NetworkInsertRequest> requests)
  insertNetwork;
  final Future<void> Function(List<String> ids) unlink;

  /// Relinks [proposals], adding to the lists it is given what must wait
  /// for the commit, and what takes back its work outside the database (a
  /// new bookmark) if the write does not commit.
  final Future<void> Function(
    List<RepairProposal> proposals,
    List<Future<void> Function()> afterCommit,
    List<Future<void> Function()> onRollback,
  )
  replace;

  /// Lets the media store take the remote deletes an unlink held.
  final Future<void> Function() drainDeletes;
  final void Function(String mediaId) enqueueUpload;

  /// Writes the held site categories, by media id (a null one
  /// uncategorizes). Only a site's sitting has one.
  final Future<void> Function(Map<String, SiteAttachmentCategory?> categories)?
  setCategories;

  /// Moves stored trip photos to their dives, by media id (issue #1746).
  /// Only a trip's sitting has one.
  final Future<void> Function(Map<String, String> diveByMediaId)? moveToDive;
}

/// What a sitting holds for the dive's media.
@immutable
class SittingMedia {
  const SittingMedia({
    this.added = const [],
    this.unlinked = const {},
    this.replaced = const {},
    this.categories = const {},
    this.moved = const {},
  });

  final List<HeldMediaAdd> added;

  /// Stored trip photos moved to a dive (issue #1746), by id: each as it
  /// will be, its dive set and its trip cleared.
  final Map<String, MediaItem> moved;

  /// Stored media unlinked from the dive.
  final Set<String> unlinked;

  /// Stored media whose link was replaced, by id.
  final Map<String, RepairProposal> replaced;

  /// Stored media given a site category, by id; a null one uncategorizes.
  final Map<String, SiteAttachmentCategory?> categories;

  bool get isEmpty =>
      added.isEmpty &&
      unlinked.isEmpty &&
      replaced.isEmpty &&
      categories.isEmpty &&
      moved.isEmpty;
}

/// Keeps the writers the held write uses.
void holdSittingMedia<T>(
  EditSession<T> session,
  SittingMediaWriters writers, {
  required String cardId,
}) {
  session
    ..remember(_writersKey, writers)
    ..remember(_cardKey, cardId);
}

SittingMedia sittingMedia<T>(EditSession<T> session) =>
    (session.isDisposed ? null : session.recall<SittingMedia>(_noteKey)) ??
    const SittingMedia();

/// What makes two media the same file: the gallery asset, the local file,
/// the address it was fetched from, or the connector's asset (a Lightroom
/// scan run twice in one sitting finds its held photos again). Null for
/// one with none of them.
String? mediaSameFileKey(MediaItem m) => m.platformAssetId != null
    ? 'asset:${m.platformAssetId}'
    : m.localPath != null
    ? 'file:${m.localPath}'
    : m.url != null
    ? 'url:${m.url}'
    : m.remoteAssetId != null
    ? 'remote:${m.connectorAccountId}:${m.remoteAssetId}'
    : null;

/// Adds what a picker handed the sitting. One the sitting already holds
/// (the gallery scan finding photos Add photos just picked, a file dropped
/// and then picked) is left out: the pickers check only what is stored.
void addMediaToSitting<T>(EditSession<T> session, List<HeldMediaAdd> adds) {
  final held = sittingMedia(session);
  final seen = {for (final a in held.added) ?mediaSameFileKey(a.preview)};
  final fresh = [
    for (final a in adds)
      if (switch (mediaSameFileKey(a.preview)) {
        null => true,
        final key => seen.add(key),
      })
        a,
  ];
  if (fresh.isEmpty) return;
  _set(
    session,
    SittingMedia(
      added: [...held.added, ...fresh],
      unlinked: held.unlinked,
      replaced: held.replaced,
      categories: held.categories,
      moved: held.moved,
    ),
  );
}

/// Unlinks [ids] in the sitting; one added in it is simply dropped.
void unlinkMediaInSitting<T>(EditSession<T> session, Set<String> ids) {
  final held = sittingMedia(session);
  final addedIds = {for (final a in held.added) a.preview.id};
  _set(
    session,
    SittingMedia(
      added: [
        for (final a in held.added)
          if (!ids.contains(a.preview.id)) a,
      ],
      unlinked: {
        ...held.unlinked,
        ...ids.difference({...addedIds, ...held.moved.keys}),
      },
      replaced: {
        for (final e in held.replaced.entries)
          if (!ids.contains(e.key)) e.key: e.value,
      },
      // An unlinked photo takes no category.
      categories: {
        for (final e in held.categories.entries)
          if (!ids.contains(e.key)) e.key: e.value,
      },
      // A held move taken out is simply dropped.
      moved: {
        for (final e in held.moved.entries)
          if (!ids.contains(e.key)) e.key: e.value,
      },
    ),
  );
}

/// Gives each of [stored] (the rows as stored, not as the sitting shows
/// them) [category], at Save. One whose stored category already is
/// [category] holds nothing, so setting it back leaves nothing to save.
void setCategoryInSitting<T>(
  EditSession<T> session,
  List<MediaItem> stored,
  SiteAttachmentCategory? category,
) {
  final held = sittingMedia(session);
  final categories = {...held.categories};
  for (final m in stored) {
    if (m.siteCategory == category) {
      categories.remove(m.id);
    } else {
      categories[m.id] = category;
    }
  }
  _set(
    session,
    SittingMedia(
      added: held.added,
      unlinked: held.unlinked,
      replaced: held.replaced,
      categories: categories,
      moved: held.moved,
    ),
  );
}

/// Replaces stored media [id]'s link with [proposal]'s, at Save.
void replaceLinkInSitting<T>(
  EditSession<T> session,
  String id,
  RepairProposal proposal,
) {
  final held = sittingMedia(session);
  _set(
    session,
    SittingMedia(
      added: held.added,
      unlinked: held.unlinked,
      replaced: {...held.replaced, id: proposal},
      categories: held.categories,
      moved: held.moved,
    ),
  );
}

/// Moves each stored trip photo in [diveByItem] to its dive at Save (issue
/// #1746); the sitting shows it on that dive until then.
void moveMediaToDiveInSitting<T>(
  EditSession<T> session,
  Map<MediaItem, String> diveByItem,
) {
  final held = sittingMedia(session);
  final ids = {for (final item in diveByItem.keys) item.id};
  _set(
    session,
    SittingMedia(
      added: held.added,
      // The move supersedes an earlier unlink of the same photo: Save runs
      // unlinks first, and one would delete the row the move then needs.
      unlinked: held.unlinked.difference(ids),
      replaced: held.replaced,
      categories: held.categories,
      moved: {
        ...held.moved,
        for (final MapEntry(key: item, value: diveId) in diveByItem.entries)
          item.id: item.copyWith(diveId: diveId, tripId: null),
      },
    ),
  );
}

void _set<T>(EditSession<T> session, SittingMedia next) {
  if (session.isDisposed || session.isFrozen) return;
  final writers = session.recall<SittingMediaWriters>(_writersKey);
  final cardId = session.recall<String>(_cardKey);
  if (writers == null || cardId == null) return;
  session.remember(_noteKey, next);
  if (next.isEmpty) {
    session.releaseWrite(mediaKey);
    return;
  }
  session.holdChange(
    mediaKey,
    cardId: cardId,
    write: () => _write(session, writers),
  );
}

/// Writes the sitting's media inside the save's transaction: the rows, the
/// fetched network media, the unlinks (a row that belongs to nothing else
/// is deleted, its remote copy marked for deletion: a mark for a row that a
/// failed save keeps does nothing, by the media store's own rule), then the
/// replaced links. Uploads wait for the commit ([mediaAfterCommit]).
Future<void> _write<T>(EditSession<T> session, SittingMediaWriters w) async {
  final undo = <Future<void> Function()>[];
  session
    ..remember(_createdKey, null)
    ..remember(_afterKey, null)
    // Kept from the start, so a write that fails partway can still be
    // taken back ([undoMediaOnFailure]).
    ..remember(_undoKey, undo);
  final after = <Future<void> Function()>[];
  final held = sittingMedia(session);
  final created = <String>[];
  final rows = [
    for (final a in held.added)
      if (a is HeldMediaRow) a.prepared,
  ];
  if (rows.isNotEmpty) created.addAll(await w.writeRows(rows));
  final network = [
    for (final a in held.added)
      if (a is HeldNetworkMedia) a.request,
  ];
  if (network.isNotEmpty) created.addAll(await w.insertNetwork(network));
  if (held.categories.isNotEmpty) {
    final setCategories = w.setCategories;
    if (setCategories == null) {
      throw UnsupportedError('this sitting sets no category');
    }
    await setCategories(held.categories);
  }
  if (held.unlinked.isNotEmpty) {
    await w.unlink(held.unlinked.toList());
    after.add(w.drainDeletes);
  }
  if (held.replaced.isNotEmpty) {
    await w.replace(held.replaced.values.toList(), after, undo);
  }
  if (held.moved.isNotEmpty) {
    final moveToDive = w.moveToDive;
    if (moveToDive == null) {
      throw UnsupportedError('this sitting moves no media');
    }
    await moveToDive({
      for (final e in held.moved.entries) e.key: e.value.diveId!,
    });
  }
  session
    ..remember(_createdKey, created)
    ..remember(_afterKey, after);
}

/// What must happen once the sitting's write has committed: an upload
/// queued for each row it wrote, the remote deletes its unlinks held, and
/// the uploads and cache drops of its relinks. Empty before a write went
/// through.
List<Future<void> Function()> mediaAfterCommit<T>(EditSession<T> session) {
  final created = session.recall<List<String>>(_createdKey);
  final writers = session.recall<SittingMediaWriters>(_writersKey);
  if (created == null || writers == null) return const [];
  return [
    for (final id in created) () async => writers.enqueueUpload(id),
    ...?session.recall<List<Future<void> Function()>>(_afterKey),
  ];
}

/// Runs [write], the save of [session]; if it fails, takes back what the
/// sitting's media write did outside the database (a relink's new
/// bookmark), then lets the failure through. Each undo is on its own: one
/// that fails is logged and the rest still run.
Future<R> undoMediaOnFailure<T, R>(
  EditSession<T> session,
  Future<R> Function() write,
) => undoHeldWritesOnFailure(
  write,
  takeUndo: () {
    if (session.isDisposed) return null;
    final undo = session.recall<List<Future<void> Function()>>(_undoKey);
    session.remember(_undoKey, null);
    return undo;
  },
  what: 'a media write',
);

/// [stored] as the sitting has it: unlinked ones gone, added ones in, in
/// the order the grid shows them (taken at, oldest first).
List<MediaItem> mediaInSitting<T>(
  EditSession<T> session,
  List<MediaItem> stored,
) {
  final held = sittingMedia(session);
  if (held.isEmpty) return stored;
  final storedIds = {for (final m in stored) m.id};
  final all = [
    for (final m in stored)
      if (!held.unlinked.contains(m.id))
        held.categories.containsKey(m.id)
            ? m.copyWith(siteCategory: held.categories[m.id])
            : m,
    for (final a in held.added)
      if (!storedIds.contains(a.preview.id)) a.preview,
  ]..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  return all;
}
