import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/universal_import/data/services/tank_pressure_glitch_normalizer.dart';

/// The name of a role a parser wrote as a [TankRole] or its name; a name
/// this build does not know is none.
String? parsedTankRoleName(Object? role) => switch (role) {
  final TankRole r => r.name,
  final String name => TankRole.values.asNameMap()[name]?.name,
  _ => null,
};

/// For each of the file's tanks, the start pressures a stored cylinder that
/// is that tank may hold (issue #4665): the file's raw start (an import from
/// before the pressure clean-up, issue #2441, stored it as it was), the
/// deglitched one in [tanksData], and, for a file with an Avelo Hydrotank,
/// the one the import stored while it took every tank for back gas.
///
/// [tanksData] are the file's tanks as resync writes them, deglitched with
/// their own roles; [rawDiveData] is the file as parsed.
List<List<double?>> storedStartCandidates({
  required Map<String, dynamic> rawDiveData,
  required List<Map<String, dynamic>> tanksData,
}) {
  final rawTanks =
      (rawDiveData['tanks'] as List?)?.cast<Map<String, dynamic>>() ??
      tanksData;
  final hasHydrotank = tanksData.any(
    (t) => parsedTankRoleName(t['role']) == TankRole.hydrotank.name,
  );
  final asImported = hasHydrotank
      ? _backGasImportStarts(rawDiveData, rawTanks)
      : const <double?>[];
  double? startOf(List<Object?> tanks, int i) =>
      i < tanks.length ? _bar((tanks[i] as Map)['startPressure']) : null;

  return [
    for (var i = 0; i < tanksData.length; i++)
      [startOf(rawTanks, i), startOf(tanksData, i), startOf(asImported, i)],
  ];
}

/// Each file tank's start pressure as the import stored it while it took
/// every tank for back gas: resync deglitches with the file's Hydrotank
/// role, which spares a pump-in at the start, while before the Hydrotank
/// role the import's deglitch read that pump-in as a lead-in glitch. Each
/// entry is a tank map holding only its `startPressure`.
List<Map<String, dynamic>> _backGasImportStarts(
  Map<String, dynamic> diveData,
  List<Map<String, dynamic>> tanksData,
) {
  final asImported = deglitchDiveTankPressures({
    ...diveData,
    'tanks': [
      for (final t in tanksData)
        {
          for (final e in t.entries)
            if (e.key != 'role') e.key: e.value,
        },
    ],
  });
  return [
    for (final t in asImported['tanks'] as List)
      {'startPressure': (t as Map)['startPressure']},
  ];
}

double? _bar(Object? value) => value is num ? value.toDouble() : null;

/// Whether something says stored [row] is not the file tank with [serial]
/// and start pressures [starts] (issue #4665): serials both name that
/// differ, or, with no shared serial, a stored start pressure that agrees
/// with none the file gives. A side with no serial or no start pressure is
/// no evidence either way, so a file without pressures contradicts no
/// pressure the diver typed in.
bool contradictsStoredCylinder(
  DiveTank row,
  String? serial,
  List<double?> starts,
) {
  final stored = normalizeTransmitterSerial(row.transmitterSerial);
  if (stored != null && serial != null) return stored != serial;
  final bar = row.startPressure;
  final fileStarts = starts.whereType<double>();
  return bar != null &&
      fileStarts.isNotEmpty &&
      !fileStarts.any((p) => sameCylinderStartPressure(bar, p));
}

/// Whether something positively says stored [row] is the file tank with
/// [serial] and start pressure [starts] (issue #4665): the transmitter
/// serial both name, or a start pressure that agrees while the serials do
/// not contradict. Lining up in order is no such evidence, so a role only
/// this tank carries, the Hydrotank's, waits for it.
bool identifiesStoredCylinder(
  DiveTank row,
  String? serial,
  List<double?> starts,
) {
  final stored = normalizeTransmitterSerial(row.transmitterSerial);
  if (stored != null && serial != null) return stored == serial;
  final bar = row.startPressure;
  return bar != null &&
      starts.any((p) => p != null && sameCylinderStartPressure(bar, p));
}

/// Pairs the file tanks the `order` pass left unplaced ([fileIndexes], in
/// file order) with the stored cylinders it left unclaimed ([rows], in
/// stored order), by what tells a cylinder apart, never by position alone
/// (issue #4665): Shearwater Cloud and Subsurface tanks carry no order, and
/// a diver who removed or reordered a cylinder shifts every position after
/// it. Returns the stored row for each file index it places.
///
/// A transmitter serial both name pairs first: a tank pairs with the one
/// row whose serial it names, and both leave the rest of the pairing. Of
/// what is left, when every tank lines up with a row in order and no pair
/// contradicts itself (serials that differ, or a stored start pressure that
/// agrees with none of the tank's [starts]), they pair in order, which
/// settles two cylinders filled to the same pressure as Cloud import pairs
/// them. Otherwise a tank pairs with the one row whose start pressure agrees
/// and whose serial does not contradict it, and only when no other tank
/// points at that row too. Anything less certain stays unplaced.
Map<int, DiveTank> pairUnorderedTanks({
  required List<int> fileIndexes,
  required List<DiveTank> rows,
  required List<String?> serials,
  required List<List<double?>> starts,
}) {
  String? storedSerial(DiveTank row) =>
      normalizeTransmitterSerial(row.transmitterSerial);
  bool sameSerial(DiveTank row, int i) {
    final stored = storedSerial(row);
    return stored != null && serials[i] != null && stored == serials[i];
  }

  bool serialsConflict(DiveTank row, int i) {
    final stored = storedSerial(row);
    return stored != null && serials[i] != null && stored != serials[i];
  }

  bool pressureAgrees(DiveTank row, int i) {
    final bar = row.startPressure;
    return bar != null &&
        starts[i].any((p) => p != null && sameCylinderStartPressure(bar, p));
  }

  // A serial both sides name is the surest sign there is: those pair first,
  // and neither side is weighed again below.
  final bySerial = <int, DiveTank>{};
  for (final i in fileIndexes) {
    final named = [
      for (final row in rows)
        if (sameSerial(row, i)) row,
    ];
    if (named case [
      final row,
    ] when !bySerial.values.any((taken) => taken.id == row.id)) {
      bySerial[i] = row;
    }
  }
  final restIndexes = [
    for (final i in fileIndexes)
      if (!bySerial.containsKey(i)) i,
  ];
  final restRows = [
    for (final row in rows)
      if (!bySerial.values.any((taken) => taken.id == row.id)) row,
  ];

  final inOrder =
      restRows.length == restIndexes.length &&
      [
        for (var k = 0; k < restRows.length; k++) (restRows[k], restIndexes[k]),
      ].every(
        (pair) => !contradictsStoredCylinder(
          pair.$1,
          serials[pair.$2],
          starts[pair.$2],
        ),
      );
  if (inOrder) {
    return {
      ...bySerial,
      for (var k = 0; k < restRows.length; k++) restIndexes[k]: restRows[k],
    };
  }

  final candidates = {
    for (final i in restIndexes)
      i: [
        for (final row in restRows)
          if (!serialsConflict(row, i) && pressureAgrees(row, i)) row,
      ],
  };
  return {
    ...bySerial,
    for (final MapEntry(key: i, value: rowsFor) in candidates.entries)
      if (rowsFor case [final row]
          when candidates.values
                  .where((others) => others.any((r) => r.id == row.id))
                  .length ==
              1)
        i: row,
  };
}

/// How [pairResyncTanks] paired the file's cylinders with the stored ones:
/// [matched] holds, by file index, the stored row each file cylinder names.
/// [serials] and [starts] are what told them apart, by file index.
class ResyncTankPairing {
  const ResyncTankPairing({
    required this.matched,
    required this.storedLeftUnplaced,
    required this.serials,
    required this.starts,
    required Map<String, int> cylinderNumbers,
    this.hasStored = false,
    this.removedIndexes = const {},
    this.removedLeftUnplaced = false,
  }) : _cylinderNumbers = cylinderNumbers;

  final List<DiveTank?> matched;

  /// Whether a stored cylinder is left that no file cylinder took: a file
  /// cylinder that names none then adds nothing.
  final bool storedLeftUnplaced;

  /// Whether the dive has any stored cylinder.
  final bool hasStored;

  /// The file indexes no stored cylinder took that name a cylinder the
  /// diver removed (issue #5520): those add nothing.
  final Set<int> removedIndexes;

  /// Whether a removed cylinder is left that no file cylinder named: a file
  /// cylinder that names nothing then adds nothing, since it may be that one.
  final bool removedLeftUnplaced;

  final List<String?> serials;
  final List<List<double?>> starts;

  final Map<String, int> _cylinderNumbers;

  /// [row]'s number as the dive page shows it, from 1: its place among the
  /// dive's stored cylinders, never its `tank_order`, which a parser that
  /// gives no order leaves at 0 for every cylinder.
  int cylinderNumberOf(DiveTank row) =>
      _cylinderNumbers[row.id] ?? row.tankOrder + 1;
}

/// Pairs the file's cylinders, [tanksData], with [diveId]'s stored ones, as
/// a resync writes them: an explicit `order` claims the row with that
/// `tank_order` first, unless the row's serial or start pressure says it is
/// another cylinder, and whatever is left is paired by what tells the
/// cylinders apart, never by position alone (see [pairUnorderedTanks],
/// issue #4665). Writes nothing.
///
/// The file cylinders no stored one takes are then paired, by the same
/// rules, with [removed], the cylinders the diver removed as rows (issue
/// #5520). A stored cylinder always comes first, so one the diver added
/// back takes its tank from the record of its removal.
Future<ResyncTankPairing> pairResyncTanks(
  AppDatabase db, {
  required String diveId,
  required List<Map<String, dynamic>> tanksData,
  required Map<String, dynamic> rawDiveData,
  List<DiveTank> removed = const [],
}) async {
  // tank_order ties are real: a parser that emits no `order` had every one
  // of its tanks written at 0, so insertion order is the only thing left to
  // tell them apart, and it is the order the import wrote them in.
  final existing =
      await (db.select(db.diveTanks)
            ..where((t) => t.diveId.equals(diveId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.tankOrder),
              (t) => OrderingTerm.asc(db.diveTanks.rowId),
            ]))
          .get();

  final serials = [
    for (final t in tanksData)
      normalizeTransmitterSerial(t['transmitterSerial'] as String?),
  ];
  final starts = storedStartCandidates(
    rawDiveData: rawDiveData,
    tanksData: tanksData,
  );

  final allIndexes = [for (var i = 0; i < tanksData.length; i++) i];
  final stored = _pairWith(
    existing,
    fileIndexes: allIndexes,
    tanksData: tanksData,
    serials: serials,
    starts: starts,
  );
  final removedPass = _pairWith(
    removed,
    fileIndexes: [
      for (final i in allIndexes)
        if (!stored.placed.containsKey(i)) i,
    ],
    tanksData: tanksData,
    serials: serials,
    starts: starts,
  );
  return ResyncTankPairing(
    matched: [for (final i in allIndexes) stored.placed[i]],
    storedLeftUnplaced: stored.leftUnplaced,
    serials: serials,
    starts: starts,
    cylinderNumbers: {
      for (var i = 0; i < existing.length; i++) existing[i].id: i + 1,
    },
    hasStored: existing.isNotEmpty,
    removedIndexes: removedPass.placed.keys.toSet(),
    removedLeftUnplaced: removedPass.leftUnplaced,
  );
}

/// Pairs the file cylinders at [fileIndexes] with [rows]: an explicit
/// `order` claims the row with that `tank_order` first, unless the row's
/// serial or start pressure says it is another cylinder, and whatever is
/// left is paired by [pairUnorderedTanks]. Returns the row each file index
/// it places takes, and whether a row is left that no file cylinder took.
({Map<int, DiveTank> placed, bool leftUnplaced}) _pairWith(
  List<DiveTank> rows, {
  required List<int> fileIndexes,
  required List<Map<String, dynamic>> tanksData,
  required List<String?> serials,
  required List<List<double?>> starts,
}) {
  final byOrder = <int, DiveTank>{};
  for (final i in fileIndexes) {
    final order = tanksData[i]['order'];
    if (order is! int) continue;
    for (final row in rows) {
      if (row.tankOrder != order ||
          byOrder.values.any((taken) => taken.id == row.id)) {
        continue;
      }
      // Subsurface and MacDive number tanks by file position, and the
      // editor renumbers cylinders when one is removed: an order is taken
      // only where nothing says the row is another cylinder (#4665).
      if (contradictsStoredCylinder(row, serials[i], starts[i])) break;
      byOrder[i] = row;
      break;
    }
  }

  final unclaimed = [
    for (final row in rows)
      if (!byOrder.values.any((taken) => taken.id == row.id)) row,
  ];
  final byIdentity = pairUnorderedTanks(
    fileIndexes: [
      for (final i in fileIndexes)
        if (!byOrder.containsKey(i)) i,
    ],
    rows: unclaimed,
    serials: serials,
    starts: starts,
  );
  return (
    placed: {...byOrder, ...byIdentity},
    leftUnplaced: unclaimed.length > byIdentity.length,
  );
}
