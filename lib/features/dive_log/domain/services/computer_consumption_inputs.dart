import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/multi_cylinder_consumption.dart';
import 'package:submersion/features/dive_log/domain/services/transmitter_serial.dart';

/// The cylinders, switches and pressure series a gas consumption breakdown
/// of one computer's recording reads.
typedef ComputerConsumptionInputs = ({
  List<DiveTank> tanks,
  List<GasSwitchWithTank> gasSwitches,
  Map<String, List<TankPressurePoint>> tankPressures,
});

/// The ids of [tanks] that only computers other than [computerId] logged
/// (see [DiveTank.isUsedBy]).
Set<String> cylindersOnlyOthersLogged(
  List<DiveTank> tanks,
  String computerId,
) => {
  for (final t in tanks)
    if (!t.isUsedBy(computerId)) t.id,
};

/// What the gas consumption of [computerId]'s recording reads on a dive of
/// [tanks], so its segment card and consumption curve add up to the dive's
/// own gas used, as `Dive.sac` counts it, whichever computer is in view.
///
/// - A cylinder the computer breathed ([DiveTank.isUsedBy]) is read from its
///   own series in [ownPressures]: where it has one, the logged start and end
///   pressures are dropped, since those of a cylinder two computers shared
///   are the primary's (issue #5308). One it has no series for keeps its
///   logged pressures. Its switches are the computer's own or unattributed.
/// - A cylinder only other computers logged was breathed all the same (issue
///   #5810: the other side of a sidemount pair on a second computer). It
///   keeps its logged pressures and its series from [divePressures], and
///   every switch of the computers that logged it counts, since they alone
///   say when it was breathed, the switch back off it included. One that
///   copies a cylinder in view (one transmitter, or without serials the
///   same gas and role: a row consolidation left unmerged)
///   is that cylinder again, so it is left out rather than counted twice.
///
/// [gasSwitches] are every computer's switches on the dive.
ComputerConsumptionInputs computerConsumptionInputs({
  required List<DiveTank> tanks,
  required String computerId,
  required List<GasSwitchWithTank> gasSwitches,
  required Map<String, List<TankPressurePoint>> ownPressures,
  required Map<String, List<TankPressurePoint>> divePressures,
}) {
  final notSeen = cylindersOnlyOthersLogged(tanks, computerId);
  final inView = [
    for (final t in tanks)
      if (!notSeen.contains(t.id)) t,
  ];
  final copies = {
    for (final t in tanks)
      if (notSeen.contains(t.id) && inView.any((v) => _sameCylinder(t, v)))
        t.id,
  };
  final othersOnly = notSeen.difference(copies);
  tanks = [
    for (final t in tanks)
      if (!copies.contains(t.id)) t,
  ];
  final otherRecorders = {
    for (final t in tanks)
      if (othersOnly.contains(t.id)) ...[
        ?t.computerId,
        ...?t.sharedComputerIds,
      ],
  };
  bool hasOwnSeries(DiveTank t) => ownPressures[t.id]?.isNotEmpty ?? false;
  final tankIds = {for (final t in tanks) t.id};
  return (
    tanks: [
      for (final t in tanks)
        !othersOnly.contains(t.id) && hasOwnSeries(t)
            ? t.copyWith(clearStartPressure: true, clearEndPressure: true)
            : t,
    ],
    gasSwitches: [
      for (final sw in gasSwitches)
        if (tankIds.contains(sw.gasSwitch.tankId) &&
            (sw.gasSwitch.appliesTo(computerId) ||
                otherRecorders.contains(sw.gasSwitch.computerId)))
          sw,
    ],
    tankPressures: {
      for (final t in tanks)
        if ((othersOnly.contains(t.id) ? divePressures : ownPressures)[t.id]
            case final series? when series.isNotEmpty)
          t.id: series,
    },
  );
}

/// Whether [a] and [b], logged by different computers, are one cylinder:
/// one transmitter, whatever gas or role each computer gave it, since the
/// serial is the cylinder's identity; without a serial on both, the same
/// gas and role.
bool _sameCylinder(DiveTank a, DiveTank b) {
  final serialA = normalizeTransmitterSerial(a.transmitterSerial);
  final serialB = normalizeTransmitterSerial(b.transmitterSerial);
  if (serialA != null && serialB != null) return serialA == serialB;
  return a.role == b.role &&
      (a.gasMix.o2 - b.gasMix.o2).abs() <= sameGasTolerancePct &&
      (a.gasMix.he - b.gasMix.he).abs() <= sameGasTolerancePct;
}
