import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/dive_log/domain/entities/gas_switch.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// The ids of [switches] that only declare the gas the dive starts on, which
/// is not a gas switch (issue #5582).
///
/// A file import stores the starting gas as a switch at the first sample:
/// Subsurface writes a `gaschange` event there and other programs' UDDF a
/// `<switchmix>` on the first waypoint. A download never does
/// (`resolveGasSwitches` skips the first gas), so the same dive showed a
/// switch marker at its start only when it came from a file.
///
/// The switches in the start window (by [startingSwitchGraceSeconds] after
/// [diveStart], as [startingTankOf] reads it) are returned only when every
/// one of them names the cylinder [startingTankOf] picks with no switch at
/// all. Without them the dive still starts on that cylinder, so nothing the
/// timeline, SAC or deco reads changes. When any of them names another
/// cylinder, a stage or the second sidemount cylinder say, they are the
/// only record of what the dive started on, and none is returned. A switch
/// to a suit inflation bottle is never returned either: the bottle is not
/// the starting cylinder.
///
/// [onLoop] as for [startingTankOf].
Set<String> redundantStartingSwitchIds({
  required List<DiveTank> tanks,
  required Iterable<GasSwitch> switches,
  required int diveStart,
  bool onLoop = false,
}) {
  final window = [
    for (final sw in switches)
      if (sw.timestamp <= diveStart + startingSwitchGraceSeconds) sw,
  ];
  if (window.isEmpty) return const {};
  final starting = startingTankOf(
    tanks: tanks,
    switches: const [],
    diveStart: diveStart,
    onLoop: onLoop,
  );
  if (starting == null) return const {};
  if (window.any((sw) => sw.tankId != starting.id)) return const {};
  return {for (final sw in window) sw.id};
}
