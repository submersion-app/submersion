import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';

/// The files whose import can keep a dive computer's log undecoded (see
/// UndecodedDiveLog).
const _logKeepingFormats = {
  ImportFormat.shearwaterDb,
  ImportFormat.macdiveSqlite,
};

/// Whether [stored] are the cylinders a logbook file listed for a dive whose
/// kept log is about to be decoded for the first time (issue #4165).
///
/// No computer has read them yet, so none has a source index. A re-parse of
/// a download takes such a cylinder for one the diver added and leaves it
/// alone; these are the ones the log is about. Once decoded, a cylinder has
/// its index and later re-parses pair it as any other.
bool areUnreadFileCylinders(
  List<DiveTank> stored, {
  required DiveDataSourcesData source,
  required RemovedCylinders record,
}) =>
    source.rawData != null &&
    _logKeepingFormats.any((f) => f.name == source.sourceFileFormat) &&
    stored.every((row) => row.sourceTankIndex == null) &&
    record.removed.every((c) => c.sourceTankIndex == null);

/// Which of the file's cylinders takes each cylinder [parsed] from the log,
/// by its index, and in `omitted` the ones the dive does not take.
///
/// The file numbers its cylinders its own way, so the order says nothing. A
/// pair agrees on start pressure and gas, else on start pressure alone (an
/// export can give every cylinder the first gas), else on gas alone. A dive
/// with one cylinder that breathed one gas pairs the two whatever they say.
///
/// The computer also lists gases that were only set on it. As in an import
/// that decodes the log at once, a gas the file has no cylinder for is added
/// only when [used] names it: it was breathed, or a transmitter read it. A
/// file with no cylinders at all takes them all, as a download does. A
/// cylinder the diver has [removed] since the import is paired too, so that
/// it is not added back.
({Map<int, DiveTank> rows, Set<int> omitted}) pairFileCylinders({
  required String diveId,
  required List<DiveTank> stored,
  required List<RemovedCylinder> removed,
  required List<TankData> parsed,
  required Set<int> used,
}) {
  final gone = {
    for (final (i, c) in removed.indexed)
      'removed-$i': c.asRow(id: 'removed-$i', diveId: diveId),
  };
  final rows = [...stored, ...gone.values];
  if (rows.isEmpty) return (rows: const {}, omitted: const {});

  // Used gases first, so that one only set on the computer never takes the
  // cylinder of its twin.
  final tanks = [
    ...parsed.where((t) => used.contains(t.index)),
    ...parsed.where((t) => !used.contains(t.index)),
  ];
  final pairs = <int, DiveTank>{};
  Iterable<DiveTank> freeRows() =>
      rows.where((r) => !pairs.values.any((p) => p.id == r.id));
  Iterable<TankData> freeTanks() =>
      tanks.where((t) => !pairs.containsKey(t.index));

  void pairWhere(bool Function(DiveTank, TankData) agree) {
    for (final tank in freeTanks().toList()) {
      final row = freeRows().where((r) => agree(r, tank)).firstOrNull;
      if (row != null) pairs[tank.index] = row;
    }
  }

  pairWhere((r, t) => _samePressure(r, t) && _sameGas(r, t));
  // A pressure two cylinders share tells neither of them apart.
  for (final tank in freeTanks().toList()) {
    final near = freeRows().where((r) => _samePressure(r, tank)).toList();
    if (near.length != 1) continue;
    final rivals = freeTanks().where((t) => _samePressure(near.single, t));
    if (rivals.length == 1) pairs[tank.index] = near.single;
  }
  pairWhere(_sameGas);
  if (rows.length == 1 && used.length == 1 && pairs.isEmpty) {
    pairs[used.single] = rows.single;
  }

  return (
    rows: {
      for (final MapEntry(key: index, value: row) in pairs.entries)
        if (!gone.containsKey(row.id)) index: row,
    },
    omitted: {
      for (final MapEntry(key: index, value: row) in pairs.entries)
        if (gone.containsKey(row.id)) index,
      for (final tank in freeTanks())
        if (!used.contains(tank.index)) tank.index,
    },
  );
}

bool _samePressure(DiveTank row, TankData tank) {
  final stored = row.startPressure;
  final reading = tank.startPressure;
  return stored != null &&
      reading != null &&
      sameCylinderStartPressure(stored, reading);
}

/// Whether [tank] holds [row]'s gas. A gas the resolver filled in, for a
/// transmitter the computer never linked to one, says nothing.
bool _sameGas(DiveTank row, TankData tank) =>
    tank.mixRecorded &&
    (row.o2Percent - tank.o2Percent).abs() <= 0.5 &&
    (row.hePercent - tank.hePercent).abs() <= 0.5;
