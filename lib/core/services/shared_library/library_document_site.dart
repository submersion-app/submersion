import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';

/// The site a document is filed under, for the shared site library (issues
/// #4713, #5272). A document names its records in `document_owner_links`;
/// a library document is filed under its one site and nothing else.

/// The first site [documentId] is filed under, or null.
Future<String?> documentFirstSiteId(AppDatabase db, String documentId) async {
  final row = await db
      .customSelect(
        'SELECT site_id FROM document_owner_links '
        'WHERE document_id = ? AND site_id IS NOT NULL '
        'ORDER BY created_at, id LIMIT 1',
        variables: [Variable.withString(documentId)],
        readsFrom: {db.documentOwnerLinks},
      )
      .getSingleOrNull();
  return row?.read<String>('site_id');
}

/// The site [documentId] is filed under when that site is its only record,
/// else null: only such a document may become a library's, since a library
/// document belongs to nothing else.
Future<String?> documentSoleSiteId(AppDatabase db, String documentId) async {
  final rows = await db
      .customSelect(
        'SELECT site_id FROM document_owner_links WHERE document_id = ?',
        variables: [Variable.withString(documentId)],
        readsFrom: {db.documentOwnerLinks},
      )
      .get();
  if (rows.length != 1) return null;
  return rows.single.readNullable<String>('site_id');
}

/// Files library document [documentId] under [siteId] alone. A library
/// document never travels by the personal sync, so neither the link nor
/// the removal of another is stamped or tombstoned.
Future<void> fileLibraryDocumentUnderSite(
  AppDatabase db,
  String documentId,
  String siteId,
) async {
  await db.customUpdate(
    'DELETE FROM document_owner_links WHERE document_id = ? '
    'AND (site_id IS NULL OR site_id != ?)',
    variables: [Variable.withString(documentId), Variable.withString(siteId)],
    updates: {db.documentOwnerLinks},
    updateKind: UpdateKind.delete,
  );
  await db.customUpdate(
    'INSERT OR IGNORE INTO document_owner_links '
    '(id, document_id, site_id, created_at) SELECT ?, ?, ?, ? '
    'WHERE EXISTS (SELECT 1 FROM dive_sites WHERE id = ?)',
    variables: [
      Variable.withString(documentOwnerLinkId(documentId, 'site', siteId)),
      Variable.withString(documentId),
      Variable.withString(siteId),
      Variable.withInt(DateTime.now().millisecondsSinceEpoch),
      Variable.withString(siteId),
    ],
    updates: {db.documentOwnerLinks},
    updateKind: UpdateKind.insert,
  );
}
