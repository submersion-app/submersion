part of 'parsed_tank_resolver.dart';

/// The gas-list position of the diluent on a CCR dive whose computer tagged
/// no gas as one (issue #1801), or null when there is nothing to infer.
///
/// Many parsers report a CCR dive but never set `DC_USAGE_DILUENT` on a gas
/// mix (Atomics Cobalt, Deep Six Excursion, Dive Rite NiTek Q, DiveSystem
/// iDive, Oceanic DSX and the Suunto D9 family; the Halcyon Symbios only does
/// once a diluent was edited during the dive, issue #6429). Without a
/// known diluent the bailout rule would take the diluent for a bailout. A rebreather dive starts on the loop,
/// so the gas logged on the dive's first sample is the diluent; a dive with
/// one gas has only its diluent. With several gases and no gas on the first
/// sample there is nothing to go on, and none is inferred.
///
/// A gas the computer tagged as something else (oxygen, sidemount) is never
/// made the diluent.
int? _inferredDiluentGasIndex(pigeon.ParsedDive parsed) {
  final gasMixes = parsed.gasMixes;
  if (parsed.diveMode != 'ccr' || gasMixes.isEmpty) return null;
  if (gasMixes.any((g) => g.usage == _diluentUsage)) return null;
  final index = _startingGasIndex(parsed) ?? (gasMixes.length == 1 ? 0 : null);
  if (index == null) return null;
  final usage = gasMixes[index].usage;
  return usage == null || usage == 0 ? index : null;
}

/// The gas-list position of the gas [parsed] was logged on from the dive's
/// start, or null when its samples name none there.
///
/// The samples are read in time order, ties in their original order, as
/// [breathedGasSequence] reads them. A parser that names a gas only at a
/// switch logs no gas (a null index) until the diver bails out, and its first
/// gas is then the bailout, not the gas the dive started on, so a sample with
/// no gas before the first named one means there is no starting gas. An index
/// that names no gas mix is a bad value, skipped as [breathedGasSequence]
/// skips it, so it neither names the starting gas nor stops the next one.
int? _startingGasIndex(pigeon.ParsedDive parsed) {
  final gasCount = parsed.gasMixes.length;
  final ordered =
      [for (var i = 0; i < parsed.samples.length; i++) (i, parsed.samples[i])]
        ..sort((a, b) {
          final byTime = a.$2.timeSeconds.compareTo(b.$2.timeSeconds);
          return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
        });
  for (final (_, s) in ordered) {
    final gasIndex = s.gasMixIndex;
    if (gasIndex == null) return null;
    if (gasIndex >= 0 && gasIndex < gasCount) return gasIndex;
  }
  return null;
}

/// `dc_usage_t` DC_USAGE_DILUENT.
const int _diluentUsage = 2;

/// [parsed]'s gas mixes with the gas at [inferred] tagged as the diluent, so
/// every reader downstream treats it as if the computer had tagged it. The
/// original list is returned as is when [inferred] is null and is never
/// changed: the bridge's objects are mutable and shared with the caller.
List<pigeon.GasMix> _gasMixesWithInferredDiluent(
  pigeon.ParsedDive parsed,
  int? inferred,
) {
  if (inferred == null) return parsed.gasMixes;
  return [
    for (var i = 0; i < parsed.gasMixes.length; i++)
      if (i == inferred)
        pigeon.GasMix(
          index: parsed.gasMixes[i].index,
          o2Percent: parsed.gasMixes[i].o2Percent,
          hePercent: parsed.gasMixes[i].hePercent,
          usage: _diluentUsage,
        )
      else
        parsed.gasMixes[i],
  ];
}

/// Whether [parsed] has a tank record the resolver can only place by its
/// pressure falling: no usage tag of its own and no link to a gas mix, as
/// Halcyon reports its bailout transmitters.
bool _hasPressureOnlyTransmitter(pigeon.ParsedDive parsed) => parsed.tanks.any(
  (t) =>
      (t.usage == null || t.usage == 0) &&
      (t.gasMixIndex < 0 || t.gasMixIndex >= parsed.gasMixes.length),
);

/// Whether the gas at a gas-list index is an unused open-circuit gas on
/// [parsed] (issue #3668): a rebreather dive, a gas with no usage tag, and
/// never breathed. Nothing is unused when the computer reported no per-sample
/// gas at all, since then "never breathed" cannot be told from "not logged",
/// nor when no gas is a diluent, tagged or inferred (issue #1801): a parser
/// that logs a gas only at a switch would make the diluent itself look unused.
/// [gasMixes] is [parsed]'s list with any inferred diluent tagged.
///
/// An inferred diluent ([diluentInferred]) does not count when the dive has a
/// transmitter placed only by its pressure falling: an unused bailout on one
/// cools on the loop and is credited the diluent, so its real gas looks
/// never breathed and would be dropped.
bool Function(int gasIndex) _unusedOcGasTest(
  pigeon.ParsedDive parsed,
  List<pigeon.GasMix> gasMixes, {
  required bool diluentInferred,
}) {
  final onTheLoop = parsed.diveMode == 'ccr' || parsed.diveMode == 'scr';
  if (!onTheLoop) return (_) => false;
  if (!gasMixes.any((g) => g.usage == 2)) return (_) => false;
  if (diluentInferred && _hasPressureOnlyTransmitter(parsed)) {
    return (_) => false;
  }
  final breathed = {for (final b in breathedGasSequence(parsed)) b.gasIndex};
  if (breathed.isEmpty) return (_) => false;
  return (i) => !_hasReportedUsage(gasMixes[i]) && !breathed.contains(i);
}
