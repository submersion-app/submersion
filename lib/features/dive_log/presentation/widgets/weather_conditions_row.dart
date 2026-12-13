import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';

/// A form row of four toggle chips for a dive's weather conditions (issue
/// #5578): fog, haze, storm, thunderstorm, any combination or none. Laid out
/// like the swell band chips, wrapping under the label on a narrow screen.
/// Each toggle reports the whole new set at once.
class WeatherConditionsRow extends StatelessWidget {
  const WeatherConditionsRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final Set<WeatherCondition> value;
  final ValueChanged<Set<WeatherCondition>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FormRow.custom(
      label: label,
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: Spacing.s6,
        runSpacing: Spacing.s6,
        children: [
          for (final condition in WeatherCondition.values)
            FilterChip(
              label: Text(condition.localizedName(l10n)),
              selected: value.contains(condition),
              onSelected: (selected) => onChanged(
                selected
                    ? {...value, condition}
                    : ({...value}..remove(condition)),
              ),
            ),
        ],
      ),
    );
  }
}
