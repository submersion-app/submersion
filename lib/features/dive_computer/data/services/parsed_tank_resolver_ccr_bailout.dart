part of 'parsed_tank_resolver.dart';

/// How far apart a stored gas percentage may be from a parsed one and still
/// be the same mix, the tolerance the re-parse's other stored-row tests use.
const double _storedMixTolerancePercent = 0.5;

/// The Deco or Stage role the importer gave the open-circuit gas with
/// [o2Percent] and [hePercent] on [parsed] before every such gas on a CCR
/// dive became a bailout (issue #5801), or null when it gave that gas
/// neither.
///
/// Up to #5801 the open-circuit gases of a CCR dive with a known diluent
/// were ranked against each other: the leanest became Bailout, every other
/// gas at or above 41% O2 Deco, and the rest Stage. A stored role carries no
/// mark of who set it, so a re-parse reads a stored Deco or Stage that this
/// ranking gives the same gas as the importer's guess, not the diver's
/// choice. A stored gas is matched to the closest gas of [parsed] within half
/// a percent; null when none matches, when the gas carries a reported usage,
/// when the ranking made it the bailout, and on any dive the ranking did not
/// apply to.
String? rankedCcrGasRoleBefore5801(
  pigeon.ParsedDive parsed, {
  required double o2Percent,
  required double hePercent,
}) {
  final gasMixes = _gasMixesWithInferredDiluent(
    parsed,
    _inferredDiluentGasIndex(parsed),
  );
  if (parsed.diveMode != 'ccr' ||
      !gasMixes.any((g) => g.usage == _diluentUsage)) {
    return null;
  }
  final candidates = [
    for (var i = 0; i < gasMixes.length; i++)
      if (!_hasReportedUsage(gasMixes[i])) i,
  ];
  if (candidates.isEmpty) return null;
  // The stored gas is the candidate closest to it, so a role the diver set
  // on one gas is never read against a near neighbour's ranking.
  int? closest;
  double? closestDistance;
  for (final i in candidates) {
    final o2Off = (gasMixes[i].o2Percent - o2Percent).abs();
    final heOff = (gasMixes[i].hePercent - hePercent).abs();
    if (o2Off > _storedMixTolerancePercent ||
        heOff > _storedMixTolerancePercent) {
      continue;
    }
    final distance = o2Off + heOff;
    if (closestDistance == null || distance < closestDistance) {
      closest = i;
      closestDistance = distance;
    }
  }
  if (closest == null) return null;
  final role = _rankedBailoutCandidates(gasMixes, candidates)[closest];
  return role == TankRole.bailout.name ? null : role;
}

/// The pre-#5801 ranking of [candidates] (positions into [gasMixes], every
/// gas with no reported usage), keyed by gas index:
/// 1. the lowest O2 percentage became [TankRole.bailout]; a tie was broken
///    by the higher helium percentage, and a further tie gave Bailout to
///    every still-tied gas, while a gas that only lost the helium tie-break
///    fell through;
/// 2. every other gas at or above [_decoMinO2Percent] became
///    [TankRole.deco];
/// 3. everything else became [TankRole.stage].
Map<int, String> _rankedBailoutCandidates(
  List<pigeon.GasMix> gasMixes,
  List<int> candidates,
) {
  final lowestO2 = candidates
      .map((i) => gasMixes[i].o2Percent)
      .reduce((a, b) => a < b ? a : b);
  final atLowestO2 = candidates.where(
    (i) => _nearlyEqualPercent(gasMixes[i].o2Percent, lowestO2),
  );
  final highestHeAtLowestO2 = atLowestO2
      .map((i) => gasMixes[i].hePercent)
      .reduce((a, b) => a > b ? a : b);
  return {
    for (final i in candidates)
      i:
          atLowestO2.contains(i) &&
              _nearlyEqualPercent(gasMixes[i].hePercent, highestHeAtLowestO2)
          ? TankRole.bailout.name
          : gasMixes[i].o2Percent >= _decoMinO2Percent
          ? TankRole.deco.name
          : TankRole.stage.name,
  };
}
