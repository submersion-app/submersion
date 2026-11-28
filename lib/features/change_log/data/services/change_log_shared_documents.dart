import 'package:drift/drift.dart' show Variable;

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';

/// The tables a document's rows live in.
const _documentTables = {'documents', 'document_pages', 'document_tags'};

/// [items] with every one about a document shared through a shared site
/// library (issue #4713) blocked. Such a document changes only through its
/// library, with its role check, its clocks and its upload; a revert writes
/// rows directly and only for personal sync, so it would change the
/// document here alone, or let a reader change it. A row counts when its
/// logged values name a library, or when its document is a library's now.
Future<List<ChangeLogRevertItem>> blockSharedDocumentItems(
  AppDatabase db,
  List<ChangeLogRevertItem> items,
) async {
  if (!items.any((i) => _documentTables.contains(i.event.table))) {
    return items;
  }
  final shared = <String, bool>{};
  Future<bool> isShared(String documentId) async => shared[documentId] ??=
      (await db
              .customSelect(
                'SELECT 1 FROM documents WHERE id = ? '
                'AND shared_library_id IS NOT NULL',
                variables: [Variable.withString(documentId)],
              )
              .get())
          .isNotEmpty;

  Object? logged(ChangeLogRevertItem item, String column) {
    for (final f in item.event.fields) {
      if (f.column == column) return f.newValue ?? f.oldValue;
    }
    return null;
  }

  Future<String?> documentOf(ChangeLogRevertItem item) async {
    final event = item.event;
    if (event.table == 'documents') return event.recordId;
    final named = logged(item, 'document_id');
    if (named is String) return named;
    final rows = await db
        .customSelect(
          'SELECT document_id FROM ${event.table} WHERE id = ?',
          variables: [Variable.withString(event.recordId)],
        )
        .get();
    return rows.firstOrNull?.read<String?>('document_id');
  }

  return [
    for (final item in items)
      if (!_documentTables.contains(item.event.table) || item.isBlocked)
        item
      else if (item.event.table == 'documents' &&
              logged(item, 'shared_library_id') != null ||
          await _sharedDocument(await documentOf(item), isShared))
        item.copyWith(block: ChangeLogBlock.sharedLibrary)
      else
        item,
  ];
}

Future<bool> _sharedDocument(
  String? documentId,
  Future<bool> Function(String) isShared,
) async => documentId != null && await isShared(documentId);
