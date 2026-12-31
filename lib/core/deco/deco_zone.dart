import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';

/// The oxygen, CO2 and water vapour a tissue holds beside its inert gas:
/// Baker's 102 mmHg, in bar.
const double decoZoneOtherGasesBar = 102 / 760 * 1.01325;

/// The depth where the most loaded of [inertTensionsBar] (helium plus
/// nitrogen) is exactly at ambient pressure (issue #5275). Shallower than it
/// that tissue is supersaturated. Negative while it is above the surface.
double decoZoneMetersFor(
  Iterable<double> inertTensionsBar,
  DiveEnvironment environment,
) {
  final leading = inertTensionsBar.reduce((a, b) => a > b ? a : b);
  return environment.depthAtPressure(leading + decoZoneOtherGasesBar);
}

/// [decoZoneMetersFor] over [compartments].
double decoZoneMeters(
  Iterable<TissueCompartment> compartments,
  DiveEnvironment environment,
) => decoZoneMetersFor(compartments.map((c) => c.totalInertGas), environment);
