import 'package:drift/drift.dart';
import 'package:submersion/core/database/database.dart';

/// Reads of a photo's or document's owners for tests (issue #5272): the
/// owners are `media_owner_links` / `document_owner_links` rows, and the old
/// `media` / `documents` owner columns are always null.

/// The first record [mediaId] links to through [column] (`dive_id`,
/// `site_id`, `trip_id`, `equipment_id` or `dive_center_id`), or null.
Future<String?> mediaOwner(
  AppDatabase db,
  String mediaId,
  String column,
) async {
  final row = await db
      .customSelect(
        'SELECT $column FROM media_owner_links '
        'WHERE media_id = ? AND $column IS NOT NULL '
        'ORDER BY created_at, id LIMIT 1',
        variables: [Variable.withString(mediaId)],
      )
      .getSingleOrNull();
  return row?.readNullable<String>(column);
}

/// Every record [mediaId] links to through [column], oldest link first.
Future<List<String>> mediaOwners(
  AppDatabase db,
  String mediaId,
  String column,
) async => [
  for (final r
      in await db
          .customSelect(
            'SELECT $column FROM media_owner_links '
            'WHERE media_id = ? AND $column IS NOT NULL '
            'ORDER BY created_at, id',
            variables: [Variable.withString(mediaId)],
          )
          .get())
    r.read<String>(column),
];

/// The first record [documentId] is filed under through [column], or null.
Future<String?> documentOwner(
  AppDatabase db,
  String documentId,
  String column,
) async {
  final row = await db
      .customSelect(
        'SELECT $column FROM document_owner_links '
        'WHERE document_id = ? AND $column IS NOT NULL '
        'ORDER BY created_at, id LIMIT 1',
        variables: [Variable.withString(documentId)],
      )
      .getSingleOrNull();
  return row?.readNullable<String>(column);
}
