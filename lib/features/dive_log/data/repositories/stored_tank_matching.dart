import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/entities/tank_shared_computers.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// Which stored tank row takes each parsed tank index of a computer's
/// reading, for a re-parse or a replace-source re-import of that computer.
///
/// A row's source index wins (a reassignment, issue #1314), so a diver who
/// reordered the cylinders or moved a series to another row keeps that.
/// Rows from before v200 carry no source index and fall back to their
/// order. The source-index match takes only rows of [computerId]; the
/// fallback also takes rows attributed to no computer (legacy and manual
/// rows), never another computer's row on a multi-source dive. A row marked
/// kNoSourceTankIndex takes nothing. Each row takes at most one index,
/// claimed in [parsedIndices] order.
///
/// An index missing from the result has no stored row.
Map<int, DiveTank> matchStoredTanks(
  List<DiveTank> stored,
  Iterable<int> parsedIndices, {
  required String? computerId,
}) {
  final matched = <int, DiveTank>{};
  final claimed = <String>{};

  DiveTank? rowFor(int index) {
    for (final t in stored) {
      if (claimed.contains(t.id)) continue;
      if (t.computerId != computerId) continue;
      if (t.sourceTankIndex == index) return t;
    }
    for (final t in stored) {
      if (claimed.contains(t.id)) continue;
      if (t.computerId != null && t.computerId != computerId) continue;
      if (t.sourceTankIndex == null && t.tankOrder == index) return t;
    }
    return null;
  }

  for (final index in parsedIndices) {
    final row = rowFor(index);
    if (row == null) continue;
    claimed.add(row.id);
    matched[index] = row;
  }
  return matched;
}

/// Whether [row], a cylinder with no computer and no source index, is one
/// the diver added in the editor rather than a legacy row of [computerId]'s
/// download, so a re-parse or Replace Source never pairs it by order alone.
///
/// [sourceAccounted] settles it: a download since #5520 accounts for its
/// dive, and a re-parse accounts for one only once every row it matched has
/// gained a source index. Otherwise a row of [computerId] with a source
/// index (downloaded since v200) shows the download indexed what it wrote,
/// but only for a row listed after it: an older Replace Source appended an
/// indexed cylinder after a legacy row it paired by order without indexing,
/// and that legacy row sits before it, while a cylinder the diver adds is
/// listed after the computer's.
bool isDiverAddedTank(
  DiveTank row,
  List<DiveTank> stored, {
  required String? computerId,
  required bool sourceAccounted,
}) {
  if (row.computerId != null || row.sourceTankIndex != null) return false;
  if (sourceAccounted) return true;
  return computerId != null &&
      stored.any(
        (r) =>
            r.computerId == computerId &&
            r.sourceTankIndex != null &&
            r.tankOrder < row.tankOrder,
      );
}

/// One parsed cylinder of a reading, as [matchSharedTanks] reads it. [role]
/// is a [TankRole] name, or null for the default.
typedef SharedTankCandidate = ({
  int index,
  double o2Percent,
  double hePercent,
  String? role,
  String? transmitterSerial,
  double? startPressure,
  double? endPressure,
});

/// The same-gas tolerance a combine merges cylinders by
/// (DiveConsolidationBuilder.gasTolerancePct).
const double _sharedGasTolerancePct = 0.5;

/// How far apart two reported pressures of one cylinder may be, as the
/// combine compares them (DiveConsolidationBuilder._pressureToleranceBar).
const double _sharedPressureToleranceBar = 5.0;

/// Which stored cylinder of another computer takes each of [parsed], the
/// cylinders of [computerId]'s reading that have no row of their own, when
/// that cylinder already records [computerId] as sharing it (issue #5799).
///
/// A combine keeps one row for a cylinder two computers both logged and
/// lists the folded computer in its `shared_computer_ids`, dropping that
/// computer's own row. A Replace Source of it reads the same gas again,
/// and [matchStoredTanks] sees only its own rows, so without this the gas
/// came back as a second cylinder beside the one it shares.
///
/// Only a recorded share pairs: a cylinder of the same mix that does not
/// list [computerId] is a separate one, as two bailouts of one gas are.
/// The transmitter decides first, as it did for the combine: a row on the
/// reading's transmitter pairs whatever mix each computer was set to, and a
/// row on another transmitter never pairs. Otherwise a row pairs on the
/// same mix where each start and end pressure both sides report agrees, as
/// the combine required, its own role first, then any role of the same
/// breathing-gas kind (a diver may have changed the role since). Each row
/// takes at most one cylinder, claimed in [parsed] order within each of
/// those rules, and rows in [taken] take none.
Map<int, DiveTank> matchSharedTanks(
  List<DiveTank> stored,
  List<SharedTankCandidate> parsed, {
  required String? computerId,
  Set<String> taken = const {},
}) {
  if (computerId == null) return const {};
  final shared = [
    for (final row in stored)
      if (row.computerId != computerId &&
          !taken.contains(row.id) &&
          (decodeSharedComputerIds(
                row.sharedComputerIds,
              )?.contains(computerId) ??
              false))
        row,
  ];
  if (shared.isEmpty) return const {};

  // Whether the row and the reading name one transmitter, or null when
  // either names none.
  bool? sameTransmitter(DiveTank row, SharedTankCandidate tank) {
    final a = normalizeTransmitterSerial(row.transmitterSerial);
    final b = normalizeTransmitterSerial(tank.transmitterSerial);
    if (a == null || b == null) return null;
    return a == b;
  }

  bool sameMix(DiveTank row, SharedTankCandidate tank) =>
      (row.o2Percent - tank.o2Percent).abs() <= _sharedGasTolerancePct &&
      (row.hePercent - tank.hePercent).abs() <= _sharedGasTolerancePct;
  TankRole roleOf(SharedTankCandidate tank) => TankRole.fromName(tank.role);

  final matched = <int, DiveTank>{};
  final claimed = <String>{};
  void pass(bool Function(DiveTank row, SharedTankCandidate tank) fits) {
    for (final tank in parsed) {
      if (matched.containsKey(tank.index)) continue;
      for (final row in shared) {
        if (claimed.contains(row.id)) continue;
        if (!fits(row, tank)) continue;
        matched[tank.index] = row;
        claimed.add(row.id);
        break;
      }
    }
  }

  bool agree(double? a, double? b) =>
      a == null || b == null || (a - b).abs() <= _sharedPressureToleranceBar;

  // By mix, where no transmitter tells the cylinders apart and no pressure
  // both sides report says they differ.
  bool byMix(DiveTank row, SharedTankCandidate tank) =>
      sameTransmitter(row, tank) == null &&
      sameMix(row, tank) &&
      agree(row.startPressure, tank.startPressure) &&
      agree(row.endPressure, tank.endPressure);

  pass((row, tank) => sameTransmitter(row, tank) ?? false);
  pass(
    (row, tank) =>
        byMix(row, tank) && TankRole.fromName(row.tankRole) == roleOf(tank),
  );
  pass(
    (row, tank) =>
        byMix(row, tank) &&
        TankRole.fromName(row.tankRole).isBreathingGas ==
            roleOf(tank).isBreathingGas,
  );
  return matched;
}
