import 'package:flutter/material.dart';

import 'package:submersion/core/icons/mdi_icons.dart';
import 'package:submersion/core/icons/submersion_icons.dart';

import 'package:submersion/features/unit_converter/domain/converter_category.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The chip label of [category]. The plain quantities reuse the Units
/// settings' names, so the converter and Settings call a quantity the same
/// thing in every language.
String converterCategoryLabel(
  BuildContext context,
  ConverterCategory category,
) {
  final l10n = context.l10n;
  return switch (category) {
    ConverterCategory.depth => l10n.settings_units_depth,
    ConverterCategory.pressure => l10n.settings_units_pressure,
    ConverterCategory.temperature => l10n.settings_units_temperature,
    ConverterCategory.weight => l10n.settings_units_weight,
    ConverterCategory.gasVolume => l10n.unitConverter_category_gasVolume,
    ConverterCategory.altitude => l10n.settings_units_altitude,
    ConverterCategory.distance => l10n.settings_units_distance,
    ConverterCategory.cylinder => l10n.unitConverter_category_cylinder,
    ConverterCategory.sacRmv => l10n.unitConverter_category_sacRmv,
  };
}

/// The metric and imperial unit of a plain [category] in words, as the Units
/// settings name them ("Meters (m)", "Feet (ft)"), for screen readers.
({String metric, String imperial}) converterUnitNames(
  BuildContext context,
  ConverterCategory category,
) {
  final l10n = context.l10n;
  return switch (category) {
    ConverterCategory.depth => (
      metric: l10n.settings_units_depth_meters,
      imperial: l10n.settings_units_depth_feet,
    ),
    ConverterCategory.pressure => (
      metric: l10n.settings_units_pressure_bar,
      imperial: l10n.settings_units_pressure_psi,
    ),
    ConverterCategory.temperature => (
      metric: l10n.settings_units_temperature_celsius,
      imperial: l10n.settings_units_temperature_fahrenheit,
    ),
    ConverterCategory.weight => (
      metric: l10n.settings_units_weight_kilograms,
      imperial: l10n.settings_units_weight_pounds,
    ),
    ConverterCategory.gasVolume => (
      metric: l10n.settings_units_volume_liters,
      imperial: l10n.settings_units_volume_cubicFeet,
    ),
    ConverterCategory.altitude => (
      metric: l10n.settings_units_altitude_meters,
      imperial: l10n.settings_units_altitude_feet,
    ),
    ConverterCategory.distance => (
      metric: l10n.settings_units_distance_kilometers,
      imperial: l10n.settings_units_distance_miles,
    ),
    ConverterCategory.cylinder || ConverterCategory.sacRmv =>
      throw ArgumentError('$category has no single unit pair'),
  };
}

/// The icon of [category]'s tile: a picture of the quantity, drawn from the
/// sets the rest of the app uses for it (the gauge of the instruments, the
/// back-gas cylinder of the tank roles).
IconData converterCategoryIcon(ConverterCategory category) =>
    switch (category) {
      ConverterCategory.depth => Icons.vertical_align_bottom,
      ConverterCategory.pressure => MdiIcons.gauge,
      ConverterCategory.temperature => Icons.thermostat,
      ConverterCategory.weight => MdiIcons.weight,
      ConverterCategory.gasVolume => Icons.bubble_chart,
      ConverterCategory.altitude => Icons.terrain,
      ConverterCategory.distance => Icons.straighten,
      ConverterCategory.cylinder => SubmersionIcons.tankBackGas,
      ConverterCategory.sacRmv => Icons.air,
    };
