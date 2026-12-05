part of 'parsed_tank_resolver.dart';

/// The gas-list position of the diluent on a CCR dive whose computer tagged
/// no gas as one (issue #1801), or null when there is nothing to infer.
///
/// Many parsers report a CCR dive but never set `DC_USAGE_DILUENT` on a gas
/// mix (Atomics Cobalt, Deep Six Excursion, Dive Rite NiTek Q, DiveSystem
/// iDive, Halcyon Symbios, Oceanic DSX and the Suunto D9 family). Without a
/// known diluent the bailout ranking would take the diluent, usually the
/// leanest gas, for the bottom bailout. A rebreather dive starts on the loop,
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
  final sequence = breathedGasSequence(parsed);
  final int index;
  if (sequence.isNotEmpty && _isStartingGas(sequence.first, parsed.samples)) {
    index = sequence.first.gasIndex;
  } else if (gasMixes.length == 1) {
    index = 0;
  } else {
    return null;
  }
  final usage = gasMixes[index].usage;
  return usage == null || usage == 0 ? index : null;
}

/// Whether [first], the first gas the samples name, was logged on the dive's
/// first sample. A parser that names a gas only at a switch logs no gas until
/// the diver bails out, and its first gas is then the bailout, not the gas
/// the dive started on.
bool _isStartingGas(BreathedGas first, List<pigeon.ProfileSample> samples) {
  final start = samples
      .map((s) => s.timeSeconds)
      .reduce((a, b) => a < b ? a : b);
  return first.timeSeconds == start;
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
