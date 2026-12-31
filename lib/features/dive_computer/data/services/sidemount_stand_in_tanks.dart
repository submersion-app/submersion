import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';
import 'package:submersion/features/dive_log/domain/services/tank_pressure_series.dart';

/// [tanks] as a download or re-parse writes them, with a dive computer's
/// sidemount stand-in [setting] applied (issue #5484): on a qualifying dive
/// ([sidemountStandInChanges]), the stand-in cylinder takes the real gas and
/// the pair become Sidemount Left and Right, with role source
/// [TankRoleSource.sidemountStandIn]. Unchanged when [setting] is null or the
/// dive does not qualify, or when the computer did not record the mix of
/// either cylinder of the pair. A cylinder has readings when it has a start or
/// end pressure, or its index is in [sampled]: the transmitters the
/// profile's samples read.
List<TankData> applySidemountStandIn(
  List<TankData> tanks,
  StandInSetting? setting, {
  required DiveMode mode,
  Set<int> sampled = const {},
}) {
  if (setting == null) return tanks;
  final changes = sidemountStandInChanges(
    [
      for (final t in tanks)
        (
          slot: t.index,
          o2: t.o2Percent,
          he: t.hePercent,
          breathing: TankRole.fromName(t.role).isBreathingGas,
          hasReadings:
              t.startPressure != null ||
              t.endPressure != null ||
              sampled.contains(t.index),
        ),
    ],
    setting,
    mode: mode,
  );
  if (changes == null) return tanks;
  final bySlot = {for (final c in changes) c.slot: c};
  // A mix the computer did not record is the resolver's default, not a gas
  // to copy or to judge the pair by, so such a dive stays as parsed.
  if (tanks.any((t) => bySlot.containsKey(t.index) && !t.mixRecorded)) {
    return tanks;
  }
  return [
    for (final t in tanks)
      if (bySlot[t.index] case final change?)
        t.copyWith(
          o2Percent: change.o2,
          hePercent: change.he,
          role: change.role.name,
          roleSource: TankRoleSource.sidemountStandIn.name,
        )
      else
        t,
  ];
}

/// The tank indices [dive]'s samples read a pressure for, grouped as the
/// download stores their series ([groupPressuresByTank]), so a download, a
/// re-parse and the past-dive fix agree on which cylinders have readings.
Set<int> sampledTankIndicesOf(DownloadedDive dive) => {
  for (final MapEntry(key: index, value: points) in groupPressuresByTank([
    for (final s in dive.profile)
      (
        timeSeconds: s.timeSeconds,
        pressureBar: s.pressure,
        tankIndex: s.tankIndex,
        tankPressuresBar: s.tankPressures,
      ),
  ]).entries)
    if (points.isNotEmpty) index,
};
