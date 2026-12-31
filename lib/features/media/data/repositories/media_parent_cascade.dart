import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as domain;
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// The parents a deletion is about to remove, keyed by the kind of owner
/// link (issue #5272) or, for buddies, the signer column.
///
/// A deletion that takes several kinds at once (a diver takes their dives,
/// private sites, gear and buddies) must classify each media row against all
/// of them together. The single-entity partitions cannot be chained: the
/// dive partition keeps a photo its site still links, the site partition
/// keeps a photo its dive still links, and a photo on both would outlive a
/// deletion that removes both.
class DyingMediaParents {
  const DyingMediaParents({
    this.diveIds = const {},
    this.siteIds = const {},
    this.equipmentIds = const {},
    this.tripIds = const {},
    this.diveCenterIds = const {},
    this.buddyIds = const {},
  });

  final Set<String> diveIds;
  final Set<String> siteIds;
  final Set<String> equipmentIds;

  /// Trips whose own photos (issue #1746) lose their home.
  final Set<String> tripIds;

  /// Dive centers whose own photos (issue #1744) would lose their center.
  final Set<String> diveCenterIds;

  /// Buddies whose signatures would lose their signer. A signer is not a
  /// logbook link, so it never keeps a row alive or dooms one.
  final Set<String> buddyIds;

  /// The dying parents of [kind].
  Set<String> of(MediaOwnerKind kind) => switch (kind) {
    MediaOwnerKind.dive => diveIds,
    MediaOwnerKind.site => siteIds,
    MediaOwnerKind.equipment => equipmentIds,
    MediaOwnerKind.trip => tripIds,
    MediaOwnerKind.diveCenter => diveCenterIds,
  };

  bool get isEmpty =>
      diveIds.isEmpty &&
      siteIds.isEmpty &&
      equipmentIds.isEmpty &&
      tripIds.isEmpty &&
      diveCenterIds.isEmpty &&
      buddyIds.isEmpty;
}

/// A media row that outlives the deletion: its links to dying parents
/// ([dyingOwners]) go, and so does its signer when that buddy is dying.
class MediaSurvivor {
  const MediaSurvivor(this.id, {this.dyingOwners = const [], this.signerId});

  final String id;
  final List<MediaOwnerRef> dyingOwners;
  final String? signerId;
}

/// Ids per statement. The bundled SQLite binds at most 32766 variables, and
/// a diver's whole library can pass that in one list; 900 is the bound the
/// rest of the codebase already chunks by. Public so a caller handing the
/// doomed rows onward can bound those calls too.
const mediaCascadeIdChunk = 900;

Iterable<List<T>> _chunks<T>(List<T> items) sync* {
  for (var i = 0; i < items.length; i += mediaCascadeIdChunk) {
    yield items.sublist(
      i,
      i + mediaCascadeIdChunk < items.length
          ? i + mediaCascadeIdChunk
          : items.length,
    );
  }
}

/// What a deletion does to its parents' media, read before it runs.
class MediaCascadePlan {
  const MediaCascadePlan({
    this.parents = const DyingMediaParents(),
    this.doomed = const [],
    this.survivors = const [],
    this.enrichmentIds = const [],
  });

  static const empty = MediaCascadePlan();

  /// The dying parents this plan was read against, kept so the doomed set
  /// can be checked again right before it is deleted ([recheckDoomed]).
  final DyingMediaParents parents;

  /// Rows whose every logbook link is dying. Full items, because the
  /// blob-delete intent needs the content hash, filename and type.
  final List<domain.MediaItem> doomed;

  /// Rows a surviving parent still links, or reached only through a dying
  /// signer.
  final List<MediaSurvivor> survivors;

  /// Enrichment rows of the dying dives. Their foreign key cascades, so the
  /// dive deletes remove them with no tombstone; the caller logs these.
  final List<String> enrichmentIds;
}

String? _dyingOf(String? link, Set<String> dying) =>
    link != null && dying.contains(link) ? link : null;

/// Whether some owner link of a row ([owners]) names a parent that is not
/// dying. That link alone keeps the row, whatever else dies around it. A
/// row the diver kept in the library (`retain_in_library`, issue #5122)
/// always lives on, with no place once its last parent goes.
///
/// Public so a caller can hand it to `MediaDeletionCoordinator` as `keepIf`,
/// where it is judged inside the delete's own transaction.
bool mediaRowLivesOn(
  MediaData row,
  MediaOwners owners,
  DyingMediaParents parents,
) =>
    row.retainInLibrary ||
    owners.refs.any((r) => !parents.of(r.kind).contains(r.id));

/// Reads what a deletion of [parents] does to media. Call it before the
/// deletion: afterwards ON DELETE SET NULL has already cleared the links
/// this classifies by.
///
/// A row is doomed when it has at least one logbook link (dive, site,
/// equipment, trip or dive center) and every one of them is dying: the
/// same "linked to the logbook" definition as
/// `MediaRepository.isLinkedToLogbook`. Anything else the query reaches
/// survives, with its dying links named.
Future<MediaCascadePlan> planMediaCascade(
  AppDatabase db,
  DyingMediaParents parents,
) async {
  if (parents.isEmpty) return MediaCascadePlan.empty;

  // One read per kind and chunk, merged by id: a row reached through two
  // dying parents must be classified once.
  final ids = <String>{};
  final links = db.mediaOwnerLinks;
  for (final kind in MediaOwnerKind.values) {
    for (final chunk in _chunks(parents.of(kind).toList())) {
      for (final row
          in await (db.selectOnly(links)
                ..addColumns([links.mediaId])
                ..where(
                  MediaOwnerLinkRepository.linkColumn(links, kind).isIn(chunk),
                ))
              .get()) {
        ids.add(row.read(links.mediaId)!);
      }
    }
  }
  for (final chunk in _chunks(parents.buddyIds.toList())) {
    for (final row
        in await (db.selectOnly(db.media)
              ..addColumns([db.media.id])
              ..where(db.media.signerId.isIn(chunk)))
            .get()) {
      ids.add(row.read(db.media.id)!);
    }
  }
  final owners = await MediaOwnerLinkRepository(db: db).ownersOfMany(ids);

  final doomed = <domain.MediaItem>[];
  final survivors = <MediaSurvivor>[];
  for (final chunk in _chunks(ids.toList())) {
    for (final row in await (db.select(
      db.media,
    )..where((m) => m.id.isIn(chunk))).get()) {
      final rowOwners = owners[row.id] ?? MediaOwners.none;
      if (rowOwners.isNotEmpty && !mediaRowLivesOn(row, rowOwners, parents)) {
        doomed.add(mediaItemFromRow(row, null, rowOwners));
      } else {
        survivors.add(
          MediaSurvivor(
            row.id,
            dyingOwners: [
              for (final r in rowOwners.refs)
                if (parents.of(r.kind).contains(r.id)) r,
            ],
            signerId: _dyingOf(row.signerId, parents.buddyIds),
          ),
        );
      }
    }
  }

  final enrichmentIds = <String>{};
  for (final chunk in _chunks(parents.diveIds.toList())) {
    for (final e in await (db.select(
      db.mediaEnrichment,
    )..where((t) => t.diveId.isIn(chunk))).get()) {
      enrichmentIds.add(e.id);
    }
  }

  return MediaCascadePlan(
    parents: parents,
    doomed: doomed,
    survivors: survivors,
    enrichmentIds: enrichmentIds.toList(),
  );
}

/// The planned doomed rows that are still doomed now, read fresh.
///
/// The plan is applied after the deletion commits, and a row can be
/// relinked to a surviving parent in between (a sync pull, say). A row is
/// kept here while some logbook link names a live parent: links the
/// deletion's SET NULL cleared, and links still naming a dying parent, both
/// leave it doomed. A row already gone is dropped. The items are the fresh
/// reads, so a blob-delete intent is built from the row as it is now.
///
/// A pre-filter, not the guard: the delete that follows awaits a queue write
/// before it runs, and a relink can land in that gap too. The guard is
/// [mediaRowLivesOn] passed to the delete as `keepIf`, which judges each row
/// inside the delete's own transaction. This only spares the rows already
/// relinked the cost of a blob intent.
Future<List<domain.MediaItem>> recheckDoomed(
  AppDatabase db,
  MediaCascadePlan plan,
) async {
  final still = <domain.MediaItem>[];
  final repo = MediaOwnerLinkRepository(db: db);
  for (final chunk in _chunks([for (final m in plan.doomed) m.id])) {
    final owners = await repo.ownersOfMany(chunk);
    for (final row in await (db.select(
      db.media,
    )..where((m) => m.id.isIn(chunk))).get()) {
      final rowOwners = owners[row.id] ?? MediaOwners.none;
      if (!mediaRowLivesOn(row, rowOwners, plan.parents)) {
        still.add(mediaItemFromRow(row, null, rowOwners));
      }
    }
  }
  return still;
}

/// Removes each survivor's links to the parents a deletion removed,
/// tombstoned, and clears a dying signer with the row stamped, so peers take
/// the unlink rather than each dropping the link silently on its own
/// schedule (issue #1954).
///
/// Runs after the deletion commits, when the owner deletes have already
/// cascaded those links away locally with no tombstone; a link still there
/// (the plan ran before the parent was deleted) is removed and tombstoned.
/// The signer write clears the column only while it still names the dying
/// buddy (`NULLIF`), so a row re-signed since the plan keeps its new signer;
/// it is stamped either way, since the buddy's delete may already have
/// cleared it locally with no stamp.
///
/// Sends no local-change notice: the caller announces the whole deletion.
///
/// One transaction per survivor, so one row that cannot be written does not
/// roll the others back. A failure is rethrown after the rest have been
/// tried, so the caller still hears about it.
Future<void> unlinkMediaFromDeletedParents(
  AppDatabase db,
  SyncRepository sync,
  List<MediaSurvivor> survivors,
) async {
  if (survivors.isEmpty) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  final links = MediaOwnerLinkRepository(db: db, syncRepository: sync);
  Object? firstError;
  StackTrace? firstStack;
  var failed = 0;
  for (final s in survivors) {
    try {
      await db.transaction(() async {
        for (final owner in s.dyingOwners) {
          await links.unlink(s.id, owner, notify: false);
        }
        if (s.signerId == null) return;
        final written = await db.customUpdate(
          'UPDATE media SET signer_id = NULLIF(signer_id, ?), updated_at = ? '
          'WHERE id = ?',
          variables: [
            Variable<String>(s.signerId),
            Variable<int>(now),
            Variable<String>(s.id),
          ],
          updates: {db.media},
          updateKind: UpdateKind.update,
        );
        // Deleted since the plan: nothing to publish.
        if (written == 0) return;
        await sync.markRecordPending(
          entityType: 'media',
          recordId: s.id,
          localUpdatedAt: now,
        );
      });
    } on Object catch (e, stackTrace) {
      failed++;
      firstError ??= e;
      firstStack ??= stackTrace;
    }
  }
  if (firstError != null) {
    Error.throwWithStackTrace(
      StateError(
        '$failed of ${survivors.length} surviving media rows could not be '
        'unlinked: $firstError',
      ),
      firstStack!,
    );
  }
}
