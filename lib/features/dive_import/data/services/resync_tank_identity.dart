import 'package:drift/drift.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/cylinder_numbers_query.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';
import 'package:submersion/features/dive_log/data/services/hand_set_fields.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart'
    show GasMix;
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
/// the one the import stored while it took every tank for back gas. A tank
/// the file gives no start has none: the start the clean-up reads from its
/// readings (issue #6188) says nothing about one the diver typed.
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
      if (startOf(rawTanks, i) case final reported?)
        [reported, startOf(tanksData, i), startOf(asImported, i)]
      else
        const [],
  ];
}

/// For each of the file's tanks, the start pressure the clean-up read from
/// its readings where the file gives none (issue #6188), else null.
///
/// An import stores it, so it recognises the cylinder it came from after the
/// diver reorders them. It never contradicts one: a stored start that differs
/// may be the diver's.
List<double?> startsReadFromReadings({
  required Map<String, dynamic> rawDiveData,
  required List<Map<String, dynamic>> tanksData,
}) {
  final rawTanks = (rawDiveData['tanks'] as List?) ?? tanksData;
  return [
    for (var i = 0; i < tanksData.length; i++)
      i < rawTanks.length && _bar((rawTanks[i] as Map)['startPressure']) == null
          ? _bar(tanksData[i]['startPressure'])
          : null,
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
///
/// A [gas] the stored mix differs from contradicts it too, whatever the
/// serials say: the order a file gives shifts after the diver removes a
/// cylinder, and cylinders filled to one pressure are told apart by nothing
/// else, so without it a resync wrote each file gas onto its neighbour. A mix
/// the diver marked as set by hand is the exception, since it was corrected
/// to differ (see [gasContradictsStoredCylinder]).
bool contradictsStoredCylinder(
  DiveTank row,
  String? serial,
  List<double?> starts, {
  GasMix? gas,
}) {
  if (gasContradictsStoredCylinder(row, gas)) return true;
  final stored = normalizeTransmitterSerial(row.transmitterSerial);
  if (stored != null && serial != null) return stored != serial;
  final bar = row.startPressure;
  final fileStarts = starts.whereType<double>();
  return bar != null &&
      fileStarts.isNotEmpty &&
      !fileStarts.any((p) => sameCylinderStartPressure(bar, p));
}

/// Whether the file's [gas] says stored [row] is another cylinder: its O2 or
/// helium differs by more than an analyser's half percent, and the diver did
/// not mark the stored mix as set by hand. No [gas] is no evidence.
bool gasContradictsStoredCylinder(DiveTank row, GasMix? gas) {
  if (gas == null) return false;
  final marks = cylinderHandSetFieldsOf(HandSetMarks.decode(row.handSetFields));
  if (marks.contains(CylinderHandSetField.gasMix)) return false;
  return (row.o2Percent - gas.o2).abs() > 0.5 ||
      (row.hePercent - gas.he).abs() > 0.5;
}

/// [fileGases] when they can tell the file's cylinders from [rows], the
/// stored and removed ones; otherwise none, as before gas counted.
///
/// They can when every row's mix (bar one the diver set by hand) is one the
/// file lists: a row then lined up with a tank breathing another gas is a
/// position that shifted, as one does after the diver removes or reorders a
/// cylinder. A row whose mix the file no longer lists is a gas a parser fix
/// corrected, and its position is still the best evidence there is.
List<GasMix?> gasesTellCylindersApart(
  List<GasMix?> fileGases,
  List<DiveTank> rows,
) {
  final known = fileGases.whereType<GasMix>().toList();
  final tellApart =
      known.isNotEmpty &&
      rows.every(
        (row) => known.any((gas) => !gasContradictsStoredCylinder(row, gas)),
      );
  return tellApart ? fileGases : const [];
}

/// The gas each of the file's [tanksData] names, null where it names none.
List<GasMix?> fileTankGases(List<Map<String, dynamic>> tanksData) => [
  for (final t in tanksData)
    if (t['gasMix'] case final GasMix gas) gas else null,
];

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
///
/// The tank's gas ([gases], empty or short for none) weighs only against
/// position: lining up in order never pairs a row breathing another gas (see
/// [contradictsStoredCylinder]), while a start pressure that names one row
/// pairs it whatever the gas, so a parser fix to a mix still reaches the
/// cylinder. Where the start pressure names several rows, the one whose gas
/// agrees is the tank's.
Map<int, DiveTank> pairUnorderedTanks({
  required List<int> fileIndexes,
  required List<DiveTank> rows,
  required List<String?> serials,
  required List<List<double?>> starts,
  List<GasMix?> gases = const [],
}) {
  GasMix? gasOf(int i) => i < gases.length ? gases[i] : null;

  // A serial both sides name is the surest sign there is: those pair first,
  // and neither side is weighed again below.
  final bySerial = <int, DiveTank>{};
  for (final i in fileIndexes) {
    final named = [
      for (final row in rows)
        if (_sameSerial(row, serials[i])) row,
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
          gas: gasOf(pair.$2),
        ),
      );
  if (inOrder) {
    return {
      ...bySerial,
      for (var k = 0; k < restRows.length; k++) restIndexes[k]: restRows[k],
    };
  }

  return {
    ...bySerial,
    ..._pairByStart(
      fileIndexes: restIndexes,
      rows: restRows,
      serials: serials,
      starts: starts,
      gases: gases,
    ),
  };
}

bool _sameSerial(DiveTank row, String? serial) =>
    serial != null &&
    normalizeTransmitterSerial(row.transmitterSerial) == serial;

/// Each of the file tanks [fileIndexes] with the one of [rows] whose start
/// pressure agrees with its [starts] and whose serial does not contradict it,
/// where no other tank points at that row too. Of several such rows, the one
/// whose gas agrees with the tank's.
Map<int, DiveTank> _pairByStart({
  required List<int> fileIndexes,
  required List<DiveTank> rows,
  required List<String?> serials,
  required List<List<double?>> starts,
  required List<GasMix?> gases,
}) {
  GasMix? gasOf(int i) => i < gases.length ? gases[i] : null;
  bool serialsConflict(DiveTank row, int i) {
    final stored = normalizeTransmitterSerial(row.transmitterSerial);
    return stored != null && serials[i] != null && stored != serials[i];
  }

  bool pressureAgrees(DiveTank row, int i) {
    final bar = row.startPressure;
    return bar != null &&
        starts[i].any((p) => p != null && sameCylinderStartPressure(bar, p));
  }

  List<DiveTank> narrowedByGas(List<DiveTank> rows, int i) =>
      rows.length < 2 || gasOf(i) == null
      ? rows
      : [
          for (final row in rows)
            if (!gasContradictsStoredCylinder(row, gasOf(i))) row,
        ];
  final candidates = {
    for (final i in fileIndexes)
      i: narrowedByGas([
        for (final row in rows)
          if (!serialsConflict(row, i) && pressureAgrees(row, i)) row,
      ], i),
  };
  return {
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

  /// [row]'s number as the dive page shows it, from 1: its place in gas
  /// order among the dive's stored cylinders, never its `tank_order`, which a parser that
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
///
/// Last, a parser fix to one cylinder's mix: when the only file cylinder
/// left and the only stored one left share an order, and only their gas
/// kept them apart, they are one cylinder whose mix the file corrects. Gas
/// tells cylinders apart only while every stored mix is listed, and a mix
/// another cylinder also breathes is listed though this one's changed.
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
  final readStarts = startsReadFromReadings(
    rawDiveData: rawDiveData,
    tanksData: tanksData,
  );
  final gases = gasesTellCylindersApart(fileTankGases(tanksData), [
    ...existing,
    ...removed,
  ]);

  final allIndexes = [for (var i = 0; i < tanksData.length; i++) i];
  final stored = _pairWith(
    existing,
    fileIndexes: allIndexes,
    tanksData: tanksData,
    serials: serials,
    starts: starts,
    readStarts: readStarts,
    gases: gases,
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
    readStarts: readStarts,
    gases: gases,
  );
  final fileLeft = [
    for (final i in allIndexes)
      if (!stored.placed.containsKey(i) && !removedPass.placed.containsKey(i))
        i,
  ];
  final rowsLeft = [
    for (final row in existing)
      if (!stored.placed.values.any((taken) => taken.id == row.id)) row,
  ];
  final corrected =
      fileLeft.length == 1 &&
          rowsLeft.length == 1 &&
          !removedPass.leftUnplaced &&
          tanksData[fileLeft.single]['order'] == rowsLeft.single.tankOrder &&
          !contradictsStoredCylinder(
            rowsLeft.single,
            serials[fileLeft.single],
            starts[fileLeft.single],
          )
      ? (index: fileLeft.single, row: rowsLeft.single)
      : null;
  final placed = {
    ...stored.placed,
    if (corrected != null) corrected.index: corrected.row,
  };
  return ResyncTankPairing(
    matched: [for (final i in allIndexes) placed[i]],
    storedLeftUnplaced: stored.leftUnplaced && corrected == null,
    serials: serials,
    starts: starts,
    cylinderNumbers: cylinderNumbersOf(existing),
    hasStored: existing.isNotEmpty,
    removedIndexes: removedPass.placed.keys.toSet(),
    removedLeftUnplaced: removedPass.leftUnplaced,
  );
}

/// Pairs the file cylinders at [fileIndexes] with [rows]: a start pressure
/// read from the readings ([readStarts]) claims the one row that holds it
/// first, then an explicit `order` the row with that `tank_order`, unless the
/// row's serial or start pressure says it is another cylinder, and whatever is
/// left is paired by [pairUnorderedTanks]. Returns the row each file index
/// it places takes, and whether a row is left that no file cylinder took.
({Map<int, DiveTank> placed, bool leftUnplaced}) _pairWith(
  List<DiveTank> rows, {
  required List<int> fileIndexes,
  required List<Map<String, dynamic>> tanksData,
  required List<String?> serials,
  required List<List<double?>> starts,
  required List<double?> readStarts,
  required List<GasMix?> gases,
}) {
  GasMix? gasOf(int i) => i < gases.length ? gases[i] : null;
  // A serial both sides name outranks a start pressure, so those tanks and
  // rows are left to the pairing below.
  final byReadings = _pairByStart(
    fileIndexes: [
      for (final i in fileIndexes)
        if (!rows.any((row) => _sameSerial(row, serials[i]))) i,
    ],
    rows: [
      for (final row in rows)
        if (!fileIndexes.any((i) => _sameSerial(row, serials[i]))) row,
    ],
    serials: serials,
    starts: [
      for (final (i, reported) in starts.indexed)
        readStarts[i] == null ? reported : [readStarts[i]],
    ],
    gases: gases,
  );
  final claimed = <int, DiveTank>{
    for (final MapEntry(key: i, value: row) in byReadings.entries)
      if (readStarts[i] != null) i: row,
  };
  for (final i in fileIndexes) {
    if (claimed.containsKey(i)) continue;
    final order = tanksData[i]['order'];
    if (order is! int) continue;
    for (final row in rows) {
      if (row.tankOrder != order ||
          claimed.values.any((taken) => taken.id == row.id)) {
        continue;
      }
      // Subsurface and MacDive number tanks by file position, and the
      // editor renumbers cylinders when one is removed: an order is taken
      // only where nothing says the row is another cylinder (#4665).
      if (contradictsStoredCylinder(
        row,
        serials[i],
        starts[i],
        gas: gasOf(i),
      )) {
        break;
      }
      claimed[i] = row;
      break;
    }
  }

  final unclaimed = [
    for (final row in rows)
      if (!claimed.values.any((taken) => taken.id == row.id)) row,
  ];
  final byIdentity = pairUnorderedTanks(
    fileIndexes: [
      for (final i in fileIndexes)
        if (!claimed.containsKey(i)) i,
    ],
    rows: unclaimed,
    serials: serials,
    starts: starts,
    gases: gases,
  );
  return (
    placed: {...claimed, ...byIdentity},
    leftUnplaced: unclaimed.length > byIdentity.length,
  );
}
