import 'package:flutter/widgets.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/gas_calculators/domain/blending/blender_gas_role.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Decimals a blender's pressure is worth carrying, by unit.
///
/// A bar gauge resolves to a tenth, which is the precision issue #1100 asks
/// for ("207.6 bar"). A psi gauge does not, and "2900.8 psi" reads as noise
/// rather than precision.
int pressureDecimalsFor(PressureUnit unit) => unit == PressureUnit.bar ? 1 : 0;

/// One decimal, trailing ".0" trimmed.
///
/// Rounds before testing for a whole number: a blended mix lands on
/// 17.999999999 rather than 18, and an exact `== roundToDouble()` would print
/// that as "18.0" while an 18 typed by hand printed as "18".
String _trim(double v) {
  final rounded = (v * 10).round() / 10;
  return rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toStringAsFixed(1);
}

/// A gas label that keeps its decimals, e.g. "Tx 8.3/73.4".
///
/// [GasMix.name] rounds through roundedO2/roundedHe, which is right for a
/// logbook and wrong at a fill station: a blender working to a tenth of a
/// percent cannot read their own target off a label that says "Tx 8/73".
///
/// [trimixPrefix] drops the "Tx " for a column whose header already says the
/// numbers are O₂/He. A gas with a name of its own keeps it.
String formatPreciseMix(
  BuildContext context,
  GasMix m, {
  bool trimixPrefix = true,
}) {
  if (m.isAir) return context.l10n.gasCalculators_blender_air;
  if (m.he >= 99.95) return context.l10n.gasCalculators_blender_helium;
  if (m.o2 >= 99.95) return 'O₂';
  if (m.he > 0) {
    return '${trimixPrefix ? 'Tx ' : ''}${_trim(m.o2)}/${_trim(m.he)}';
  }
  return 'EAN${_trim(m.o2)}';
}

/// The mix a fill ends up with, as the answer to a calculation.
///
/// Unlike [formatPreciseMix] it says "Air" only for air. 21.8% O₂ passes for
/// air in a logbook, but here it is the figure to hold the analyzer against.
String formatFinishedMix(BuildContext context, GasMix m) =>
    m.isAir && _trim(m.o2) != _trim(21)
    ? 'EAN${_trim(m.o2)}'
    : formatPreciseMix(context, m);

/// The name to print for a fill gas. Same rules, kept as a separate entry
/// point so the call sites read as what they mean.
String formatPreciseGasName(BuildContext context, GasMix m) =>
    formatPreciseMix(context, m);

/// The label to print for a fill-gas role.
String blenderGasRoleLabel(BuildContext context, BlenderGasRole role) =>
    switch (role) {
      BlenderGasRole.o2 => context.l10n.gasCalculators_blender_o2,
      BlenderGasRole.he => context.l10n.gasCalculators_blender_helium,
      BlenderGasRole.topup => context.l10n.gasCalculators_blender_topup,
    };
