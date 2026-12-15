import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/domain/bulk_edit/bulk_visibility_scale.dart';
import 'package:submersion/features/trips/data/trip_visibility_scales.dart';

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

/// The trip scale each of [diveIds]' dives reads on (issue #5543): its
/// trip's, else that trip's valid parent's. A dive with no trip, or whose
/// trip lends none, is absent. Read in chunks, as [readDiveWaterTypes] is.
Future<Map<String, VisibilityScale>> readDiveTripVisibilityScales(
  AppDatabase db,
  List<String> diveIds,
) async {
  const chunk = 500;
  final tripOf = <String, String>{};
  for (var i = 0; i < diveIds.length; i += chunk) {
    final ids = diveIds.sublist(
      i,
      i + chunk < diveIds.length ? i + chunk : diveIds.length,
    );
    final rows = await db
        .customSelect(
          'SELECT id, trip_id FROM dives WHERE trip_id IS NOT NULL '
          'AND id IN (${List.filled(ids.length, '?').join(', ')})',
          variables: [for (final id in ids) Variable.withString(id)],
          readsFrom: {db.dives},
        )
        .get();
    for (final row in rows) {
      tripOf[row.read<String>('id')] = row.read<String>('trip_id');
    }
  }
  final byTrip = await readTripVisibilityScales(db, tripOf.values);
  return {
    for (final MapEntry(key: dive, value: trip) in tripOf.entries)
      dive: ?byTrip[trip],
  };
}

/// [readDiveTripVisibilityScales] on the open database.
Future<Map<String, VisibilityScale>> readDiveTripVisibilityScalesFor(
  List<String> diveIds,
) => readDiveTripVisibilityScales(DatabaseService.instance.database, diveIds);
