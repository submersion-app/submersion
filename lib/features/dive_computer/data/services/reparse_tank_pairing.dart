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
/// 4. A parsed cylinder still unpaired that the computer knows only by its
///    mix (no pressure, no transmitter: a deco gas it never measured) takes
///    the one free such row of that mix, when no other such cylinder shares
///    the mix. The resolver numbers these gases after every measured
///    cylinder, so on a dive whose rows all sit at order 0 the order
///    fallback never reaches them and each would otherwise be added again.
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
  bool mixOnly(ReparsedTank tank) =>
      tank.startPressure == null && !tank.transmitter;
  final tankByIndex = {for (final tank in parsed) tank.index: tank};
  final paired = {
    ...fixed,
    ...bySeries,
    for (final MapEntry(key: index, value: row) in byPressure.entries)
      if (tankByIndex[index] case final tank?)
        if (confirmed(row, tank) || (mixOnly(tank) && sameMix(row, tank)))
          index: row,
  };

  // 4. An unpaired gas known only by its mix takes the one free row of it.
  final taken = {for (final row in paired.values) row.id};
  final freeRows = [
    for (final row in ambiguousRows)
      if (!taken.contains(row.id)) row,
  ];
  final unpaired = [
    for (final tank in open)
      if (!paired.containsKey(tank.index) && mixOnly(tank)) tank,
  ];
  return {
    ...paired,
    for (final tank in unpaired)
      if (freeRows.where((row) => sameMix(row, tank)).toList() case [
        final row,
      ] when unpaired.where((t) => sameMix(row, t)).length == 1)
        tank.index: row,
  };
}
