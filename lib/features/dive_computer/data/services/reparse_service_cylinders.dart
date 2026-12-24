part of 'reparse_service.dart';

/// The indexes of [parsedTanks] that [record] says the diver removed from
/// [computerId]'s reading (issue #5520). The re-parse and its review pair
/// cylinders with the same set, so the review lists only what is written.
Set<int> _removedIndexes(
  RemovedCylinders record,
  Iterable<TankData> parsedTanks, {
  required String? computerId,
}) => {
  for (final tank in parsedTanks)
    if (record.removed.any(
      (c) => c.isParsedTank(computerId: computerId, index: tank.index),
    ))
      tank.index,
};

/// Which of the dive's [stored] cylinders takes each of [parsedTanks], for
/// the re-parse and its review alike. `omitted` names the ones a file's
/// dive does not take, and `fileCylinders` tells that [stored] are such a
/// file's, met for the first time (see [areUnreadFileCylinders]).
({Map<int, DiveTank> rows, Set<int> omitted, bool fileCylinders})
_pairCylinders({
  required DiveDataSourcesData source,
  required List<DiveTank> stored,
  required List<TankData> parsedTanks,
  required pigeon.ParsedDive parsed,
  required RemovedCylinders record,
  required Map<String, double?> seriesStarts,
}) {
  final sampled = _sampledTankIndices(parsed);
  bool measured(TankData tank) =>
      tank.startPressure != null ||
      tank.transmitterSerial != null ||
      sampled.contains(tank.index);

  if (areUnreadFileCylinders(stored, source: source, record: record)) {
    final (:rows, :omitted) = pairFileCylinders(
      diveId: source.diveId,
      stored: stored,
      removed: record.removed,
      parsed: parsedTanks,
      used: {
        ...breathedTankIndexes(parsed),
        for (final tank in parsedTanks)
          if (measured(tank)) tank.index,
      },
    );
    return (rows: rows, omitted: omitted, fileCylinders: true);
  }
  final computerId = source.computerId;
  final rows = pairReparsedTanks(
    stored: stored,
    parsed: [
      for (final tank in parsedTanks)
        (
          index: tank.index,
          startPressure: tank.startPressure,
          o2Percent: tank.o2Percent,
          hePercent: tank.hePercent,
          transmitter: measured(tank),
        ),
    ],
    computerId: computerId,
    seriesStarts: seriesStarts,
    removedIndexes: _removedIndexes(
      record,
      parsedTanks,
      computerId: computerId,
    ),
    sourceAccounted: record.isReconciled(source.id),
  );
  return (rows: rows, omitted: const {}, fileCylinders: false);
}

/// The cylinder side of a re-parse that the diver's hand-set marks shape
/// (issue #5057): the review's preview, the dive page's cylinder numbers
/// and the pressures the samples fill. Kept beside the service so its main
/// file does not grow further; a part shares its private helpers.
extension _ReparseCylinders on ReparseService {
  /// The cylinder values the diver set by hand that [parsed] would replace,
  /// pairing the stored cylinders with the parse as [_carryOverTanks] does.
  /// A bailout transmitter's claim and the unused-gas cleanup are not
  /// replayed: a value they would change that is not listed here is kept,
  /// never replaced unasked.
  Future<List<CylinderHandSetChange>> _previewCylinderChanges(
    String diveId,
    DiveDataSourcesData sourceRow,
    pigeon.ParsedDive parsed,
    String? descriptorVendor,
  ) async {
    final stored = await _tanksInPageOrder(diveId);
    final numbers = _cylinderNumbersOf(stored);
    if (!stored.any(
      (row) => HandSetMarks.decode(row.handSetFields).isNotEmpty,
    )) {
      return const [];
    }
    final resolved = resolveParsedTanks(
      parsed,
      trimAtSurfacing: trimTankPressureAtSurfacing,
      vendor: descriptorVendor,
    );
    if (resolved.isEmpty) return const [];
    final computerId = sourceRow.computerId;
    final sampled = _sampledTankIndices(parsed);
    final removedRecord = await RemovedCylinders.read(db, diveId);
    // As the re-parse writes it (issue #5484): the stand-in already carries
    // the real gas, so a hand-set gas is compared with what will be written.
    final diveMode = DiveMode.fromCode(mapLibdcDiveModeCode(parsed.diveMode));
    final parsedTanks = applySidemountStandIn(
      applyTransmitterRegistry(
        resolved.map(DiveParser.tankDataFrom).toList(),
        await _loadMatcher(),
        computerId: computerId,
        // A rebreather dive's configuration fits only a rebreather dive
        // (issue #5323), as the re-parse itself applies it.
        diveMode: diveMode,
      ),
      await _standInSettingOf(computerId),
      mode: diveMode,
      sampled: sampled,
    );
    final matches = _pairCylinders(
      source: sourceRow,
      stored: stored,
      parsedTanks: parsedTanks,
      parsed: parsed,
      record: removedRecord,
      seriesStarts: await _seriesStartsOf(
        diveId,
        sourceId: sourceRow.id,
        computerId: computerId,
      ),
    ).rows;
    final backfill = _backfilledEndpoints(parsed);
    final keepsMacDive = macDiveValuesWin(sourceRow);
    DiveTanksCompanion valuesOf(TankData tank, DiveTank row) {
      final values = _computerCylinderValues(tank).copyWith(
        startPressure: tank.startPressure == null
            ? Value.absentIfNull(backfill[tank.index]?.start)
            : null,
        endPressure: tank.endPressure == null
            ? Value.absentIfNull(backfill[tank.index]?.end)
            : null,
      );
      return keepsMacDive ? withMacDiveCylinder(values, row) : values;
    }

    return [
      for (final tank in parsedTanks)
        if (matches[tank.index] case final row?)
          ...keepCylinderHandSetFields(
            valuesOf(tank, row),
            row,
            cylinderNumber: numbers[row.id]!,
          ).kept,
    ];
  }

  /// [diveId]'s cylinders in the order the dive page lists them: by
  /// `tank_order`, then by when each was stored, since a legacy import can
  /// leave several at one order.
  Future<List<DiveTank>> _tanksInPageOrder(String diveId) =>
      (db.select(db.diveTanks)
            ..where((t) => t.diveId.equals(diveId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.tankOrder),
              (t) => OrderingTerm.asc(t.rowId),
            ]))
          .get();

  /// The start and end pressures the profile gives each cylinder whose
  /// parsed summary lacks them (air-integrated transmitters store pressure
  /// in the sample stream, not the tank header), by parsed tank index. Only
  /// the missing end is set; a cylinder with no clean reading is absent.
  Map<int, ({double? start, double? end})> _backfilledEndpoints(
    pigeon.ParsedDive parsed,
  ) {
    final pressuresByTank = groupPressuresByTank([
      for (final s in parsed.samples)
        (
          timeSeconds: s.timeSeconds,
          pressureBar: s.pressureBar,
          tankIndex: s.tankIndex,
          tankPressuresBar: s.tankPressuresBar,
        ),
    ]);
    final depths = [
      for (final s in parsed.samples) (t: s.timeSeconds, depth: s.depthMeters),
    ];
    return {
      for (final MapEntry(key: index, value: points) in pressuresByTank.entries)
        index: ?_endpointsOf(parsed, index, points, depths),
    };
  }

  ({double? start, double? end})? _endpointsOf(
    pigeon.ParsedDive parsed,
    int index,
    List<({int timestamp, double pressure})> points,
    List<({int t, double depth})> depths,
  ) {
    final parsedTank = parsed.tanks.where((t) => t.index == index).firstOrNull;
    final needStart = parsedTank?.startPressureBar == null;
    final needEnd = parsedTank?.endPressureBar == null;
    if (!needStart && !needEnd) return null;
    // Signal dropouts at either end of the series must not become the
    // recorded pressure (#2441), nor a valve closed on the surface after
    // the dive (#5000), as on a download.
    final readings = [
      for (final p in points) (t: p.timestamp, bar: p.pressure),
    ];
    final endpoints = trimTankPressureAtSurfacing
        ? seriesEndpointsAtSurfacing(readings, depths: depths)
        : cleanSeriesEndpoints(readings);
    if (endpoints == null) return null;
    return (
      start: needStart ? endpoints.start : null,
      end: needEnd ? endpoints.end : null,
    );
  }

  /// Every pressure series of [diveId], by id, with the cylinder it is on.
  Future<Map<String, String>> _seriesTanksOf(String diveId) async {
    final rows =
        await (db.selectOnly(db.tankPressureSeries)
              ..addColumns([
                db.tankPressureSeries.id,
                db.tankPressureSeries.tankId,
              ])
              ..where(db.tankPressureSeries.diveId.equals(diveId)))
            .get();
    return {
      for (final row in rows)
        row.read(db.tankPressureSeries.id)!: row.read(
          db.tankPressureSeries.tankId,
        )!,
    };
  }
}

/// The cylinder values a re-parse writes from [tank] over the stored row
/// it matched: only the ones the parse reports.
DiveTanksCompanion _computerCylinderValues(TankData tank) => DiveTanksCompanion(
  // Computers report pressure, not cylinder size: a volume the parse
  // lacks was entered by the diver (or filled from the default
  // preset), so only overwrite it with a reported one. Zero means
  // "unreported" throughout the tank code.
  volume: (tank.volumeLiters ?? 0) > 0
      ? Value(tank.volumeLiters)
      : const Value.absent(),
  // Same rule as volume: a dive computer with no air integration
  // resolves a tank (its configured gas mix) but never reports a
  // pressure, so the diver's own manually-entered start/end pressure
  // would otherwise be nulled out by every re-parse.
  startPressure: Value.absentIfNull(tank.startPressure),
  endPressure: Value.absentIfNull(tank.endPressure),
  // A mix the resolver invented (a transmitter the computer never
  // linked to a gas) never replaces the stored one: that would put a
  // bailout the diver fixed back on 100% O2 (#3307).
  o2Percent: tank.mixRecorded ? Value(tank.o2Percent) : const Value.absent(),
  hePercent: tank.mixRecorded ? Value(tank.hePercent) : const Value.absent(),
);

/// Each of [rows]' number as the dive page shows it, from 1: its place in
/// [_tanksInPageOrder], never `tank_order + 1`, which two cylinders at one
/// order would share.
Map<String, int> _cylinderNumbersOf(List<DiveTank> rows) => {
  for (final (i, row) in rows.indexed) row.id: i + 1,
};

/// The parsed cylinders the samples carry pressure readings for, so one
/// whose tank header reports none still counts as read, not gas-only.
Set<int> _sampledTankIndices(pigeon.ParsedDive parsed) => {
  for (final MapEntry(key: index, value: points) in groupPressuresByTank([
    for (final s in parsed.samples)
      (
        timeSeconds: s.timeSeconds,
        pressureBar: s.pressureBar,
        tankIndex: s.tankIndex,
        tankPressuresBar: s.tankPressuresBar,
      ),
  ]).entries)
    if (points.isNotEmpty) index,
};
