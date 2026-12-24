import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/enum_multi_picker_row.dart';

/// The picker row of a dive's weather conditions (issue #5578): fog, haze,
/// storm, thunderstorm, any combination or none. It rests and opens like the
/// rows around it (issue #6069). Each toggle in its sheet reports the whole
/// new set at once.
class WeatherConditionsRow extends StatelessWidget {
  const WeatherConditionsRow({
    super.key,
    required this.label,
    required this.value,
    required this.currentValue,
    required this.onChanged,
  });

  final String label;
  final Set<WeatherCondition> value;

  /// Reads the conditions held now, which a weather fetch can have changed
  /// since [value] was built. A toggle builds on these.
  final ValueGetter<Set<WeatherCondition>> currentValue;
  final ValueChanged<Set<WeatherCondition>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return EnumMultiPickerRow<WeatherCondition>(
      label: label,
      // In the enum's order, whichever order they were ticked in.
      value: WeatherCondition.values.where(value.contains).toList(),
      currentValue: () => currentValue().toList(),
      values: WeatherCondition.values,
      displayName: (condition) => condition.localizedName(l10n),
      onChanged: (conditions) => onChanged(conditions.toSet()),
    );
  }
}
