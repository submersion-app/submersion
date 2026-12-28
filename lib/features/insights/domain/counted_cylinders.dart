import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/services/ccr_cylinder_role.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// The O2 share from which a cylinder is a deco gas rather than a bottom
/// gas, as the download path infers roles (decoMinO2Percent in
/// open_circuit_gas_role.dart).
const double _decoMinO2Percent = 41.0;

/// The roles of the gas a diver starts an open-circuit dive on.
const Set<TankRole> _bottomGasRoles = {...backmountRoles, ...sidemountRoles};

/// The one-of-a-kind cylinders a diver carries: a bottom gas, a rebreather's
/// diluent, its oxygen supply.
enum _Slot { bottomGas, diluent, oxygen }

/// The ids of [tanks] the Insights figures count on one dive, so a dive
/// consolidated from two computers counts each cylinder once.
///
/// Every cylinder of the primary recording counts. Consolidation merges
/// another computer's cylinder into a primary one when they match and drops
/// its row, so another recording's row that is left is either a cylinder
/// only that computer logged, or a copy it did not merge (issue #2661).
/// Such a row counts unless it is a copy (issue #4420: a stage only the
/// second computer logged left the dive out of the Stages count). It is a
/// copy when a cylinder already counted from another recording:
///
/// 1. holds the same gas, within [sameGasTolerancePct]; or
/// 2. fills a one-of-a-kind slot the row fills too: a bottom gas (a backup computer
///    left on air beside a primary on 32% logged one cylinder on a stale
///    mix), a diluent or an oxygen supply. On a [rebreather] dive each row
///    takes the role the CCR figures read it as ([ccrCylinderRole]): a back
///    gas row is the diluent, or the oxygen supply when it is pure O2.
///
/// Neither makes a copy of a cylinder the two tell apart ([_toldApart]): two
/// transmitters are two cylinders, and so are the two sides of a sidemount
/// pair (issue #5810: each side logged by its own computer, on one gas).
///
/// A recording is the tank's computer, and a tank that names no computer
/// belongs to its source. The primary's are those [primaryComputerId] uses
/// (its own and the ones consolidation shared with it) and those of
/// [primarySourceId] or of no source. With no primary source, every
/// cylinder counts. Rows are taken in [tanks] order, so of two other
/// computers' copies of one cylinder the first counts.
Set<String> countedCylinderIds(
  List<DiveTank> tanks, {
  required String? primarySourceId,
  required String? primaryComputerId,
  required bool rebreather,
}) {
  if (primarySourceId == null) return {for (final t in tanks) t.id};

  const primary = '';
  String recordingOf(DiveTank tank) {
    final computerId = tank.computerId;
    if (computerId == null) {
      final sourceId = tank.sourceId;
      return sourceId == null || sourceId == primarySourceId
          ? primary
          : 'source:$sourceId';
    }
    return primaryComputerId != null && tank.isUsedBy(primaryComputerId)
        ? primary
        : 'computer:$computerId';
  }

  final recordings = {for (final t in tanks) t.id: recordingOf(t)};
  final fromPrimary = [
    for (final t in tanks)
      if (recordings[t.id] == primary) t,
  ];
  return tanks
      .where((t) => recordings[t.id] != primary)
      .fold<List<DiveTank>>(fromPrimary, (counted, tank) {
        // A suit inflation bottle is not breathing gas (issue #4243): its
        // mix makes it a copy of another bottle only, never of a cylinder.
        final others = counted.where(
          (c) =>
              recordings[c.id] != recordings[tank.id] &&
              c.role.isBreathingGas == tank.role.isBreathingGas,
        );
        final slot = _slotOf(tank, rebreather: rebreather);
        final copy = others.any(
          (c) =>
              _oneTransmitter(c, tank) ||
              (!_toldApart(c, tank) &&
                  (_sameGas(c, tank) ||
                      (slot != null &&
                          _slotOf(c, rebreather: rebreather) == slot))),
        );
        return copy ? counted : [...counted, tank];
      })
      .map((t) => t.id)
      .toSet();
}

/// Whether [a] and [b] carry one transmitter: one cylinder, whatever gas or
/// role each computer gave it, since the serial is its identity.
bool _oneTransmitter(DiveTank a, DiveTank b) {
  final serialA = normalizeTransmitterSerial(a.transmitterSerial);
  return serialA != null &&
      serialA == normalizeTransmitterSerial(b.transmitterSerial);
}

/// Whether [a] and [b] are two cylinders whatever their gases say: they
/// carry two different transmitters, or, when a serial is missing, are the
/// left and right side of a sidemount pair.
bool _toldApart(DiveTank a, DiveTank b) {
  final serialA = normalizeTransmitterSerial(a.transmitterSerial);
  final serialB = normalizeTransmitterSerial(b.transmitterSerial);
  if (serialA != null && serialB != null) return serialA != serialB;
  return sidemountRoles.contains(a.role) &&
      sidemountRoles.contains(b.role) &&
      a.role != b.role;
}

bool _sameGas(DiveTank a, DiveTank b) =>
    (a.gasMix.o2 - b.gasMix.o2).abs() <= sameGasTolerancePct &&
    (a.gasMix.he - b.gasMix.he).abs() <= sameGasTolerancePct;

/// The one-of-a-kind slot [tank] fills, or null. On a [rebreather] dive the
/// role is the one the CCR figures read ([ccrCylinderRole]). Back gas and
/// sidemount rows at deco strength are not bottom gas: an import without
/// roles labels every cylinder back gas.
_Slot? _slotOf(DiveTank tank, {required bool rebreather}) {
  final role = rebreather ? ccrCylinderRole(tank) : tank.role;
  return switch (role) {
    TankRole.oxygenSupply => _Slot.oxygen,
    TankRole.diluent => _Slot.diluent,
    _
        when _bottomGasRoles.contains(role) &&
            tank.gasMix.o2 < _decoMinO2Percent =>
      _Slot.bottomGas,
    _ => null,
  };
}
