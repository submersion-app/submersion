part of 'app_database_migrations.dart';

/// Repairs rows that do not have the shape this build expects, over the whole
/// library, and returns how many it corrected (issue #6053).
///
/// The full open pass runs the same repairs, in the same order. They are here
/// as well because their rows can also arrive once the database is open, by a
/// file import, a download, a sync or an adoption, and a healthy launch skips
/// the pass. That is the rule for what belongs here. The other steps of the
/// pass that write rows do not:
///
/// | Step | Why the pass alone is enough |
/// | --- | --- |
/// | default start pressure, attribute units, checklist sections, trip checklists, buddy roles, restored backup note, legacy sample tables | The rows sit in a column or table the structure check looks for |
/// | `activated_at`, junction `updated_at`, gas switch computer, list arrangement clock | Written only in the call that adds the column |
/// | deletion log, tag, dive type and view config duplicates | A unique index holds them off; its absence is a structure difference |
/// | media identification run ids | No build syncs these tables without the ids |
/// | built-in lists and service categories | Seeded at every open |
///
/// Each repair is one transaction, and one that throws does not stop the
/// rest. All are idempotent and local: they derive the same values on every
/// device, so none marks a row for sync, except that a new gear item goes out
/// with the next one (see [ensureDeviceGearLinks]).
Future<DataRepairCounts> runDataRepairs(AppDatabase db) async {
  final repairs = <String, Future<DataRepairCounts> Function()>{
    'profile history': () async => DataRepairCounts(
      internal: await db._backfillProfileSeriesHistoryRows(),
    ),
    'shared cylinders': () async =>
        DataRepairCounts(dives: await backfillTankSharedComputers(db)),
    'legacy owners': () async =>
        DataRepairCounts(dives: await foldLegacyOwnerColumns(db)),
    'gas consumption setting': () async => DataRepairCounts(
      internal: await db._assertGasConsumptionDisplayColumn(),
    ),
    'course links': () async =>
        DataRepairCounts(dives: await seedDiveCourseLinks(db)),
    'data sources': () async =>
        DataRepairCounts(dives: await db._backfillMissingDataSources()),
    'dive computers': () async =>
        DataRepairCounts(dives: await db._backfillDiveComputerIds()),
    'computer serials': db._healDownloadedComputerSerials,
    'imported computers': db._backfillImportedDiveComputers,
    'computer connections': () async =>
        DataRepairCounts(computers: await db._seedDiveComputerConnections()),
    'device gear': () async =>
        _deviceGearCounts(await ensureDeviceGearLinks(db)),
  };

  var total = const DataRepairCounts();
  for (final MapEntry(key: name, value: repair) in repairs.entries) {
    try {
      total += await db.transaction(repair);
    } catch (error, stackTrace) {
      total += const DataRepairCounts(failures: 1);
      developer.log(
        'Data repair failed: $name',
        name: 'AppDatabase',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  if (total.dives + total.computers + total.internal > 0) {
    db.notifyUpdates({
      for (final table in <TableInfo>[
        db.dives,
        db.diveTanks,
        db.diveDataSources,
        db.diveProfileSeries,
        db.tankPressureSeries,
        db.diveCourses,
        db.diveComputers,
        db.diveComputerConnections,
        db.transmitters,
        db.equipment,
        db.media,
        db.mediaOwnerLinks,
        db.documents,
        db.documentOwnerLinks,
        db.diverSettings,
      ])
        TableUpdate.onTable(table),
    });
  }
  return total;
}

/// A minted item is linked in the same step, so the links count each device
/// once.
DataRepairCounts _deviceGearCounts(DeviceGearHealResult healed) =>
    DataRepairCounts(
      computers: healed.computersLinked + healed.transmittersLinked,
    );

/// The counts of the full pass that is running, or the last one. The repairs
/// sit deep in steps that return nothing, so they add to this.
extension _RepairTally on AppDatabase {
  DataRepairCounts get _repaired => _migrationOutcome.repaired;
  set _repaired(DataRepairCounts value) => _migrationOutcome.repaired = value;
}
