import 'package:collection/collection.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/entities/source_profile.dart';
import 'package:submersion/features/dive_log/domain/services/dive_consolidation_builder.dart';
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
///   keeps its logged pressures and its series from [divePressures]. The
///   computers that logged it alone say when it was breathed, so their
///   switches onto it count, and so does the switch that ends each stint
///   on it; their other switches do not, since the computer in view logged
///   its own changes of gas, on its own clock (#4300).
/// - A row only other computers logged that copies a cylinder of another
///   recording (one transmitter, or without serials the same gas and role:
///   a row consolidation left unmerged) is that cylinder again: it is left
///   out rather than counted twice, and a switch onto it lands on the
///   cylinder it copies.
///
/// [gasSwitches] are every computer's switches on the dive. [sourceProfiles]
/// identify when each computer began recording, so a starting-gas declaration
/// for the other side of a matched pair does not split its breathing window.
ComputerConsumptionInputs computerConsumptionInputs({
  required List<DiveTank> tanks,
  required String computerId,
  required List<GasSwitchWithTank> gasSwitches,
  required Map<String, List<TankPressurePoint>> ownPressures,
  required Map<String, List<TankPressurePoint>> divePressures,
  Iterable<SourceProfile> sourceProfiles = const [],
}) {
  final notSeen = cylindersOnlyOthersLogged(tanks, computerId);
  // A copy's twin: a cylinder in view, else an earlier row only others
  // logged, of a recording that is not the copy's own. Each cylinder is the
  // twin of one row per recording at most: two rows of one computer that
  // both match are two cylinders, such as independent doubles.
  final twinOf = <String, String>{};
  final kept = <DiveTank>[];
  final claimedBy = <String, Set<String>>{};
  for (final t in tanks.where((t) => !notSeen.contains(t.id))) {
    kept.add(t);
  }
  for (final t in tanks.where((t) => notSeen.contains(t.id))) {
    final recording = t.computerId!;
    final twin = kept.firstWhereOrNull(
      (c) =>
          !(claimedBy[c.id]?.contains(recording) ?? false) &&
          !_recordersOf(t).any(c.isUsedBy) &&
          _sameCylinder(t, c),
    );
    if (twin == null) {
      kept.add(t);
    } else {
      twinOf[t.id] = twin.id;
      (claimedBy[twin.id] ??= {}).add(recording);
    }
  }
  // In the dive's order.
  final order = {for (final (i, t) in tanks.indexed) t.id: i};
  kept.sort((x, y) => order[x.id]!.compareTo(order[y.id]!));
  final keptIds = {for (final t in kept) t.id};
  final othersOnly = notSeen.difference(twinOf.keys.toSet());
  String landing(GasSwitchWithTank sw) =>
      twinOf[sw.gasSwitch.tankId] ?? sw.gasSwitch.tankId;
  final keptById = {for (final t in kept) t.id: t};
  // A switch onto a copy lands on its twin, under the twin's name and mix.
  GasSwitchWithTank retargeted(GasSwitchWithTank sw) {
    final tankId = landing(sw);
    if (tankId == sw.gasSwitch.tankId) return sw;
    final twin = keptById[tankId]!;
    return GasSwitchWithTank(
      gasSwitch: sw.gasSwitch.copyWith(tankId: tankId),
      tankName: twin.name ?? '',
      gasMix: twin.gasMix.name,
      o2Fraction: twin.gasMix.o2 / 100,
      heFraction: twin.gasMix.he / 100,
    );
  }

  // Each other computer's switches onto the cylinders only it saw (its own
  // rows, or copies landing on one), and the switch that ends each stint.
  final otherRecorders = {
    for (final t in tanks)
      if (othersOnly.contains(twinOf[t.id] ?? t.id)) ..._recordersOf(t),
  };
  final firstSamples = <String, int>{};
  for (final source in sourceProfiles) {
    final recorder = source.computerId;
    if (recorder == null || !otherRecorders.contains(recorder)) continue;
    final first = source.points.map((p) => p.timestamp).minOrNull;
    if (first == null) continue;
    final previous = firstSamples[recorder];
    if (previous == null || first < previous) firstSamples[recorder] = first;
  }

  bool namesSideOfPair(GasSwitchWithTank sw, int? firstSample) {
    if (firstSample == null || sw.gasSwitch.timestamp > firstSample) {
      return false;
    }
    final tank = keptById[landing(sw)];
    return tank != null &&
        kept.any((t) => t.id != tank.id && isMatchedPair(tank, t));
  }

  final stints = <GasSwitchWithTank>{};
  for (final recorder in otherRecorders) {
    final own = [
      for (final sw in gasSwitches)
        if (sw.gasSwitch.computerId == recorder) sw,
    ]..sort((x, y) => x.gasSwitch.timestamp.compareTo(y.gasSwitch.timestamp));
    var onOthersOnly = false;
    for (final sw in own) {
      final onto = othersOnly.contains(landing(sw));
      if ((onto || onOthersOnly) &&
          !namesSideOfPair(sw, firstSamples[recorder])) {
        stints.add(sw);
      }
      onOthersOnly = onto;
    }
  }

  bool hasOwnSeries(DiveTank t) => ownPressures[t.id]?.isNotEmpty ?? false;
  return (
    tanks: [
      for (final t in kept)
        !othersOnly.contains(t.id) && hasOwnSeries(t)
            ? t.copyWith(clearStartPressure: true, clearEndPressure: true)
            : t,
    ],
    gasSwitches: [
      for (final sw in gasSwitches)
        if (keptIds.contains(landing(sw)) &&
            (sw.gasSwitch.appliesTo(computerId) || stints.contains(sw)))
          retargeted(sw),
    ],
    tankPressures: {
      for (final t in kept)
        if ((othersOnly.contains(t.id) ? divePressures : ownPressures)[t.id]
            case final series? when series.isNotEmpty)
          t.id: series,
    },
  );
}

/// The computers that logged [tank]: its own and those it is shared with.
List<String> _recordersOf(DiveTank tank) => [
  ?tank.computerId,
  ...?tank.sharedComputerIds,
];

/// Whether [a] and [b], logged by different computers, are one cylinder:
/// one transmitter, whatever gas or role each computer gave it, since the
/// serial is the cylinder's identity; without a serial on both, the same
/// gas and role, and logged pressures consolidation would accept as one
/// cylinder's (two cylinders of one gas that ended 50 bar apart are two).
bool _sameCylinder(DiveTank a, DiveTank b) {
  final serialA = normalizeTransmitterSerial(a.transmitterSerial);
  final serialB = normalizeTransmitterSerial(b.transmitterSerial);
  if (serialA != null && serialB != null) return serialA == serialB;
  return a.role == b.role &&
      (a.gasMix.o2 - b.gasMix.o2).abs() <= sameGasTolerancePct &&
      (a.gasMix.he - b.gasMix.he).abs() <= sameGasTolerancePct &&
      DiveConsolidationBuilder.pressuresAgree(
        a.startPressure,
        b.startPressure,
      ) &&
      DiveConsolidationBuilder.pressuresAgree(a.endPressure, b.endPressure);
}
