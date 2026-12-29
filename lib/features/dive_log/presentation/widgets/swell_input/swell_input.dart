import 'package:flutter/material.dart';

import 'package:submersion/core/domain/swell/swell_band.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/formatters/swell_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/swell_input/swell_entry.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';

/// The swell input (issue #5197): a band pick or a precise height, with a
/// Range | Precise switch under it. Its owner holds the values; the state
/// here only notes a tap on Precise, to open the height field for typing.
/// Built like the visibility input, with the fixed swell bands to pick from.
class SwellInput extends StatefulWidget {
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

  /// What is held that the input cannot say itself: a picked band's range,
  /// the band a height falls in, or, in Range with no band, a value no band
  /// stands for. Shown under the input, or as the row's value for the last.
  final String? caption;

  /// Bulk edit keeps its fields open for typing.
  final bool alwaysEditing;

  @override
  State<SwellInput> createState() => _SwellInputState();
}

class _SwellInputState extends State<SwellInput> {
  /// The mode the diver last tapped, until the frame that shows it is
  /// drawn. A blank Precise row mounted in that frame opens with the cursor
  /// in its field, so the diver sees where to type (issue #5936). One with
  /// a height already shows where it is and rests, as it did before
  /// (issue #4527), and so does a form that merely opens in Precise.
  SwellInputMode? _tapped;

  void _pick(SwellInputMode mode) {
    _tapped = mode;
    // A frame is asked for too: an owner that refuses the tap rebuilds
    // nothing, and the tap must not wait to open a later Precise row.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _tapped = null)
      ..ensureVisualUpdate();
    widget.onModeChanged(mode);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final label = l10n.diveLog_edit_label_swellHeight;
    // A caption with no band picked is a value no band stands for (a height
    // or an imported range): the Range row shows it as its value, where
    // "Not set" would misread.
    final unlisted = widget.mode == SwellInputMode.range && widget.band == null
        ? widget.caption
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Each input keyed as its own row, so Precise does not come back
        // open after a look at Range (as visibility's, issue #4527).
        switch (widget.mode) {
          SwellInputMode.precise => FormRow.text(
            key: const ValueKey('swellInput_precise'),
            openOnMount:
                _tapped == SwellInputMode.precise &&
                widget.controller.text.isEmpty,
            label: label,
            controller: widget.controller,
            suffixText: widget.depthSymbol,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            alwaysEditing: widget.alwaysEditing,
            inputValidator: widget.inputValidator,
            onChanged: widget.onPreciseChanged,
          ),
          SwellInputMode.range => EnumPickerRow<SwellBand>(
            key: const ValueKey('swellInput_range'),
            label: label,
            value: widget.band,
            unlistedValue: unlisted,
            values: SwellBand.values,
            displayName: (band) => swellBandName(band, l10n),
            // Read when the pick is made, not when the sheet opened: the
            // owner may have rebuilt this input under it meanwhile.
            onChanged: (band) => widget.onBandChanged(band),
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
                  unlisted == null ? widget.caption ?? '' : '',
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
                selected: {widget.mode},
                onSelectionChanged: (s) => _pick(s.first),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
