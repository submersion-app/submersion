import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/utils/unit_formatter_settings.dart';
import 'package:submersion/core/utils/visibility_number.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/insights/presentation/formatters/tank_configuration_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';

/// One active-filter chip: its label and how to clear just that axis.
class ActiveFilterChip {
  final String label;
  final DiveFilterState Function(DiveFilterState) clear;
  const ActiveFilterChip(this.label, this.clear);
}

/// Pure labelling for the dive list's active-filter bar, covering the axes
/// the bar did not show before Explore, so a handoff never lands on a list
/// whose filter is invisible. Name lookups are injected because they come
/// from providers.
List<ActiveFilterChip> activeFilterChipLabels(
  DiveFilterState f,
  AppLocalizations l10n,
  UnitFormatterSettings settings, {
  required String? Function(String id) siteName,
  required String? Function(String id) speciesName,
  required String? Function(String id) computerName,
}) {
  final units = UnitFormatter(settings);
  final chips = <ActiveFilterChip>[];
  String temp(double c) => units.convertTemperature(c).round().toString();

  // Altitude (#5783) names itself: a bare ">800m" would read as a depth.
  String altitude(double m) => units.formatAltitudeNumber(m);
  final minAlt = f.minAltitude, maxAlt = f.maxAltitude;
  if (minAlt != null && maxAlt != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_altitudeRange(
          altitude(minAlt),
          altitude(maxAlt),
          units.altitudeSymbol,
        ),
        (x) => x.copyWith(clearMinAltitude: true, clearMaxAltitude: true),
      ),
    );
  } else if (minAlt != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_altitudeMin(
          altitude(minAlt),
          units.altitudeSymbol,
        ),
        (x) => x.copyWith(clearMinAltitude: true),
      ),
    );
  } else if (maxAlt != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_altitudeMax(
          altitude(maxAlt),
          units.altitudeSymbol,
        ),
        (x) => x.copyWith(clearMaxAltitude: true),
      ),
    );
  }
  if (f.minWaterTemp != null && f.maxWaterTemp != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_waterTempRange(
          temp(f.minWaterTemp!),
          temp(f.maxWaterTemp!),
          units.temperatureSymbol,
        ),
        (x) => x.copyWith(clearMinWaterTemp: true, clearMaxWaterTemp: true),
      ),
    );
  } else if (f.minWaterTemp != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_waterTempMin(
          temp(f.minWaterTemp!),
          units.temperatureSymbol,
        ),
        (x) => x.copyWith(clearMinWaterTemp: true),
      ),
    );
  } else if (f.maxWaterTemp != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_waterTempMax(
          temp(f.maxWaterTemp!),
          units.temperatureSymbol,
        ),
        (x) => x.copyWith(clearMaxWaterTemp: true),
      ),
    );
  }
  if (f.minVisibility != null && f.maxVisibility != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_visibilityRange(
          units.visibilityNumber(f.minVisibility!),
          units.visibilityNumber(f.maxVisibility!),
          units.depthSymbol,
        ),
        (x) => x.copyWith(clearMinVisibility: true, clearMaxVisibility: true),
      ),
    );
  } else if (f.minVisibility != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_visibilityMin(
          units.visibilityNumber(f.minVisibility!),
          units.depthSymbol,
        ),
        (x) => x.copyWith(clearMinVisibility: true),
      ),
    );
  } else if (f.maxVisibility != null) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_visibilityMax(
          units.visibilityNumber(f.maxVisibility!),
          units.depthSymbol,
        ),
        (x) => x.copyWith(clearMaxVisibility: true),
      ),
    );
  }
  final waterChoices = f.waterTypes.length + (f.noWaterType == true ? 1 : 0);
  if (waterChoices > 0) {
    chips.add(
      ActiveFilterChip(
        waterChoices > 1
            ? l10n.diveLog_filterChip_waterTypeCount(waterChoices)
            : f.noWaterType == true
            ? l10n.diveLog_filterChip_noWaterType
            : f.waterTypes.single.localizedName(l10n),
        (x) => x.copyWith(clearWaterTypes: true, clearNoWaterType: true),
      ),
    );
  }
  if (f.tankConfigurations.isNotEmpty) {
    chips.add(
      ActiveFilterChip(
        f.tankConfigurations.length > 1
            ? l10n.diveLog_filterChip_tankConfigCount(
                f.tankConfigurations.length,
              )
            : tankBaseConfigurationLabel(l10n, f.tankConfigurations.single),
        (x) => x.copyWith(clearTankConfigurations: true),
      ),
    );
  }
  if (f.tankExtras.isNotEmpty) {
    chips.add(
      ActiveFilterChip(
        f.tankExtras.length > 1
            ? l10n.diveLog_filterChip_tankExtrasCount(f.tankExtras.length)
            : tankConfigurationExtraLabel(l10n, f.tankExtras.single),
        (x) => x.copyWith(clearTankExtras: true),
      ),
    );
  }
  if (f.speciesIds.isNotEmpty) {
    chips.add(
      ActiveFilterChip(
        f.speciesIds.length == 1
            ? (speciesName(f.speciesIds.single) ??
                  l10n.diveLog_filterChip_speciesCount(1))
            : l10n.diveLog_filterChip_speciesCount(f.speciesIds.length),
        (x) => x.copyWith(clearSpeciesIds: true),
      ),
    );
  }
  if (f.siteIds.isNotEmpty) {
    chips.add(
      ActiveFilterChip(
        f.siteIds.length == 1
            ? (siteName(f.siteIds.single) ??
                  l10n.diveLog_filterChip_siteCount(1))
            : l10n.diveLog_filterChip_siteCount(f.siteIds.length),
        (x) => x.copyWith(clearSiteIds: true),
      ),
    );
  }
  if (f.computerId != null) {
    chips.add(
      ActiveFilterChip(
        computerName(f.computerId!) ?? l10n.diveLog_filter_sectionDiveComputer,
        (x) => x.copyWith(clearComputerId: true),
      ),
    );
  }
  if (f.weekdays.isNotEmpty) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_weekdayCount(f.weekdays.length),
        (x) => x.copyWith(clearWeekdays: true),
      ),
    );
  }
  if (f.decoOnly != null) {
    chips.add(
      ActiveFilterChip(
        f.decoOnly! ? l10n.explore_chip_deco : l10n.explore_chip_noDeco,
        (x) => x.copyWith(clearDecoOnly: true),
      ),
    );
  }
  if (f.minRating != null) {
    chips.add(
      ActiveFilterChip(
        l10n.explore_chip_rating(l10n.explore_op_gte, '${f.minRating}'),
        (x) => x.copyWith(clearMinRating: true),
      ),
    );
  }
  if (f.minBottomTimeMinutes != null || f.maxBottomTimeMinutes != null) {
    final lo = f.minBottomTimeMinutes;
    final hi = f.maxBottomTimeMinutes;
    final label = lo != null && hi != null
        ? l10n.explore_chip_between(
            l10n.explore_field_bottomTime,
            '$lo',
            l10n.explore_value_minutes(hi),
          )
        : l10n.explore_chip_numeric(
            l10n.explore_field_bottomTime,
            lo != null ? l10n.explore_op_gte : l10n.explore_op_lte,
            l10n.explore_value_minutes((lo ?? hi)!),
          );
    chips.add(
      ActiveFilterChip(
        label,
        (x) => x.copyWith(
          clearMinBottomTimeMinutes: true,
          clearMaxBottomTimeMinutes: true,
        ),
      ),
    );
  }
  if (f.gasClass case final gas?) {
    chips.add(
      ActiveFilterChip(switch (gas) {
        DiveGasClass.air => l10n.insights_focus_gas_air,
        DiveGasClass.nitrox => l10n.insights_focus_gas_nitrox,
        DiveGasClass.trimix => l10n.insights_focus_gas_trimix,
      }, (x) => x.copyWith(clearGasClass: true)),
    );
  }
  if (f.customFieldKey != null && f.customFieldKey!.isNotEmpty) {
    final value = f.customFieldValue;
    chips.add(
      ActiveFilterChip(
        value == null || value.isEmpty
            ? f.customFieldKey!
            : '${f.customFieldKey}: $value',
        (x) =>
            x.copyWith(clearCustomFieldKey: true, clearCustomFieldValue: true),
      ),
    );
  }
  if (f.equipmentAttrConditions.isNotEmpty) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filterChip_equipmentCount(
          f.equipmentAttrConditions.length,
        ),
        (x) => x.copyWith(clearEquipmentAttrConditions: true),
      ),
    );
  }
  if (f.excludedFromStatsOnly == true) {
    chips.add(
      ActiveFilterChip(
        l10n.diveLog_filter_excludedOnly,
        (x) => x.copyWith(clearExcludedFromStatsOnly: true),
      ),
    );
  }
  return chips;
}
