import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/documents/data/repositories/document_row_mapper.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';

/// The records a document is filed under (issue #5272). Reads and writes
/// `document_owner_links` only; the same contract as
/// `MediaOwnerLinkRepository`: ids derived from the link, inserts marked
/// pending, deletes tombstoned, and a relink clears its tombstone.
class DocumentOwnerLinkRepository {
  DocumentOwnerLinkRepository({
    AppDatabase? db,
    SyncRepository? syncRepository,
  }) : _dbOverride = db,
       _syncRepository = syncRepository ?? SyncRepository();

  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  static const entityType = 'documentOwnerLinks';

  /// SQL true when the document row [alias] is filed under the record bound
  /// to the next `?` of [kind].
  static String ownedBySql(DocumentOwnerKind kind, {String alias = 'd'}) =>
      'EXISTS (SELECT 1 FROM document_owner_links dol '
      'WHERE dol.document_id = $alias.id '
      'AND dol.${kDocumentOwnerColumns[kind]} = ?)';

  /// SQL true when the document row [alias] is filed under any record.
  static String hasAnyOwnerSql({String alias = 'd'}) =>
      'EXISTS (SELECT 1 FROM document_owner_links dol '
      'WHERE dol.document_id = $alias.id)';

  Future<List<DocumentOwner>> ownersOf(String documentId) async =>
      (await ownersOfMany([documentId]))[documentId] ?? const [];

  /// The owners of each of [documentIds], oldest link first; an id with no
  /// link is absent.
  Future<Map<String, List<DocumentOwner>>> ownersOfMany(
    Iterable<String> documentIds,
  ) async {
    final ids = documentIds.toSet().toList();
    final result = <String, List<DocumentOwner>>{};
    for (final chunk in seriesIdChunks(ids)) {
      final rows = await _db
          .customSelect(
            'SELECT * FROM document_owner_links '
            'WHERE document_id IN (${_marks(chunk)}) ORDER BY created_at, id',
            variables: _vars(chunk),
            readsFrom: {_db.documentOwnerLinks},
          )
          .get();
      for (final row in rows) {
        final owner = _ownerOf(row);
        if (owner == null) continue;
        (result[row.read<String>('document_id')] ??= []).add(owner);
      }
    }
    return result;
  }

  /// The documents filed under [owner].
  Future<Set<String>> documentIdsOf(DocumentOwner owner) async {
    final column = kDocumentOwnerColumns[owner.kind];
    if (column == null) return {};
    return {
      for (final r
          in await _db
              .customSelect(
                'SELECT document_id FROM document_owner_links '
                'WHERE $column = ?',
                variables: [Variable.withString(owner.id!)],
                readsFrom: {_db.documentOwnerLinks},
              )
              .get())
        r.read<String>('document_id'),
    };
  }

  /// Files [documentId] under [owner]; false when it already was, or when
  /// the owner does not exist.
  Future<bool> link(String documentId, DocumentOwner owner) async {
    final column = kDocumentOwnerColumns[owner.kind];
    if (column == null) return false;
    final id = documentOwnerLinkId(documentId, owner.kind.storage, owner.id!);
    final now = DateTime.now().millisecondsSinceEpoch;
    final inserted = await _db.customUpdate(
      'INSERT INTO document_owner_links (id, document_id, $column, '
      'created_at) SELECT ?, ?, ?, ? '
      'WHERE EXISTS (SELECT 1 FROM ${_ownerTable(owner.kind)} WHERE id = ?) '
      'ON CONFLICT DO NOTHING',
      variables: [
        Variable.withString(id),
        Variable.withString(documentId),
        Variable.withString(owner.id!),
        Variable.withInt(now),
        Variable.withString(owner.id!),
      ],
      updates: {_db.documentOwnerLinks},
      updateKind: UpdateKind.insert,
    );
    if (inserted == 0) return false;
    await _syncRepository.removeDeletion(entityType: entityType, recordId: id);
    await _syncRepository.markRecordPending(
      entityType: entityType,
      recordId: id,
      localUpdatedAt: now,
    );
    return true;
  }

  /// Files [documentId] under each of [owners], keeping its other links.
  Future<void> addAll(String documentId, Iterable<DocumentOwner> owners) async {
    for (final owner in owners) {
      await link(documentId, owner);
    }
  }

  /// Removes [documentId] from [owner], tombstoned; false when it was not
  /// filed there.
  Future<bool> unlink(String documentId, DocumentOwner owner) async {
    final column = kDocumentOwnerColumns[owner.kind];
    if (column == null) return false;
    return await _deleteWhere('document_id = ? AND $column = ?', [
          documentId,
          owner.id!,
        ]) >
        0;
  }

  /// Makes [owners] [documentId]'s whole set of links: the missing ones are
  /// made, the others removed, tombstoned.
  Future<void> replaceAll(
    String documentId,
    List<DocumentOwner> owners,
  ) async {
    final current = await ownersOf(documentId);
    for (final owner in current) {
      if (!owners.contains(owner)) await unlink(documentId, owner);
    }
    await addAll(documentId, owners);
  }

  /// Removes every link to [owner], tombstoned; returns the documents that
  /// lost one.
  Future<Set<String>> unlinkAllOf(DocumentOwner owner) async {
    final ids = await documentIdsOf(owner);
    if (ids.isEmpty) return ids;
    await _deleteWhere('${kDocumentOwnerColumns[owner.kind]} = ?', [
      owner.id!,
    ]);
    return ids;
  }

  /// Removes every link of [documentIds], tombstoned (the documents are
  /// being deleted).
  Future<void> unlinkAllFor(Iterable<String> documentIds) async {
    for (final chunk in seriesIdChunks(documentIds.toSet().toList())) {
      await _deleteWhere('document_id IN (${_marks(chunk)})', chunk);
    }
  }

  Future<int> _deleteWhere(String where, List<String> args) async {
    final ids = [
      for (final r
          in await _db
              .customSelect(
                'SELECT id FROM document_owner_links WHERE $where',
                variables: _vars(args),
                readsFrom: {_db.documentOwnerLinks},
              )
              .get())
        r.read<String>('id'),
    ];
    if (ids.isEmpty) return 0;
    for (final chunk in seriesIdChunks(ids)) {
      await _db.customUpdate(
        'DELETE FROM document_owner_links WHERE id IN (${_marks(chunk)})',
        variables: _vars(chunk),
        updates: {_db.documentOwnerLinks},
        updateKind: UpdateKind.delete,
      );
    }
    await _syncRepository.logDeletions(entityType: entityType, recordIds: ids);
    return ids.length;
  }

  static DocumentOwner? _ownerOf(QueryRow row) {
    for (final MapEntry(key: kind, value: column)
        in kDocumentOwnerColumns.entries) {
      final id = row.readNullable<String>(column);
      if (id != null) return DocumentOwner(kind, id);
    }
    return null;
  }

  static String _ownerTable(DocumentOwnerKind kind) => switch (kind) {
    DocumentOwnerKind.dive => 'dives',
    DocumentOwnerKind.site => 'dive_sites',
    DocumentOwnerKind.trip => 'trips',
    DocumentOwnerKind.equipment => 'equipment',
    DocumentOwnerKind.course => 'courses',
    DocumentOwnerKind.certification => 'certifications',
    DocumentOwnerKind.buddy => 'buddies',
    DocumentOwnerKind.diveCenter => 'dive_centers',
    DocumentOwnerKind.personal => throw ArgumentError('personal has no table'),
  };

  static String _marks(List<String> ids) =>
      List.filled(ids.length, '?').join(', ');

  static List<Variable<String>> _vars(List<String> ids) => [
    for (final id in ids) Variable.withString(id),
  ];
}
