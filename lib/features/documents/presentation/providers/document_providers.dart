import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import 'package:submersion/core/query/domain/query_node.dart';
import 'package:submersion/features/documents/query/document_query_entity.dart';
import 'package:submersion/features/query/presentation/providers/narrow_by_ids.dart';
import 'package:submersion/core/database/compaction/database_compaction_monitor.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/query/registry/query_entity.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/clearance_supersession.dart';
import 'package:submersion/features/documents/domain/document_expiry.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/domain/entities/document_page.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/notifications/presentation/providers/notification_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/shared_library/presentation/providers/shared_library_providers.dart';

final documentRepositoryProvider = Provider<DocumentRepository>(
  (ref) => DocumentRepository(),
);

/// The active diver's documents filed under [owner].
final documentsForOwnerProvider =
    FutureProvider.family<List<Document>, DocumentOwner>((ref, owner) async {
      final repo = ref.watch(documentRepositoryProvider);
      ref.invalidateSelfWhen(repo.watchChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return repo.getForOwner(owner, diverId: diverId);
    });

/// Every document of the active diver, labelled with its owner.
final allDocumentsProvider = FutureProvider<List<DocumentListEntry>>((
  ref,
) async {
  final repo = ref.watch(documentRepositoryProvider);
  invalidateOnDocumentListChanges(ref);
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const [];
  return repo.getAllForDiver(diverId);
});

/// The documents shared with the site libraries the active diver belongs
/// to (issue #4713), for the Documents page's Shared libraries filter.
final sharedLibraryDocumentsProvider = FutureProvider<List<DocumentListEntry>>((
  ref,
) async {
  final repo = ref.watch(documentRepositoryProvider);
  invalidateOnDocumentListChanges(ref);
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return const [];
  // Which libraries the profile belongs to decides the list as much as the
  // documents do: joining one already on this device changes only that.
  await ref.watch(currentMembershipsProvider.future);
  return repo.getSharedForDiver(diverId);
});

/// Rebuilds [ref]'s provider whenever [allDocumentsProvider] would refresh,
/// for a read of some of the same entries (Global Search's rows, issue
/// #4247): a document, its pages, or the record it is filed under.
void invalidateOnDocumentListChanges(Ref ref) {
  final repo = ref.read(documentRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchChanges());
  ref.invalidateSelfWhen(repo.watchOwnerChanges());
}

/// The Documents page's query (#3882): words and the document fields, from
/// its search row.
final documentQueryProvider = StateProvider<QueryNode?>((ref) => null);

/// Every document of the active diver that [documentQueryProvider] keeps.
final filteredDocumentsProvider = Provider<AsyncValue<List<DocumentListEntry>>>(
  (ref) => narrowByQuery(
    ref,
    ref.watch(allDocumentsProvider),
    documentQueryEntity,
    ref.watch(documentQueryProvider),
    (e) => e.document.id,
  ),
);

/// [documentQueryEntity] without its diver scope: a shared library
/// document belongs to no diver. The list it narrows is already the
/// diver's libraries' documents, so nothing else is reached.
final _sharedDocumentQueryEntity = QueryEntity(
  subject: documentQueryEntity.subject,
  table: documentQueryEntity.table,
  idColumn: documentQueryEntity.idColumn,
  scopesHopsToDiver: documentQueryEntity.scopesHopsToDiver,
  fields: documentQueryEntity.fields,
  relations: documentQueryEntity.relations,
  textSearchSql: documentQueryEntity.textSearchSql,
  textSearchTables: documentQueryEntity.textSearchTables,
  textSearchExpansions: documentQueryEntity.textSearchExpansions,
  plainWords: documentQueryEntity.plainWords,
);

/// [sharedLibraryDocumentsProvider] narrowed by the Documents page's query,
/// as [filteredDocumentsProvider] narrows the diver's own (issue #4713).
final filteredSharedLibraryDocumentsProvider =
    Provider<AsyncValue<List<DocumentListEntry>>>(
      (ref) => narrowByQuery(
        ref,
        ref.watch(sharedLibraryDocumentsProvider),
        _sharedDocumentQueryEntity,
        ref.watch(documentQueryProvider),
        (e) => e.document.id,
      ),
    );

final documentByIdProvider = FutureProvider.family<Document?, String>((
  ref,
  id,
) async {
  final repo = ref.watch(documentRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchChanges());
  return repo.getById(id);
});

/// One document with the name of what it is filed under.
final documentEntryProvider = FutureProvider.family<DocumentListEntry?, String>(
  (ref, id) async {
    final repo = ref.watch(documentRepositoryProvider);
    ref.invalidateSelfWhen(repo.watchChanges());
    ref.invalidateSelfWhen(repo.watchOwnerChanges());
    return repo.getEntryById(id);
  },
);

/// A document's pages without their content, so a document opens at the
/// same cost however many it holds: [documentPageContentProvider] reads
/// what is on screen.
final documentPagesProvider = FutureProvider.autoDispose
    .family<List<DocumentPage>, String>((ref, id) async {
      final repo = ref.watch(documentRepositoryProvider);
      ref.invalidateSelfWhen(repo.watchChanges());
      return repo.getPages(id, withBytes: false);
    });

/// The width the editor strip decodes a stored image to.
const documentPageStripImageWidth = 300;

/// The width a list thumbnail decodes a stored image to.
const documentPageThumbnailImageWidth = 144;

/// Drops the decoded images of [bytes] from the image cache, whose keys would
/// otherwise keep the bytes alive. Nothing can reach those entries again: a
/// page read later is a new buffer, and the cache compares buffers by identity.
void _evictDecodedImages(Uint8List bytes) {
  final original = MemoryImage(bytes);
  for (final image in <ImageProvider>[
    original,
    ResizeImage(original, width: documentPageStripImageWidth),
    ResizeImage(original, width: documentPageThumbnailImageWidth),
  ]) {
    unawaited(image.evict());
  }
}

/// One stored page's content (up to 10 MB), released with its decoded images
/// once nothing shows the page.
// no-tick: the key is the page's version. Every write to a page moves its hlc
// (a save, a sync pull, a change log revert), and the ticking page list then
// asks for a new key, so an unrelated write rereads no content.
final documentPageContentProvider = FutureProvider.autoDispose
    .family<Uint8List?, DocumentPageContentKey>((ref, key) async {
      Uint8List? content;
      ref.onDispose(() {
        if (content case final bytes?) _evictDecodedImages(bytes);
      });
      final repo = ref.watch(documentRepositoryProvider);
      return content = await repo.getPageContent(key.id);
    });

/// A thumbnail's first page, without its content; released with the tile
/// that shows it.
final documentFirstPageProvider = FutureProvider.autoDispose
    .family<DocumentPage?, String>((ref, id) async {
      final repo = ref.watch(documentRepositoryProvider);
      ref.invalidateSelfWhen(repo.watchChanges());
      return repo.getFirstPage(id);
    });

/// Non-insurance documents of the active diver that are expired or due,
/// expired first, then soonest. Insurance has its own home chip, and a
/// medical clearance a later one supersedes needs no attention (#4541).
final attentionDocumentsProvider =
    FutureProvider<List<(Document, DocumentExpiryStatus)>>((ref) async {
      final repo = ref.watch(documentRepositoryProvider);
      ref.invalidateSelfWhen(repo.watchChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      if (diverId == null) return const [];
      final now = DateTime.now();
      final out = [
        for (final d in await repo.getRemindingForDiver(diverId))
          if (d.type != DocumentType.insurance)
            (d, documentExpiryStatus(d, now)),
      ].where((e) => e.$2.needsAttention).toList();
      out.sort((a, b) => a.$2.daysLeft!.compareTo(b.$2.daysLeft!));
      return out;
    });

/// The active diver's own current medical clearance (issue #4994), the
/// one the home Medical light names and opens; null when they have none.
final currentMedicalClearanceProvider = FutureProvider<Document?>((ref) async {
  final repo = ref.watch(documentRepositoryProvider);
  ref.invalidateSelfWhen(repo.watchChanges());
  final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
  if (diverId == null) return null;
  return ownCurrentClearance(await repo.getMedicalClearancesForDiver(diverId));
});

/// Writes from the documents UI, with the side effects every write needs.
class DocumentMutations {
  final Ref _ref;

  DocumentMutations(this._ref);

  DocumentRepository get _repo => _ref.read(documentRepositoryProvider);

  /// [tagIds], when given, become the document's exact tag set; null
  /// leaves its tags alone.
  Future<Document> save(
    Document document,
    List<DocumentPage> pages, {
    List<String>? tagIds,
  }) async {
    final saved = await _repo.save(document, pages, tagIds: tagIds);
    await _rearm(saved);
    return saved;
  }

  /// Deletes [id]; the repository cancels its reminders on every delete,
  /// and names the diver of a deleted medical clearance so the one it
  /// superseded reminds again (#4541, #4609). A document can hold tens of
  /// MB of pages, so a delete is when the next launch may be worth a
  /// compaction.
  Future<void> delete(String id) async {
    await _repo.delete(id);
    unawaited(_ref.read(databaseCompactionMonitorProvider)());
  }

  /// Puts documents an undone delete removed back, with the reminders the
  /// delete cancelled.
  Future<void> restoreSnapshot(List<DocumentSnapshotEntry> snapshot) async {
    await _repo.restoreSnapshot(snapshot);
    await rearmReminders([for (final entry in snapshot) entry.document]);
  }

  /// Re-arms the reminders of [documents] that came back without going
  /// through [save] (a restore inside another feature's undo). A medical
  /// clearance re-arms its diver's whole set (#4541), so once per diver.
  Future<void> rearmReminders(Iterable<Document> documents) async {
    final clearanceDivers = <String>{};
    for (final document in documents) {
      final diverId = document.diverId;
      // A library document reminds no one (issue #4713).
      if (diverId == null) continue;
      if (document.type == DocumentType.medicalClearance &&
          !clearanceDivers.add(diverId)) {
        continue;
      }
      await _rearm(document);
    }
  }

  /// Keeps [document]'s expiry reminders in step with it. A reminder
  /// failure never fails the write: the next full reschedule repairs it.
  Future<void> _rearm(Document document) async {
    try {
      await _ref
          .read(notificationSchedulerProvider)
          .updateForDocument(document, _ref.read(settingsProvider));
    } catch (e, stackTrace) {
      _log.warning(
        'Document reminder update failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  static final _log = LoggerService.forClass(DocumentMutations);
}

final documentMutationsProvider = Provider<DocumentMutations>(
  (ref) => DocumentMutations(ref),
);
