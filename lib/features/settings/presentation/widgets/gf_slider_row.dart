import 'package:flutter/material.dart';

import 'package:submersion/shared/haptics/app_haptics.dart';

/// One gradient factor on a slider, its value beside it.
class GfSliderRow extends StatelessWidget {
  const GfSliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  /// The range every gradient factor picker in the settings offers.
  static const int min = 15;
  static const int max = 100;

  // Room for the longest label and for a three digit value.
  static const double _labelWidth = 60;
  static const double _valueWidth = 36;

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(
          width: _labelWidth,
          child: Text(label, style: textTheme.bodyMedium),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            label: '$value',
            onChanged: AppHaptics.of(context).slider(
              (value) => onChanged(value.round()),
              min: min.toDouble(),
              max: max.toDouble(),
              stepped: true,
            ),
          ),
        ),
        SizedBox(
          width: _valueWidth,
          child: Text(
            '$value',
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }
}
