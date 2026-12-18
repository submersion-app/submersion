import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/units.dart';

/// One of the four linked gas consumption fields, in the app's own terms:
/// RMV is volume per minute, SAC is pressure per minute.
enum GasRateField { rmvLiters, rmvCuft, sacBar, sacPsi }

/// A gas consumption rate in all four units at once.
class GasRates extends Equatable {
  final double rmvLitersPerMin;
  final double rmvCuftPerMin;
  final double sacBarPerMin;
  final double sacPsiPerMin;

  const GasRates({
    required this.rmvLitersPerMin,
    required this.rmvCuftPerMin,
    required this.sacBarPerMin,
    required this.sacPsiPerMin,
  });

  double valueOf(GasRateField field) => switch (field) {
    GasRateField.rmvLiters => rmvLitersPerMin,
    GasRateField.rmvCuft => rmvCuftPerMin,
    GasRateField.sacBar => sacBarPerMin,
    GasRateField.sacPsi => sacPsiPerMin,
  };

  @override
  List<Object?> get props => [
    rmvLitersPerMin,
    rmvCuftPerMin,
    sacBarPerMin,
    sacPsiPerMin,
  ];
}

/// All four rates from [value] typed in [field], joined through a cylinder
/// holding [litersPerBar] litres of gas per bar of pressure drop.
GasRates gasRatesFrom(
  GasRateField field,
  double value, {
  required double litersPerBar,
}) {
  // Each pair converts within itself directly; only crossing from one pair
  // to the other goes through the cylinder. A NaN [litersPerBar] (no usable
  // cylinder) therefore still converts L/min to cuft/min and bar to psi.
  final double litersPerMin;
  final double barPerMin;
  switch (field) {
    case GasRateField.rmvLiters || GasRateField.rmvCuft:
      litersPerMin = field == GasRateField.rmvLiters
          ? value
          : VolumeUnit.cubicFeet.convert(value, VolumeUnit.liters);
      barPerMin = litersPerMin / litersPerBar;
    case GasRateField.sacBar || GasRateField.sacPsi:
      barPerMin = field == GasRateField.sacBar
          ? value
          : PressureUnit.psi.convert(value, PressureUnit.bar);
      litersPerMin = barPerMin * litersPerBar;
  }
  return GasRates(
    rmvLitersPerMin: litersPerMin,
    rmvCuftPerMin: VolumeUnit.liters.convert(
      litersPerMin,
      VolumeUnit.cubicFeet,
    ),
    sacBarPerMin: barPerMin,
    sacPsiPerMin: PressureUnit.bar.convert(barPerMin, PressureUnit.psi),
  );
}
