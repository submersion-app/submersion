import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_visibility_scale.dart';

export 'package:submersion/features/dive_log/domain/bulk_edit/bulk_visibility_scale.dart'
    show DiveWaterTypes;

extension DiveWaterTypesEffective on DiveWaterTypes {
  /// The water type the dive is labelled by: its own, else its site's.
  WaterType? get effective => own ?? site;
}

/// Each of [diveIds]' water types, read in chunks so a selection of
/// thousands of dives stays under SQLite's variable limit. A dive that does
/// not exist is absent from the map.
Future<Map<String, DiveWaterTypes>> readDiveWaterTypes(
  AppDatabase db,
  List<String> diveIds,
) async {
  const chunk = 500;
  final byName = WaterType.values.asNameMap();
  final result = <String, DiveWaterTypes>{};
  for (var i = 0; i < diveIds.length; i += chunk) {
    final ids = diveIds.sublist(
      i,
      i + chunk < diveIds.length ? i + chunk : diveIds.length,
    );
    final rows = await db
        .customSelect(
          'SELECT d.id, d.water_type AS own, s.water_type AS site '
          'FROM dives d LEFT JOIN dive_sites s ON s.id = d.site_id '
          'WHERE d.id IN (${List.filled(ids.length, '?').join(', ')})',
          variables: [for (final id in ids) Variable.withString(id)],
          readsFrom: {db.dives, db.diveSites},
        )
        .get();
    for (final row in rows) {
      result[row.read<String>('id')] = (
        own: byName[row.read<String?>('own')],
        site: byName[row.read<String?>('site')],
      );
    }
  }
  return result;
}

/// [readDiveWaterTypes] on the open database, for a page that holds no
/// [AppDatabase] of its own.
Future<Map<String, DiveWaterTypes>> readDiveWaterTypesFor(
  List<String> diveIds,
) => readDiveWaterTypes(DatabaseService.instance.database, diveIds);
