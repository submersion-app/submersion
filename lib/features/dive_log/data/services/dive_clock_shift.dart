import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/data/repositories/source_clock_repository.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/trips/data/repositories/trip_date_stretch.dart';
import 'package:submersion/features/trips/domain/services/trip_date_stretch.dart'
    show TripDateStretch;

/// Writes the logbook times of the dives given by the offset given, and
/// marks each one pending (as `DiveRepository.bulkShiftDiveTimes` does).
typedef DiveRowShift =
    Future<void> Function(List<String> diveIds, Duration offset);

/// What [shiftDiveClocks] moved besides the dive rows, for an undo: the
/// primary source windows as they were, and the trips it stretched.
typedef DiveClockShift = ({
  List<SourceTimesSnapshot> primaries,
  List<TripDateStretch> tripStretches,
});

/// Moves each of [diveIds] by [offset] through [shiftDiveRows], and its
/// primary source's window with it. The primary is the recording the
/// logbook mirrors: left behind, a later Set primary copies its old window
/// back over the move, and the clock check reports the two apart (#3655).
///
/// With [stretchTrips], a dive moved to another day stretches its trip to
/// cover it, as a resync that moves a dive does
/// ([stretchTripForMovedDive]).
///
/// Opens no transaction and notifies nobody: call it inside the caller's
/// transaction. Each moved source is marked pending by
/// [SourceClockRepository]; a source without a window is not touched.
Future<DiveClockShift> shiftDiveClocks(
  AppDatabase db, {
  required List<String> diveIds,
  required Duration offset,
  required DiveRowShift shiftDiveRows,
  bool stretchTrips = true,
  SourceClockRepository? sourceClocks,
}) async {
  if (diveIds.isEmpty || offset == Duration.zero) {
    return (
      primaries: const <SourceTimesSnapshot>[],
      tripStretches: const <TripDateStretch>[],
    );
  }
  final clocks = sourceClocks ?? SourceClockRepository(database: db);
  final before = stretchTrips ? await _diveRows(db, diveIds) : const <Dive>[];
  final primaries = await clocks.snapshot(
    await clocks.primarySourceIds(diveIds),
  );
  await shiftDiveRows(diveIds, offset);
  await clocks.shift(primaries, offset);
  final sync = SyncRepository(database: db);
  final now = DateTime.now().millisecondsSinceEpoch;
  final stretches = <TripDateStretch>[
    for (final row in before)
      ...await stretchTripForMovedDive(db, sync, before: row, now: now),
  ];
  return (primaries: primaries, tripStretches: stretches);
}

/// [shiftDiveClocks] as one bulk edit in its own transaction, telling sync
/// once it has committed, for a caller that owns neither.
Future<void> shiftDiveClocksAndNotify({
  required List<String> diveIds,
  required Duration offset,
  required DiveRowShift shiftDiveRows,
  bool stretchTrips = true,
}) async {
  if (diveIds.isEmpty || offset == Duration.zero) return;
  final db = DatabaseService.instance.database;
  await ChangeLogScope.bulk(
    db,
    label: ChangeLogLabels.bulkEdit,
    body: () => db.transaction(
      () => shiftDiveClocks(
        db,
        diveIds: diveIds,
        offset: offset,
        shiftDiveRows: shiftDiveRows,
        stretchTrips: stretchTrips,
      ),
    ),
  );
  SyncEventBus.notifyLocalChange();
}

/// Moves dive [diveId] by [offset] as the diver's own change, as the
/// editor's Save does: its primary source moves with it ([shiftDiveClocks]),
/// and its start is marked set by hand, so a resync keeps it rather than
/// writing the file's start back (#4909). The trip is the caller's.
///
/// Opens no transaction and notifies nobody.
Future<void> moveDiveClockByHand(
  AppDatabase db, {
  required String diveId,
  required Duration offset,
  required DiveRowShift shiftDiveRows,
}) async {
  final before = await _diveRows(db, [diveId]);
  await shiftDiveClocks(
    db,
    diveIds: [diveId],
    offset: offset,
    shiftDiveRows: shiftDiveRows,
    stretchTrips: false,
  );
  await markHandSetChanges(db, before);
}

Future<List<Dive>> _diveRows(AppDatabase db, List<String> diveIds) async => [
  for (final chunk in seriesIdChunks(diveIds))
    ...await (db.select(db.dives)..where((t) => t.id.isIn(chunk))).get(),
];
