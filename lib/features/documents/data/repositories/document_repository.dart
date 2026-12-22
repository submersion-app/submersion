import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/existing_row_ids.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/documents/data/repositories/document_owner_options_repository.dart';
import 'package:submersion/features/certifications/domain/certification_title.dart';
import 'package:submersion/features/documents/data/repositories/document_owner_link_repository.dart';
import 'package:submersion/features/documents/data/repositories/document_row_mapper.dart';
import 'package:submersion/features/documents/data/services/clearance_delete_events.dart';
import 'package:submersion/features/documents/domain/clearance_supersession.dart';
import 'package:submersion/features/documents/domain/document_ids.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/domain/entities/document_page.dart';
import 'package:submersion/core/services/notification_service.dart';
import 'package:submersion/features/tags/data/repositories/tag_link_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart'
    show TagScope;

part 'document_clearance_queries.dart';

/// A document as the global list shows it.
class DocumentListEntry {
  final Document document;

  /// Name of the record the document is filed under; null when personal,
  /// or for an unnumbered dive with no name or site. A dive reads as its
  /// number and its name or site (`#142 · Blue Hole`), as the picker lists
  /// it (#3391). For a certification this is the stored name, empty when it
  /// has no custom title; [withOwnerLabel] puts the title derived from
  /// [certification] in its place (issue #3366).
  final String? ownerLabel;
  final int pageCount;

  /// A dive owner's wall-clock date, shown after [ownerLabel] in the
  /// diver's date format; null for every other owner.
  final DateTime? ownerDate;

  /// What the owning certification's title is made from; null unless the
  /// document is filed under a certification that still exists.
  final CertificationTitleFields? certification;

  const DocumentListEntry(
    this.document,
    this.ownerLabel,
    this.pageCount, {
    this.ownerDate,
    this.certification,
  });

  /// This entry with its owner shown as [label].
  DocumentListEntry withOwnerLabel(String label) => DocumentListEntry(
    document,
    label,
    pageCount,
    ownerDate: ownerDate,
    certification: certification,
  );
}

typedef CardImages = ({Uint8List? front, Uint8List? back});

/// A document, its pages and its tag ids (issue #1970), captured before an
/// undoable delete.
typedef DocumentSnapshotEntry = ({
  Document document,
  List<DocumentPage> pages,
  List<String> tagIds,
});

/// The documents store (issue #2613): documents, their pages, and the two
/// read models other features build on (a diver's primary insurance and
/// latest clearance, a certification's card images).
class DocumentRepository with _DocumentClearanceQueries {
  /// [cancelReminders] cancels a deleted document's expiry reminders; it
  /// defaults to the platform notifications (a no-op on desktop).
  /// [clearancesDeleted] gets the medical clearances a delete took, by
  /// diver (#4609), so the one each superseded can remind again; it
  /// defaults to [ClearanceDeleteEvents], which the app re-arms from.
  DocumentRepository({
    Future<void> Function(String documentId)? cancelReminders,
    void Function(Map<String, Set<String>> deletedByDiver)? clearancesDeleted,
  }) : _cancelReminders =
           cancelReminders ??
           NotificationService.instance.cancelDocumentReminders,
       _clearancesDeleted = clearancesDeleted ?? ClearanceDeleteEvents.notify;

  final Future<void> Function(String documentId) _cancelReminders;
  final void Function(Map<String, Set<String>> deletedByDiver)
  _clearancesDeleted;

  /// Cancels the reminders of documents a caller deleted without going
  /// through this repository (the diver delete's raw steps).
  Future<void> cancelRemindersFor(Iterable<String> documentIds) async {
    for (final id in documentIds) {
      try {
        await _cancelReminders(id);
      } catch (e, stackTrace) {
        _log.warning(
          'Could not cancel reminders of document $id',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
  }

  @override
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _tagLinks = TagLinkRepository(TagScope.documents);
  final _log = LoggerService.forClass(DocumentRepository);

  static const _docEntity = 'documents';

  /// Ids per `IN (...)` list, well under SQLite's bound-variable limit.
  static const _inListChunk = 500;
  static const _pageEntity = 'documentPages';

  /// Fires on any write to documents or their pages, and on a certification
  /// edit: a certification owner's title is derived from its row (#3366).
  Stream<void> watchChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.documents),
      TableUpdateQuery.onTable(_db.documentPages),
      // What a document is filed under (issue #5272): a record's card and
      // a sync write these links alone.
      TableUpdateQuery.onTable(_db.documentOwnerLinks),
      TableUpdateQuery.onTable(_db.certifications),
    ]),
  );

  /// Ticks when a record a document can be filed under changes, so the
  /// owner labels of [getAllForDiver] and [getEntryById] follow a rename
  /// (a dive's number, name, date or site, #3391). Kept apart from
  /// [watchChanges] so page content is not reread on every dive write, and
  /// debounced like the dive list's ticks so a sync's write burst refreshes
  /// the labels once, on the settled rows.
  Stream<void> watchOwnerChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          for (final table in <ResultSetImplementation>[
            _db.diveSites,
            _db.trips,
            _db.equipment,
            _db.courses,
            _db.certifications,
            _db.buddies,
            _db.diveCenters,
            _db.dives,
          ])
            TableUpdateQuery.onTable(table),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

  Future<Document?> getById(String id) async {
    final row = await (_db.select(
      _db.documents,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return documentFromRow(row, owners: await _links.ownersOf(id));
  }

  /// The records each document is filed under (issue #5272).
  DocumentOwnerLinkRepository get _links =>
      DocumentOwnerLinkRepository(syncRepository: _syncRepository);

  /// [docs] with their owners.
  @override
  Future<List<Document>> _withOwners(List<Document> docs) async {
    if (docs.isEmpty) return docs;
    final owners = await _links.ownersOfMany(docs.map((d) => d.id));
    return [for (final d in docs) d.copyWith(owners: owners[d.id] ?? const [])];
  }

  /// SQL for "a shared site library [viewer] belongs to" (issue #4713);
  /// [viewer] is a placeholder or a column.
  static String _libraryOfMember(String viewer) =>
      'shared_library_id IN (SELECT library_id FROM '
      'shared_library_memberships WHERE diver_id = $viewer)';

  /// The documents [owner] holds, optionally only those [diverId] sees: its
  /// own, and the ones shared with a site library it belongs to.
  Future<List<Document>> getForOwner(
    DocumentOwner owner, {
    String? diverId,
  }) async {
    // Filed under [owner] by a link (issue #5272); Personal is no link.
    final filed = owner.isPersonal
        ? 'NOT ${DocumentOwnerLinkRepository.hasAnyOwnerSql(alias: 'documents')}'
        : DocumentOwnerLinkRepository.ownedBySql(
            owner.kind,
            alias: 'documents',
          );
    final visible = owner.isPersonal
        ? 'AND diver_id = ? '
        : 'AND (diver_id = ? OR ${_libraryOfMember('?')}) ';
    final docs = await _db
        .customSelect(
          'SELECT * FROM documents WHERE $filed '
          '${diverId == null ? '' : visible}'
          'ORDER BY ${_documentOrder()}',
          variables: [
            if (!owner.isPersonal) Variable.withString(owner.id!),
            if (diverId != null) ...[
              Variable.withString(diverId),
              if (!owner.isPersonal) Variable.withString(diverId),
            ],
          ],
          readsFrom: {
            _db.documents,
            _db.documentOwnerLinks,
            _db.sharedLibraryMemberships,
          },
        )
        .map((r) => documentFromRow(_db.documents.map(r.data)))
        .get();
    return _withOwners(docs);
  }

  /// Every document of [diverId], with a display label for its owner, or
  /// only those of [ids] when named (Global Search's few rows, issue #4247).
  Future<List<DocumentListEntry>> getAllForDiver(
    String diverId, {
    List<String>? ids,
  }) async {
    if (ids == null) return _entries('d.diver_id = ?', [diverId]);
    if (ids.isEmpty) return const [];
    return _entries(
      'd.diver_id = ? AND d.id IN (${List.filled(ids.length, '?').join(', ')})',
      [diverId, ...ids],
    );
  }

  /// The documents shared with the site libraries [diverId] belongs to,
  /// with their site's name as the owner label (issue #4713).
  Future<List<DocumentListEntry>> getSharedForDiver(String diverId) =>
      _entries('d.${_libraryOfMember('?')}', [diverId]);

  /// One document with its owner label, for the detail page.
  Future<DocumentListEntry?> getEntryById(String id) async =>
      (await _entries('d.id = ?', [id])).firstOrNull;

  /// SQL for the first record of [column] the document row `d` is filed
  /// under, or NULL.
  static String _first(String column) =>
      '(SELECT dol.$column FROM document_owner_links dol '
      'WHERE dol.document_id = d.id AND dol.$column IS NOT NULL '
      'ORDER BY dol.created_at, dol.id LIMIT 1)';

  Future<List<DocumentListEntry>> _entries(
    String where,
    List<String> args,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT d.*, '
          '(SELECT COUNT(*) FROM document_pages p WHERE p.document_id = d.id) '
          'AS page_count, '
          'COALESCE(s.name, t.name, e.name, c.name, cert.name, '
          // A buddy owner with its suffix (issue #5795), as buddyLabel
          // formats it; null when no buddy is joined.
          // TRIM with tab, LF and CR too, as Dart's trim reads blanks.
          "b.name || CASE WHEN TRIM(COALESCE(b.name_suffix, ''), "
          "' ' || char(9, 10, 13)) = '' THEN '' ELSE ' (' || "
          "TRIM(b.name_suffix, ' ' || char(9, 10, 13)) || ')' END, "
          'dc.name) AS owner_label, '
          'dv.id AS owner_dive_id, dv.dive_number AS owner_dive_number, '
          'dv.name AS owner_dive_name, dvs.name AS owner_dive_site, '
          'dv.dive_date_time AS owner_dive_date_time, '
          'cert.name AS cert_name, cert.agency AS cert_agency, '
          'cert.level AS cert_level '
          'FROM documents d '
          // Each to the document's first link of that kind (issue #5272):
          // the list's label names the first record it is filed under.
          'LEFT JOIN dive_sites s ON s.id = ${_first('site_id')} '
          'LEFT JOIN trips t ON t.id = ${_first('trip_id')} '
          'LEFT JOIN equipment e ON e.id = ${_first('equipment_id')} '
          'LEFT JOIN courses c ON c.id = ${_first('course_id')} '
          'LEFT JOIN certifications cert '
          'ON cert.id = ${_first('certification_id')} '
          'LEFT JOIN buddies b ON b.id = ${_first('buddy_id')} '
          'LEFT JOIN dive_centers dc ON dc.id = ${_first('dive_center_id')} '
          'LEFT JOIN dives dv ON dv.id = ${_first('dive_id')} '
          'LEFT JOIN dive_sites dvs ON dvs.id = dv.site_id '
          'WHERE $where '
          'ORDER BY ${_documentOrder('d.')}',
          variables: [for (final arg in args) Variable.withString(arg)],
          readsFrom: {_db.documents, _db.documentPages, _db.documentOwnerLinks},
        )
        .get();
    final owners = await _links.ownersOfMany(
      rows.map((r) => r.read<String>('id')),
    );
    DocumentListEntry entry(QueryRow r) {
      final document = documentFromRow(
        _db.documents.map(r.data),
        owners: owners[r.read<String>('id')] ?? const [],
      );
      final pageCount = r.read<int>('page_count');
      final diveId = r.readNullable<String>('owner_dive_id');
      if (diveId == null) {
        return DocumentListEntry(
          document,
          r.readNullable<String>('owner_label'),
          pageCount,
          certification: switch (r.readNullable<String>('cert_agency')) {
            final agency? => (
              name: r.read<String>('cert_name'),
              agency: agency,
              level: r.readNullable<String>('cert_level'),
            ),
            null => null,
          },
        );
      }
      final dive = DocumentOwnerOption.dive(
        diveId,
        number: r.readNullable<int>('owner_dive_number'),
        name: r.readNullable<String>('owner_dive_name'),
        site: r.readNullable<String>('owner_dive_site'),
        dateTimeMillis: r.read<int>('owner_dive_date_time'),
      );
      return DocumentListEntry(
        document,
        dive.name.isEmpty ? null : dive.name,
        pageCount,
        ownerDate: dive.date,
      );
    }

    return [for (final r in rows) entry(r)];
  }

  /// A document's pages in order. [withBytes] false reads every column but
  /// the content, so listing pages costs no BLOB reads; [getPageContent]
  /// then reads a page when it is shown.
  Future<List<DocumentPage>> getPages(
    String documentId, {
    bool withBytes = true,
  }) async {
    if (!withBytes) return _pagesWithoutBytes(documentId);
    final rows =
        await (_db.select(_db.documentPages)
              ..where((t) => t.documentId.equals(documentId))
              ..orderBy([(t) => OrderingTerm(expression: t.pageIndex)]))
            .get();
    return [for (final r in rows) pageFromRow(r)];
  }

  /// The first page without its content, for a thumbnail.
  Future<DocumentPage?> getFirstPage(String documentId) async =>
      (await _pagesWithoutBytes(documentId, limit: 1)).firstOrNull;

  Future<List<DocumentPage>> _pagesWithoutBytes(
    String documentId, {
    int? limit,
  }) async {
    final t = _db.documentPages;
    final query = _db.selectOnly(t)
      ..addColumns([
        t.id,
        t.documentId,
        t.pageIndex,
        t.side,
        t.fileName,
        t.mimeType,
        t.sizeBytes,
        t.createdAt,
        t.updatedAt,
        t.hlc,
        t.libraryFileId,
      ])
      ..where(t.documentId.equals(documentId))
      ..orderBy([OrderingTerm(expression: t.pageIndex)]);
    if (limit != null) query.limit(limit);
    return [
      for (final r in await query.get())
        DocumentPage(
          id: r.read(t.id)!,
          documentId: r.read(t.documentId)!,
          pageIndex: r.read(t.pageIndex)!,
          side: DocumentPageSide.fromStorage(r.read(t.side)),
          fileName: r.read(t.fileName)!,
          mimeType: r.read(t.mimeType)!,
          sizeBytes: r.read(t.sizeBytes)!,
          createdAt: DateTime.fromMillisecondsSinceEpoch(r.read(t.createdAt)!),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r.read(t.updatedAt)!),
          hlc: r.read(t.hlc),
          libraryFileId: r.read(t.libraryFileId),
        ),
    ];
  }

  /// One page's content, up to 10 MB; null when the page is gone.
  Future<Uint8List?> getPageContent(String pageId) =>
      (_db.selectOnly(_db.documentPages)
            ..addColumns([_db.documentPages.bytes])
            ..where(_db.documentPages.id.equals(pageId)))
          .map((r) => r.read(_db.documentPages.bytes))
          .getSingleOrNull();

  /// Saves [document] and makes [pages] its exact page list, in order: new
  /// pages (empty id) are inserted, kept pages updated only when changed,
  /// missing ones deleted and tombstoned. A page with no bytes keeps its
  /// stored content, and is skipped when it has been deleted since it was
  /// listed. [tagIds], when given, become the document's exact tag set
  /// (issue #1970); null leaves its tags alone. One transaction.
  Future<Document> save(
    Document document,
    List<DocumentPage> pages, {
    List<String>? tagIds,
    bool notify = true,
  }) async {
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final isNew = document.id.isEmpty;
    final id = isNew ? _uuid.v4() : document.id;
    final doc = document.copyWith(
      id: id,
      createdAt: isNew ? now : document.createdAt,
      updatedAt: now,
      isPrimary: document.type == DocumentType.insurance && document.isPrimary,
    );
    try {
      await _db.transaction(() async {
        // A library document has no diver, so no primary to clear.
        final primaryOf = doc.isPrimary ? doc.diverId : null;
        if (primaryOf != null) {
          await _clearOtherPrimaries(primaryOf, id, nowMs);
        }
        await _db
            .into(_db.documents)
            .insertOnConflictUpdate(documentCompanion(doc, updatedAt: nowMs));
        // A shared library document travels by its library, never by the
        // personal sync (issue #4713): no clock, no tombstones.
        final library = doc.isShared;
        if (!library) {
          await _syncRepository.markRecordPending(
            entityType: _docEntity,
            recordId: id,
            localUpdatedAt: nowMs,
          );
        }
        await _replacePages(id, pages, nowMs, library: library);
        // The records it is filed under (issue #5272): exactly [doc]'s. A
        // library document keeps its site link, written by its bridge.
        if (library) {
          await _links.addAll(id, doc.owners);
        } else {
          await _links.replaceAll(id, doc.owners);
        }
        if (tagIds != null) {
          await _tagLinks.replaceTags(id, tagIds, notify: false);
        }
      });
      if (notify) SyncEventBus.notifyLocalChange();
      return doc;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save document $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<void> _clearOtherPrimaries(
    String diverId,
    String keepId,
    int now,
  ) async {
    final others =
        await (_db.select(_db.documents)..where(
              (t) =>
                  t.diverId.equals(diverId) &
                  t.type.equals(DocumentType.insurance.storage) &
                  t.isPrimary.equals(true) &
                  t.id.equals(keepId).not(),
            ))
            .get();
    for (final o in others) {
      await (_db.update(_db.documents)..where((t) => t.id.equals(o.id))).write(
        DocumentsCompanion(
          isPrimary: const Value(false),
          updatedAt: Value(now),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: _docEntity,
        recordId: o.id,
        localUpdatedAt: now,
      );
    }
  }

  Future<void> _replacePages(
    String documentId,
    List<DocumentPage> pages,
    int now, {
    bool library = false,
  }) async {
    // Without content: a stored page's bytes are read only to compare them
    // with a replacement of the same size.
    final existing = {
      for (final p in await _pagesWithoutBytes(documentId)) p.id: p,
    };
    final keptIds = <String>{};
    for (final (index, page) in pages.indexed) {
      final pageId = page.id.isEmpty ? _uuid.v4() : page.id;
      keptIds.add(pageId);
      final old = existing[pageId];
      final bytes = page.bytes;
      if (bytes == null && old == null) {
        if (page.id.isEmpty) {
          throw ArgumentError('page $pageId has no content');
        }
        // Deleted since it was listed (a sync pull while the editor was
        // open): the deletion stands, and the rest of the save goes ahead.
        continue;
      }
      final contentChanged =
          bytes != null &&
          (old == null ||
              old.sizeBytes != bytes.length ||
              !const ListEquality<int>().equals(
                await getPageContent(pageId),
                bytes,
              ));
      if (!contentChanged) {
        if (old!.pageIndex == index && old.side == page.side) continue;
        // Moved or relabelled: the stored content stays as it is.
        await (_db.update(
          _db.documentPages,
        )..where((t) => t.id.equals(pageId))).write(
          DocumentPagesCompanion(
            pageIndex: Value(index),
            side: Value(page.side?.name),
            updatedAt: Value(now),
          ),
        );
      } else {
        await _db
            .into(_db.documentPages)
            .insertOnConflictUpdate(
              DocumentPagesCompanion(
                id: Value(pageId),
                documentId: Value(documentId),
                pageIndex: Value(index),
                side: Value(page.side?.name),
                fileName: Value(page.fileName),
                mimeType: Value(page.mimeType),
                sizeBytes: Value(bytes.length),
                bytes: Value(bytes),
                createdAt: Value(old?.createdAt.millisecondsSinceEpoch ?? now),
                updatedAt: Value(now),
                // New bytes are a new library file (issue #4713).
                libraryFileId: const Value(null),
              ),
            );
      }
      if (!library) {
        await _syncRepository.markRecordPending(
          entityType: _pageEntity,
          recordId: pageId,
          localUpdatedAt: now,
        );
      }
    }
    final gone = [
      for (final id in existing.keys)
        if (!keptIds.contains(id)) id,
    ];
    if (gone.isEmpty) return;
    await (_db.delete(_db.documentPages)..where((t) => t.id.isIn(gone))).go();
    if (library) return;
    await _syncRepository.logDeletions(
      entityType: _pageEntity,
      recordIds: gone,
    );
  }

  Future<void> delete(String id) async {
    await _db.transaction(() => _deleteIds([id]));
    SyncEventBus.notifyLocalChange();
  }

  /// Takes every document off an owner that is being deleted, tombstoned,
  /// and deletes the ones filed under nothing else (issue #5272): a
  /// document still filed under another record stays there. Owner delete
  /// paths call this inside their own transaction, before deleting the
  /// owner: its links would otherwise cascade with no tombstone.
  Future<void> deleteForOwner(DocumentOwnerKind kind, String ownerId) =>
      deleteForOwners(kind, [ownerId]);

  Future<void> deleteForOwners(
    DocumentOwnerKind kind,
    List<String> ownerIds,
  ) async {
    if (!kDocumentOwnerColumns.containsKey(kind)) {
      throw ArgumentError.value(kind, 'kind', 'needs an owner kind');
    }
    if (ownerIds.isEmpty) return;
    final byOwner = {
      for (final ownerId in ownerIds.toSet())
        DocumentOwner(kind, ownerId): await _links.documentIdsOf(
          DocumentOwner(kind, ownerId),
        ),
    };
    final affected = {for (final ids in byOwner.values) ...ids};
    // A shared library document never touches personal sync (issue
    // #4713), its links included: it goes whole below, untombstoned, and
    // only a diver's own document is unlinked here, tombstoned.
    final library = await _libraryAmong(affected.toList());
    for (final MapEntry(key: owner, value: ids) in byOwner.entries) {
      for (final id in ids) {
        if (!library.contains(id)) await _links.unlink(id, owner);
      }
    }
    final stillFiled = await _links.ownersOfMany(affected);
    await _deleteIds([
      for (final id in affected)
        if (library.contains(id) || (stillFiled[id]?.isEmpty ?? true)) id,
    ]);
  }

  Future<void> _deleteIds(List<String> ids) async {
    if (ids.isEmpty) return;
    // Read before the rows go: afterwards nothing says whose they were.
    final clearances = await _clearancesByDiverOf(ids);
    // A shared library document was never on the personal-sync wire: its
    // rows go without a tombstone (issue #4713).
    final library = await _libraryAmong(ids);
    if (library.isNotEmpty) {
      for (final chunk in library.toList().slices(_inListChunk)) {
        await (_db.delete(
          _db.documentTags,
        )..where((t) => t.documentId.isIn(chunk))).go();
        await (_db.delete(
          _db.documentOwnerLinks,
        )..where((t) => t.documentId.isIn(chunk))).go();
        await (_db.delete(
          _db.documentPages,
        )..where((t) => t.documentId.isIn(chunk))).go();
        await (_db.delete(_db.documents)..where((t) => t.id.isIn(chunk))).go();
      }
      ids = [
        for (final id in ids)
          if (!library.contains(id)) id,
      ];
    }
    final pageIds = <String>[];
    for (final chunk in ids.slices(_inListChunk)) {
      pageIds.addAll(
        await (_db.selectOnly(_db.documentPages)
              ..addColumns([_db.documentPages.id])
              ..where(_db.documentPages.documentId.isIn(chunk)))
            .map((r) => r.read(_db.documentPages.id)!)
            .get(),
      );
      await (_db.delete(
        _db.documentPages,
      )..where((t) => t.documentId.isIn(chunk))).go();
      // The cascade would remove the tag and owner links too, but writes no
      // tombstone.
      await _tagLinks.deleteLinksFor(chunk);
      await _links.unlinkAllFor(chunk);
      await (_db.delete(_db.documents)..where((t) => t.id.isIn(chunk))).go();
    }
    await _syncRepository.logDeletions(
      entityType: _pageEntity,
      recordIds: pageIds,
    );
    await _syncRepository.logDeletions(entityType: _docEntity, recordIds: ids);
    // Every delete path comes through here, owner deletes included, so a
    // deleted permit can never still announce its expiry, and a deleted
    // clearance always hands its reminders back to the one it superseded.
    for (final id in ids) {
      try {
        await _cancelReminders(id);
      } catch (e, stackTrace) {
        _log.warning(
          'Could not cancel reminders of document $id',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }
    if (clearances.isEmpty) return;
    try {
      _clearancesDeleted(clearances);
    } catch (e, stackTrace) {
      _log.warning(
        'Could not re-arm the clearances of ${clearances.keys}',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Moves every document of [fromIds] to [toId], for a merge that is
  /// about to delete [fromIds]: filed under [toId], off [fromIds]. Returns
  /// document id -> its first previous owner id, for [restoreOwners] on
  /// undo.
  Future<Map<String, String>> reassignOwner(
    DocumentOwnerKind kind,
    List<String> fromIds,
    String toId,
  ) async {
    final found = await _ownersOf(kind, fromIds);
    // A shared library document stays filed on its library site.
    final library = await _libraryAmong(found.keys.toList());
    final moves = {
      for (final e in found.entries)
        if (!library.contains(e.key)) e.key: e.value,
    };
    final from = fromIds.toSet();
    await _db.transaction(() async {
      for (final id in moves.keys) {
        await _links.link(id, DocumentOwner(kind, toId));
        for (final owner in await _links.ownersOf(id)) {
          if (owner.kind == kind && from.contains(owner.id)) {
            await _links.unlink(id, owner);
          }
        }
      }
    });
    return moves;
  }

  /// Puts each document of [owners] (document id -> owner id) back under
  /// that owner, and off [movedTo] when the merge put it there: the undo
  /// of [reassignOwner].
  Future<void> restoreOwners(
    DocumentOwnerKind kind,
    Map<String, String> owners, {
    String? movedTo,
  }) async {
    await _db.transaction(() async {
      for (final MapEntry(key: id, value: ownerId) in owners.entries) {
        await _links.link(id, DocumentOwner(kind, ownerId));
        if (movedTo != null && movedTo != ownerId) {
          await _links.unlink(id, DocumentOwner(kind, movedTo));
        }
      }
    });
  }

  /// Files each of [documentIds] under [owner] too, keeping its other
  /// records (issue #5272; a sitting on the record holds the link until
  /// Save, issue #4527). A shared library document keeps its one site
  /// (issue #4713).
  Future<void> linkOwner(DocumentOwner owner, List<String> documentIds) async {
    if (documentIds.isEmpty || owner.isPersonal) return;
    final library = await _libraryAmong(documentIds);
    if (library.isNotEmpty) {
      throw StateError('shared library documents keep their site: $library');
    }
    await _db.transaction(() async {
      for (final id in documentIds) {
        await _links.link(id, owner);
      }
    });
  }

  /// Takes each of [documentIds] off [owner] alone, tombstoned; one filed
  /// under nothing else becomes Personal.
  Future<void> unlinkOwner(
    DocumentOwner owner,
    List<String> documentIds,
  ) async {
    if (documentIds.isEmpty || owner.isPersonal) return;
    await _db.transaction(() async {
      for (final id in documentIds) {
        await _links.unlink(id, owner);
      }
    });
  }

  /// The shared library documents among [ids].
  Future<Set<String>> _libraryAmong(List<String> ids) async {
    final out = <String>{};
    for (final chunk in ids.slices(_inListChunk)) {
      final rows =
          await (_db.selectOnly(_db.documents)
                ..addColumns([_db.documents.id])
                ..where(
                  _db.documents.id.isIn(chunk) &
                      _db.documents.sharedLibraryId.isNotNull(),
                ))
              .get();
      out.addAll(rows.map((r) => r.read(_db.documents.id)!));
    }
    return out;
  }

  Future<Map<String, String>> _ownersOf(
    DocumentOwnerKind kind,
    List<String> ownerIds,
  ) async {
    final column = kDocumentOwnerColumns[kind];
    if (column == null) {
      throw ArgumentError.value(kind, 'kind', 'needs an owner kind');
    }
    final out = <String, String>{};
    // Chunked under SQLite's bound-variable limit: a bulk dive delete or
    // merge can pass thousands of ids (#1953). By the owner links (issue
    // #5272); a document on two of them maps to the first.
    for (final chunk in ownerIds.slices(_inListChunk)) {
      final placeholders = List.filled(chunk.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT document_id AS id, $column AS owner '
            'FROM document_owner_links WHERE $column IN ($placeholders) '
            'ORDER BY created_at, id',
            variables: [for (final o in chunk) Variable.withString(o)],
          )
          .get();
      for (final r in rows) {
        out.putIfAbsent(r.read<String>('id'), () => r.read<String>('owner'));
      }
    }
    return out;
  }

  /// The documents of [ownerIds] with their pages and tags, for an
  /// undoable delete to hand back to [restoreSnapshot].
  Future<List<DocumentSnapshotEntry>> captureForOwners(
    DocumentOwnerKind kind,
    List<String> ownerIds,
  ) async {
    final ids = (await _ownersOf(kind, ownerIds)).keys.toList();
    final tagIds = await _tagLinks.getTagIdsByItem(ids);
    return [
      for (final id in ids)
        if (await getById(id) case final doc?)
          (
            document: doc,
            pages: await getPages(id),
            tagIds: tagIds[id] ?? const <String>[],
          ),
    ];
  }

  /// Re-creates captured documents and pages after an undone delete. Each
  /// is saved with a fresh clock, which beats the delete's tombstones on
  /// every peer.
  ///
  /// The delete's own tombstones are dropped from the local log, as a media
  /// restore does, so the next publish does not carry both a live row and
  /// its tombstone.
  ///
  /// Tags come back too, less any tag deleted since: a link to a missing tag
  /// would fail the save.
  Future<void> restoreSnapshot(List<DocumentSnapshotEntry> snapshot) async {
    final liveTags = await existingRowIds(_db, _db.tags, {
      for (final entry in snapshot) ...entry.tagIds,
    });
    for (final entry in snapshot) {
      await save(
        entry.document,
        entry.pages,
        tagIds: [
          for (final id in entry.tagIds)
            if (liveTags.contains(id)) id,
        ],
      );
      await _syncRepository.removeDeletion(
        entityType: _docEntity,
        recordId: entry.document.id,
      );
      for (final page in entry.pages) {
        await _syncRepository.removeDeletion(
          entityType: _pageEntity,
          recordId: page.id,
        );
      }
    }
  }

  /// Each diver's insurance for the emergency card and home chip: the one
  /// marked primary, else (none marked, as after the primary was deleted or
  /// before one was chosen) the most recently updated. Two marked primaries
  /// (a sync merge of two devices' edits) resolve to the newer, then by id.
  Future<Map<String, Document>> primaryInsuranceByDiver({
    String? diverId,
  }) async {
    final q = _db.select(_db.documents)
      ..where((t) => t.type.equals(DocumentType.insurance.storage))
      ..orderBy([
        (t) => OrderingTerm.desc(t.isPrimary),
        (t) => OrderingTerm.desc(t.updatedAt),
        (t) => OrderingTerm.desc(t.id),
      ]);
    if (diverId != null) q.where((t) => t.diverId.equals(diverId));
    final out = <String, Document>{};
    for (final row in await q.get()) {
      // A library document has no diver: never anyone's primary policy.
      final rowDiver = row.diverId;
      if (rowDiver == null) continue;
      out.putIfAbsent(rowDiver, () => documentFromRow(row));
    }
    return out;
  }

  /// Whether [diverId] has an insurance explicitly marked primary.
  Future<bool> hasPrimaryInsurance(String diverId) async {
    final row =
        await (_db.select(_db.documents)
              ..where(
                (t) =>
                    t.diverId.equals(diverId) &
                    t.type.equals(DocumentType.insurance.storage) &
                    t.isPrimary.equals(true),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// The front and back images of each certification's card document.
  Future<Map<String, CardImages>> cardImagesFor(
    List<String> certificationIds,
  ) async {
    if (certificationIds.isEmpty) return const {};
    final docIds = {
      for (final c in certificationIds) documentCertificationCardId(c): c,
    };
    // Only the Front and Back pages: any other page the diver added to the
    // card (an e-card PDF, say) is not read.
    final pages = await (_db.select(
      _db.documentPages,
    )..where((t) => t.documentId.isIn(docIds.keys) & t.side.isNotNull())).get();
    final out = <String, CardImages>{};
    for (final p in pages) {
      final certId = docIds[p.documentId]!;
      final current = out[certId] ?? (front: null, back: null);
      out[certId] = switch (DocumentPageSide.fromStorage(p.side)) {
        DocumentPageSide.front => (front: p.bytes, back: current.back),
        DocumentPageSide.back => (front: current.front, back: p.bytes),
        null => current,
      };
    }
    return out;
  }

  /// Writes a certification's card images: only the Front and Back pages
  /// change. Any other page the diver added to the card document stays, in
  /// order. Null clears that side. The card document goes away only when
  /// nothing the diver added would be left: no other page, no title, no
  /// notes. Unchanged bytes write nothing, so a rename of the certification
  /// does not re-stamp its pages.
  Future<void> saveCardImages({
    required String certificationId,
    required String diverId,
    required Uint8List? front,
    required Uint8List? back,
    bool notify = true,
  }) async {
    final docId = documentCertificationCardId(certificationId);
    final existing = await getById(docId);
    final pages = existing == null
        ? const <DocumentPage>[]
        : await getPages(docId);
    final extras = [
      for (final p in pages)
        if (p.side == null) p,
    ];
    const eq = ListEquality<int>();
    Uint8List? current(DocumentPageSide s) =>
        pages.where((p) => p.side == s).firstOrNull?.bytes;
    if (existing != null &&
        eq.equals(current(DocumentPageSide.front), front) &&
        eq.equals(current(DocumentPageSide.back), back)) {
      return;
    }
    if (front == null && back == null) {
      if (existing == null) return;
      final keep =
          extras.isNotEmpty ||
          existing.title.trim().isNotEmpty ||
          existing.notes.trim().isNotEmpty;
      if (!keep) {
        await _db.transaction(() => _deleteIds([docId]));
        if (notify) SyncEventBus.notifyLocalChange();
        return;
      }
    }
    final now = DateTime.now();
    final doc =
        existing ??
        Document(
          id: docId,
          diverId: diverId,
          owner: DocumentOwner(
            DocumentOwnerKind.certification,
            certificationId,
          ),
          type: DocumentType.certificationCard,
          createdAt: now,
          updatedAt: now,
        );
    DocumentPage side(DocumentPageSide s, Uint8List bytes) => DocumentPage(
      id: documentCardPageId(docId, s),
      documentId: docId,
      pageIndex: 0,
      side: s,
      fileName: '${s.name}.jpg',
      mimeType: 'image/jpeg',
      sizeBytes: bytes.length,
      bytes: bytes,
      createdAt: now,
      updatedAt: now,
    );
    await save(doc, [
      if (front != null) side(DocumentPageSide.front, front),
      if (back != null) side(DocumentPageSide.back, back),
      ...extras,
    ], notify: notify);
  }
}
