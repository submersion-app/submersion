import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';

/// [tanks] as a download or re-parse writes them, with a dive computer's
/// sidemount stand-in [setting] applied (issue #5484): on a qualifying dive
/// ([sidemountStandInChanges]), the stand-in cylinder takes the real gas and
/// the pair become Sidemount Left and Right, with role source
/// [TankRoleSource.sidemountStandIn]. Unchanged when [setting] is null or the
/// dive does not qualify. A cylinder has readings when it has a start or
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

/// The tank indices [dive]'s samples read a pressure for.
Set<int> sampledTankIndicesOf(DownloadedDive dive) => {
  for (final sample in dive.profile) ...[
    if (sample.tankPressures case final pressures?)
      for (var i = 0; i < pressures.length; i++)
        if (pressures[i] != null) i,
    if (sample.pressure != null && sample.tankIndex != null) sample.tankIndex!,
  ],
};
