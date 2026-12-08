import 'package:flutter/material.dart';

import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/formatters/swell_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';

/// The swell input (issue #5197): a band pick or a precise height, with a
/// Range | Precise switch under it. Stateless; its owner holds the values.
/// Built like the visibility input, with the fixed swell bands as chips.
class SwellInput extends StatelessWidget {
  const SwellInput({
    super.key,
    required this.mode,
    required this.onModeChanged,
    required this.controller,
    required this.depthSymbol,
    required this.inputValidator,
    required this.onPreciseChanged,
    required this.band,
    required this.onBandChanged,
    required this.caption,
    this.alwaysEditing = false,
  });

  final SwellInputMode mode;
  final ValueChanged<SwellInputMode> onModeChanged;
  final TextEditingController controller;
  final String depthSymbol;
  final String? Function(String?)? inputValidator;
  final ValueChanged<String> onPreciseChanged;
  final SwellBand? band;
  final ValueChanged<SwellBand?> onBandChanged;
  final String? caption;

  /// Bulk edit keeps its fields open for typing.
  final bool alwaysEditing;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = l10n.diveLog_edit_label_swellHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Each input keyed as its own row, so Precise does not come back
        // open after a look at Range (as visibility's, issue #4527).
        switch (mode) {
          SwellInputMode.precise => FormRow.text(
            key: const ValueKey('swellInput_precise'),
            label: label,
            controller: controller,
            suffixText: depthSymbol,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            alwaysEditing: alwaysEditing,
            inputValidator: inputValidator,
            onChanged: onPreciseChanged,
          ),
          SwellInputMode.range => FormRow.custom(
            key: const ValueKey('swellInput_range'),
            label: label,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: Spacing.s6,
              runSpacing: Spacing.s6,
              children: [
                for (final b in SwellBand.values)
                  ChoiceChip(
                    label: Text(swellBandName(b, l10n)),
                    selected: band == b,
                    onSelected: (selected) =>
                        onBandChanged(selected ? b : null),
                  ),
              ],
            ),
          ),
        },
        Padding(
          padding: const EdgeInsets.fromLTRB(
            FormStyle.rowInset,
            0,
            FormStyle.rowInset,
            Spacing.s8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  caption ?? '',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              SegmentedButton<SwellInputMode>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: SwellInputMode.range,
                    label: Text(l10n.diveLog_edit_visibility_modeRange),
                  ),
                  ButtonSegment(
                    value: SwellInputMode.precise,
                    label: Text(l10n.diveLog_edit_visibility_modePrecise),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (s) => onModeChanged(s.first),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
