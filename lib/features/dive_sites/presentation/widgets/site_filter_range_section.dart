import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// One min/max pair of the site filter sheet: a title over two number
/// fields joined by "to", each suffixed with [suffix] (the diver's unit).
///
/// The section is keyed `'$keyPrefix-section'` and its fields
/// `'$keyPrefix-min'` / `'$keyPrefix-max'`. [allowNegative] lets a bound go
/// below zero (an altitude below sea level, #5783).
class SiteFilterRangeSection extends StatelessWidget {
  const SiteFilterRangeSection({
    super.key,
    required this.keyPrefix,
    required this.title,
    required this.suffix,
    required this.min,
    required this.max,
    required this.onMin,
    required this.onMax,
    this.allowNegative = false,
  });

  final String keyPrefix;
  final String title;
  final String suffix;
  final TextEditingController min;
  final TextEditingController max;
  final ValueChanged<NumberRead> onMin;
  final ValueChanged<NumberRead> onMax;
  final bool allowNegative;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      suffixText: suffix,
      border: const OutlineInputBorder(),
    );
    return Column(
      key: ValueKey('$keyPrefix-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: NumberField(
                key: ValueKey('$keyPrefix-min'),
                controller: min,
                allowNegative: allowNegative,
                decoration: deco(l10n.diveSites_filter_depth_min_label),
                onChanged: onMin,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(l10n.diveSites_filter_depth_separator),
            ),
            Expanded(
              child: NumberField(
                key: ValueKey('$keyPrefix-max'),
                controller: max,
                allowNegative: allowNegative,
                decoration: deco(l10n.diveSites_filter_depth_max_label),
                onChanged: onMax,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
