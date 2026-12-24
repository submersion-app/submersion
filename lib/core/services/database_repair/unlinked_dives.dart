import 'package:collection/collection.dart';
import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_repair/repair_debt.dart';

/// Below SQLite's limit of variables in one statement.
const _chunk = 500;

/// Leaves repairs owed when one of [diveIds] has lost, or never got, the
/// link to its computer that the data repairs would give it (issue #6053).
///
/// The computer filter reads `dives.computer_id`, which a write that moves
/// data sources between dives takes from the dive's leading source. A source
/// from a file only names its computer, and another source of the dive can
/// know one the leading source does not. The two repairs that link such a
/// dive, whose conditions these are, no longer run at a healthy launch.
Future<void> leaveUnlinkedDivesToNextOpen(
  AppDatabase db,
  Iterable<String> diveIds,
) async {
  for (final ids in diveIds.slices(_chunk)) {
    final unlinked = await db
        .customSelect(
          'SELECT 1 FROM dives d WHERE d.computer_id IS NULL '
          'AND d.id IN (${List.filled(ids.length, '?').join(', ')}) '
          'AND (EXISTS (SELECT 1 FROM dive_data_sources s '
          'WHERE s.dive_id = d.id AND s.computer_id IS NOT NULL) '
          "OR (TRIM(COALESCE(d.dive_computer_model, '')) <> '' "
          'AND NOT EXISTS (SELECT 1 FROM dive_data_sources s '
          "WHERE s.dive_id = d.id AND s.source_format = 'dive_computer'))) "
          'LIMIT 1',
          variables: [for (final id in ids) Variable<String>(id)],
        )
        .get();
    if (unlinked.isEmpty) continue;
    return RepairDebt.leaveToNextOpen(db);
  }
}
