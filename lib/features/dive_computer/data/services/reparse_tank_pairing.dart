import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/stored_tank_matching.dart';
import 'package:submersion/features/dive_log/data/repositories/stored_tank_serial_fill.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// One parsed cylinder of a re-parse, as the pairing reads it.
typedef ReparsedTank = ({
  int index,
  double? startPressure,
  double o2Percent,
  double hePercent,
  bool transmitter,
});

/// Which stored row takes each parsed cylinder of a re-parse of
/// [computerId]'s reading.
///
/// [matchStoredTanks] pairs a row by its source index, else by its order.
/// A UDDF import before #4363 stored every cylinder at order 0 with no
/// source index, so on such a dive the order fallback hands the transmitter
/// whichever cylinder sorted first (issue #5151). Where several such
/// order-only rows share one order, so the order cannot tell them apart,
/// the pairing with those rows is corrected, strongest evidence first:
///
/// 1. By the pressure series this source wrote before ([seriesTankIds]):
///    the one transmitter among those readings takes the one such row
///    carrying a series. The series is this source's own earlier pairing,
///    so a start pressure that differs (a header value against the
///    series' cleaned endpoint) does not override it.
/// 2. By start pressure, as a download does since #4388
///    ([pairFileTanksByPressure]).
/// 3. A pairing nothing confirms is dropped: overwriting the wrong row
///    replaces a cylinder's mix, size and pressures. The parsed cylinder
///    becomes a row of its own and the stored ones stay as they were. A
///    pairing is confirmed by a series, by agreeing start pressures, or, for
///    a parsed cylinder with no pressure and no transmitter, by the same mix.
///
/// Every other pairing (a source index, or an order no other order-only row
/// shares) stays as [matchStoredTanks] made it.
Map<int, DiveTank> pairReparsedTanks({
  required List<DiveTank> stored,
  required List<ReparsedTank> parsed,
  required String? computerId,
  required Set<String> seriesTankIds,
}) {
  bool orderOnly(DiveTank row) => isOrderOnlyTank(row, computerId: computerId);
  bool ambiguous(DiveTank row) =>
      orderOnly(row) &&
      stored.where((r) => orderOnly(r) && r.tankOrder == row.tankOrder).length >
          1;
  bool confirmed(DiveTank row, ReparsedTank tank) {
    if (seriesTankIds.contains(row.id)) return true;
    final stored = row.startPressure;
    final reading = tank.startPressure;
    return stored != null &&
        reading != null &&
        sameCylinderStartPressure(stored, reading);
  }

  bool sameMix(DiveTank row, ReparsedTank tank) =>
      (row.o2Percent - tank.o2Percent).abs() <= 0.5 &&
      (row.hePercent - tank.hePercent).abs() <= 0.5;

  final matches = matchStoredTanks(stored, [
    for (final tank in parsed) tank.index,
  ], computerId: computerId);
  final fixed = {
    for (final MapEntry(key: index, value: row) in matches.entries)
      if (!ambiguous(row)) index: row,
  };
  final open = [
    for (final tank in parsed)
      if (!fixed.containsKey(tank.index)) tank,
  ];
  final ambiguousRows = stored.where(ambiguous).toList();

  // 1. The series this source wrote marks the transmitter's cylinder.
  final transmitters = [
    for (final tank in open)
      if (tank.transmitter) tank,
  ];
  final seriesRows = [
    for (final row in ambiguousRows)
      if (seriesTankIds.contains(row.id)) row,
  ];
  final bySeries = transmitters.length == 1 && seriesRows.length == 1
      ? {transmitters.single.index: seriesRows.single}
      : const <int, DiveTank>{};
  final seriesRowIds = {for (final row in bySeries.values) row.id};

  // 2. Start pressure, among the ambiguous rows the series left.
  final byPressure = pairFileTanksByPressure(
    {
      for (final MapEntry(key: index, value: row) in matches.entries)
        if (ambiguous(row) &&
            !bySeries.containsKey(index) &&
            !seriesRowIds.contains(row.id))
          index: row,
    },
    [
      for (final row in ambiguousRows)
        if (!seriesRowIds.contains(row.id)) row,
    ],
    [
      for (final tank in open)
        if (!bySeries.containsKey(tank.index))
          (index: tank.index, startPressure: tank.startPressure),
    ],
    computerId: computerId,
  );

  // 3. A pairing with an ambiguous row that nothing confirms is dropped.
  final tankByIndex = {for (final tank in parsed) tank.index: tank};
  return {
    ...fixed,
    ...bySeries,
    for (final MapEntry(key: index, value: row) in byPressure.entries)
      if (tankByIndex[index] case final tank?)
        if (confirmed(row, tank) ||
            (tank.startPressure == null &&
                !tank.transmitter &&
                sameMix(row, tank)))
          index: row,
  };
}
