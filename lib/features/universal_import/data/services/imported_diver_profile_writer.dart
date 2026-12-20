import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/universal_import/domain/services/diver_profile_fill.dart';

/// Writes what an imported logbook knows about its diver into the empty
/// fields of a profile (#5944).
///
/// Each field is written by its own UPDATE that matches only while the
/// stored value is still empty, so emptiness is judged at write time rather
/// than against a copy read when the import began: a value the diver
/// entered, or that sync brought in while a long import ran, always stays,
/// and no other column of the profile is written.
class ImportedDiverProfileWriter {
  ImportedDiverProfileWriter({SyncRepository? syncRepository})
    : _syncRepository = syncRepository ?? SyncRepository();

  final SyncRepository _syncRepository;

  AppDatabase get _db => DatabaseService.instance.database;

  /// Fills [diverId]'s empty fields from [values] and returns how many it
  /// wrote. The profile is marked for sync only when one was written.
  Future<int> fillEmptyFields(String diverId, DiverProfileValues values) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    // SQL column names are fixed here, never taken from the file; only the
    // values are bound.
    final textColumns = <String, String?>{
      'name': values.name,
      'email': values.email,
      'phone': values.phone,
      'blood_type': values.bloodType,
      'notes': values.notes,
      'emergency_contact_name': values.emergencyContactName,
      'emergency_contact_phone': values.emergencyContactPhone,
    };

    final written = await _db.transaction(() async {
      var count = 0;
      for (final MapEntry(key: column, value: value) in textColumns.entries) {
        if (value == null) continue;
        count += await _db.customUpdate(
          'UPDATE divers SET $column = ?, updated_at = ? '
          "WHERE id = ? AND ($column IS NULL OR trim($column) = '')",
          variables: [
            Variable.withString(value),
            Variable.withInt(now),
            Variable.withString(diverId),
          ],
          updates: {_db.divers},
          updateKind: UpdateKind.update,
        );
      }
      if (values.birthYear case final year?) {
        count += await _db.customUpdate(
          'UPDATE divers SET birth_year = ?, updated_at = ? '
          'WHERE id = ? AND birth_year IS NULL',
          variables: [
            Variable.withInt(year),
            Variable.withInt(now),
            Variable.withString(diverId),
          ],
          updates: {_db.divers},
          updateKind: UpdateKind.update,
        );
      }
      return count;
    });
    if (written == 0) return 0;

    await _syncRepository.markRecordPending(
      entityType: 'divers',
      recordId: diverId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
    return written;
  }
}

final importedDiverProfileWriterProvider = Provider<ImportedDiverProfileWriter>(
  (ref) => ImportedDiverProfileWriter(),
);
