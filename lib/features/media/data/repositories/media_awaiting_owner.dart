import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/legacy_owner_columns.dart';
import 'package:submersion/core/services/sync/held_reference_store.dart';

/// The media rows waiting for an owner a sync has not brought yet (issue
/// #5719). A peer below v433 names a photo's owner in its old single owner
/// column, and the apply that writes the photo can come before the one that
/// writes the owner. Until then the photo has no owner link, but it is not
/// an orphan: on an upgraded install the column itself is kept (it has no
/// foreign key), and on a fresh one the foreign-key repair holds it. Either
/// way the owner's arrival files it, so nothing may sweep it first.
Future<Set<String>> mediaAwaitingOwner(AppDatabase db) async {
  final columns = {for (final c in legacyMediaOwnerColumns) c.column};
  // By rowid, which each column's index holds: selecting the id per column
  // would read the whole table once per column.
  final kept = await db
      .customSelect(
        'SELECT id FROM media WHERE rowid IN '
        '(${legacyOwnerSetRowids('media', columns)})',
      )
      .get();
  final held = await HeldReferenceStore(db).loadLinks();
  return {
    for (final r in kept) r.read<String>('id'),
    for (final link in held.values)
      if (link.table == 'media' && columns.contains(link.column))
        if (link.key['id'] case final String id) id,
  };
}
