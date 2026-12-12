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
/// 1. By the pressure series this source wrote before ([seriesStarts], each
///    series row's first recorded pressure): the one transmitter among
///    those readings takes the one such row carrying a series. With
///    several, each transmitter takes the series row whose first pressure
///    is nearest its start pressure, when that row's nearest transmitter is
///    it too and neither side ties. The series is this source's own earlier
///    pairing, so a start pressure that differs (a header value against the
///    series' first sample) does not override it.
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
/// shares) stays as [matchStoredTanks] made it, except that a cylinder at
/// one of [removedIndexes], one the diver removed (issue #5520), never takes
/// a row by its order alone: the row at that order now is one the diver
/// added in its place, and only the evidence above may pair it.
///
/// Nor does a row with no computer and no source index, the shape of a
/// cylinder the diver added in the editor, take a parsed cylinder when the
/// stored rows show the source's download gave every cylinder it wrote a
/// source index: [sourceAccounted] (a download since #5520 accounts for its
/// dive, and a re-parse does only once every stored row it matched gained
/// one), or a row carrying [computerId] and a source index (downloaded
/// since v200) listed before it ([isDiverAddedTank]). Its order is then the
/// diver's list position, and a gas the download left out (an unused gas,
/// #3668) or a parser fix reads at that order is a cylinder of its own, as a
/// download of the same bytes adds it. A legacy row keeps the order
/// fallback.
Map<int, DiveTank> pairReparsedTanks({
  required List<DiveTank> stored,
  required List<ReparsedTank> parsed,
  required String? computerId,
  required Map<String, double?> seriesStarts,
  Set<int> removedIndexes = const {},
  bool sourceAccounted = false,
}) {
  final seriesTankIds = seriesStarts.keys.toSet();
  bool diversOwn(DiveTank row) => isDiverAddedTank(
    row,
    stored,
    computerId: computerId,
    sourceAccounted: sourceAccounted,
  );
  bool orderOnly(DiveTank row) =>
      isOrderOnlyTank(row, computerId: computerId) && !diversOwn(row);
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
  // Reparse pairs cylinders only on single-source dives. A diver can
  // move this source's readings to a manual row, which retains its null
  // computer ID. The explicit source index outranks an order-only legacy
  // match. Only a cylinder with readings was moved: a gas-only one
  // matching a manual row by index is the diver's own cylinder, which a
  // re-parse leaves alone (issue #32).
  for (final tank in parsed) {
    if (!tank.transmitter) continue;
    if (matches[tank.index]?.sourceTankIndex == tank.index) continue;
    final reassigned = stored.where(
      (row) => row.computerId == null && row.sourceTankIndex == tank.index,
    );
    if (reassigned.length == 1) {
      final row = reassigned.single;
      matches.removeWhere((_, match) => match.id == row.id);
      matches[tank.index] = row;
    }
  }
  final fixed = {
    for (final MapEntry(key: index, value: row) in matches.entries)
      if (!ambiguous(row) &&
          !diversOwn(row) &&
          !(removedIndexes.contains(index) && orderOnly(row)))
        index: row,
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
  double? gap(ReparsedTank tank, DiveTank row) {
    final reading = tank.startPressure;
    final first = seriesStarts[row.id];
    return reading == null || first == null ? null : (reading - first).abs();
  }

  DiveTank? nearestRow(ReparsedTank tank) =>
      _uniqueNearest(seriesRows, (row) => gap(tank, row));
  ReparsedTank? nearestTank(DiveTank row) =>
      _uniqueNearest(transmitters, (tank) => gap(tank, row));
  final bySeries = transmitters.length == 1 && seriesRows.length == 1
      ? {transmitters.single.index: seriesRows.single}
      : {
          for (final tank in transmitters)
            if (nearestRow(tank) case final row?
                when nearestTank(row)?.index == tank.index)
              tank.index: row,
        };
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

/// The one item of [items] at the smallest known [distance], or null when
/// none has a distance or two share the smallest.
T? _uniqueNearest<T>(List<T> items, double? Function(T) distance) {
  T? best;
  double? bestGap;
  var tied = false;
  for (final item in items) {
    final gap = distance(item);
    if (gap == null) continue;
    if (bestGap == null || gap < bestGap) {
      best = item;
      bestGap = gap;
      tied = false;
    } else if (gap == bestGap) {
      tied = true;
    }
  }
  return tied ? null : best;
}
