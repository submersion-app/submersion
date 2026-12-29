import 'package:flutter/material.dart';

import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/presentation/formatters/visibility_display.dart';
import 'package:submersion/features/dive_log/presentation/widgets/visibility_input/visibility_entry.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/enum_picker_row.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';

/// The dive edit form's visibility input (issue #3226): a band pick or a
/// precise number, with a Range | Precise switch under it. The page owns
/// the values and decides what a save writes ([resolveVisibilityEntry]); the
/// state here only notes a tap on Precise, to open the field for typing.
class VisibilityInput extends StatefulWidget {
  const VisibilityInput({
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
    this.scaleLine,
  });

  final VisibilityInputMode mode;
  final ValueChanged<VisibilityInputMode> onModeChanged;
  final TextEditingController controller;
  final String depthSymbol;
  final String? Function(String?)? inputValidator;
  final ValueChanged<String> onPreciseChanged;
  final VisibilityBand? band;
  final ValueChanged<VisibilityBand?> onBandChanged;

  /// What is held that the input cannot say itself: a picked band's range,
  /// the band a distance falls in, or, in Range with no band, a value no band
  /// stands for. Shown under the input, or as the row's value for the last.
  final String? caption;

  /// The visibility scale the bands and captions read on, and where it
  /// comes from (issue #5543), e.g. "Tropical scale (from trip)". Null shows
  /// nothing.
  final String? scaleLine;

  @override
  State<VisibilityInput> createState() => _VisibilityInputState();
}

class _VisibilityInputState extends State<VisibilityInput> {
  /// The mode the diver last tapped, until the frame that shows it is
  /// drawn. A blank Precise row mounted in that frame opens with the cursor
  /// in its field, so the diver sees where to type (issue #5936). One with
  /// a distance already shows where it is and rests, as it did before
  /// (issue #4527), and so does a form that merely opens in Precise.
  VisibilityInputMode? _tapped;

  void _pick(VisibilityInputMode mode) {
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
    final label = l10n.diveLog_edit_label_visibility;
    // A caption with no band picked is a value no band stands for (a distance
    // or an imported range): the Range row shows it as its value, where
    // "Not set" would misread.
    final unlisted =
        widget.mode == VisibilityInputMode.range && widget.band == null
        ? widget.caption
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Each input keyed as its own row: unkeyed they would share one
        // row's state, and Precise, left open for typing, came back open
        // after a look at Range (issue #4527).
        switch (widget.mode) {
          VisibilityInputMode.precise => FormRow.text(
            key: const ValueKey('visibilityInput_precise'),
            openOnMount:
                _tapped == VisibilityInputMode.precise &&
                widget.controller.text.isEmpty,
            label: label,
            controller: widget.controller,
            suffixText: widget.depthSymbol,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            // No input filter: stripping '-' would turn "-5", which saves as
            // unknown, into 5 m. Unreadable text would otherwise save as
            // "unknown" too and erase a measured visibility (#1900).
            inputValidator: widget.inputValidator,
            onChanged: widget.onPreciseChanged,
          ),
          VisibilityInputMode.range => EnumPickerRow<VisibilityBand>(
            key: const ValueKey('visibilityInput_range'),
            label: label,
            value: widget.band,
            unlistedValue: unlisted,
            values: VisibilityBand.values,
            displayName: (band) => visibilityBandName(band, l10n),
            // Read when the pick is made, not when the sheet opened: the
            // owner may have rebuilt this input under it meanwhile.
            onChanged: (band) => widget.onBandChanged(band),
          ),
        },
        Padding(
          padding: const EdgeInsets.fromLTRB(
            _captionInset,
            0,
            _captionInset,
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
              SegmentedButton<VisibilityInputMode>(
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: VisibilityInputMode.range,
                    label: Text(l10n.diveLog_edit_visibility_modeRange),
                  ),
                  ButtonSegment(
                    value: VisibilityInputMode.precise,
                    label: Text(l10n.diveLog_edit_visibility_modePrecise),
                  ),
                ],
                selected: {widget.mode},
                onSelectionChanged: (s) => _pick(s.first),
              ),
            ],
          ),
        ),
        if (widget.scaleLine case final line?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              _captionInset,
              0,
              _captionInset,
              Spacing.s8,
            ),
            child: Text(
              line,
              key: const ValueKey('visibilityInput_scaleLine'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// The caption row's side inset, matching the form row's label: off the
/// spacing scale because `FormRow` places its label 14 in.
const double _captionInset = 14;
