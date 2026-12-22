import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// How far apart two mixes may be, in percentage points of O2 and of helium
/// alike, and still be one gas logged under a stand-in (issue #5484). Air
/// with EAN20, EAN22 or EAN23 is close; Air with EAN50 is a real deco gas.
/// Not [sameGasTolerancePct], which says two mixes are the same gas.
const double kStandInGasMaxDifferencePct = 3.0;

/// A dive computer's sidemount stand-in setting: which transmitter slot
/// carries the real gas, and whose cylinder is on the left. Slot 0 is
/// Transmitter 1, slot 1 is Transmitter 2.
typedef StandInSetting = ({int realSlot, int leftSlot});

/// One cylinder as the rule sees it: its transmitter [slot] (the parsed tank
/// index, or a stored row's source index), its mix, whether the diver
/// breathes from it, and whether the computer reported pressures for it.
typedef StandInCylinder = ({
  int slot,
  double o2,
  double he,
  bool breathing,
  bool hasReadings,
});

/// What the rule makes of the cylinder in [slot].
typedef StandInChange = ({int slot, double o2, double he, TankRole role});

/// Whether two mixes are close enough to be one gas under a stand-in.
bool mixesAreClose(double o2a, double hea, double o2b, double heb) =>
    (o2a - o2b).abs() <= kStandInGasMaxDifferencePct &&
    (hea - heb).abs() <= kStandInGasMaxDifferencePct;

/// The sidemount pair a computer with no sidemount mode logged as two gases
/// (issue #5484), or null when the dive does not qualify.
///
/// A dive qualifies when it is open circuit and the breathing cylinders the
/// computer read a transmitter for are exactly slots 0 and 1, with close
/// mixes ([mixesAreClose]). A gas the computer lists with no readings is not
/// a cylinder it reported: it neither blocks the pair nor joins it.
///
/// Then the cylinder not on [StandInSetting.realSlot] takes the real one's
/// mix, the one on [StandInSetting.leftSlot] becomes Sidemount Left and the
/// other Sidemount Right. The result lists slot 0, then slot 1.
List<StandInChange>? sidemountStandInChanges(
  List<StandInCylinder> cylinders,
  StandInSetting setting, {
  required DiveMode mode,
}) {
  if (mode != DiveMode.oc) return null;
  final reported = [
    for (final c in cylinders)
      if (c.breathing && c.hasReadings) c,
  ];
  if (reported.length != 2) return null;
  final bySlot = {for (final c in reported) c.slot: c};
  final first = bySlot[0];
  final second = bySlot[1];
  if (first == null || second == null) return null;
  if (!mixesAreClose(first.o2, first.he, second.o2, second.he)) return null;

  final real = setting.realSlot == 1 ? second : first;
  TankRole sideOf(int slot) => slot == setting.leftSlot
      ? TankRole.sidemountLeft
      : TankRole.sidemountRight;
  return [
    for (final slot in const [0, 1])
      (slot: slot, o2: real.o2, he: real.he, role: sideOf(slot)),
  ];
}

/// Two cylinders of a dive that could be one sidemount pair.
typedef SidemountPair = ({DiveTank first, DiveTank second});

/// The one pair of breathing cylinders on an open-circuit dive whose mixes
/// are close, in [tanks]' order, for the cylinders card's action. Null when
/// there is none or more than one, or when the pair already is Sidemount
/// Left and Right on one mix.
SidemountPair? sidemountPairOf(List<DiveTank> tanks, DiveMode mode) {
  if (mode != DiveMode.oc) return null;
  final breathing = [
    for (final t in tanks)
      if (t.role.isBreathingGas) t,
  ];
  SidemountPair? found;
  for (var i = 0; i < breathing.length; i++) {
    for (var j = i + 1; j < breathing.length; j++) {
      final a = breathing[i];
      final b = breathing[j];
      if (!mixesAreClose(a.gasMix.o2, a.gasMix.he, b.gasMix.o2, b.gasMix.he)) {
        continue;
      }
      if (found != null) return null;
      found = (first: a, second: b);
    }
  }
  if (found == null) return null;
  final roles = {found.first.role, found.second.role};
  final isPair =
      roles.length == 2 &&
      roles.contains(TankRole.sidemountLeft) &&
      roles.contains(TankRole.sidemountRight);
  if (isPair && found.first.gasMix == found.second.gasMix) return null;
  return found;
}

/// [tanks] with [pair] made a sidemount pair: the cylinder of [pair] that is
/// not [realTankId] takes [realTankId]'s mix, [leftTankId] becomes Sidemount
/// Left and the other Sidemount Right, both as roles the diver chose (no
/// role source). [realTankId] and [leftTankId] each name a cylinder of
/// [pair], the same one or not. Every other cylinder and field is kept.
List<DiveTank> withSidemountPair(
  List<DiveTank> tanks, {
  required SidemountPair pair,
  required String realTankId,
  required String leftTankId,
}) {
  final real = pair.first.id == realTankId ? pair.first : pair.second;
  final ids = {pair.first.id, pair.second.id};
  return [
    for (final t in tanks)
      if (ids.contains(t.id))
        t.copyWith(
          gasMix: real.gasMix,
          role: t.id == leftTankId
              ? TankRole.sidemountLeft
              : TankRole.sidemountRight,
          clearRoleSource: true,
        )
      else
        t,
  ];
}
