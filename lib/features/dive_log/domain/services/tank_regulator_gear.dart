import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// The regulators [after] has on its cylinders that no cylinder in [before]
/// had, in the order the cylinders list them, each once (issue #5508).
///
/// A regulator chosen on a cylinder joins the dive's gear, as an own
/// cylinder does (issue #2599), so the Equipment card lists it. Only a new
/// choice counts: a regulator moved to another cylinder, or one a dive was
/// saved with before, is left to the gear list as the diver has it.
List<String> regulatorsNewlyOnTanks(
  List<DiveTank> before,
  List<DiveTank> after,
) {
  final had = {for (final tank in before) ...tank.regulatorIds};
  final added = <String>{
    for (final tank in after)
      for (final id in tank.regulatorIds)
        if (!had.contains(id)) id,
  };
  return added.toList();
}
