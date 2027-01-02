import 'package:flutter/material.dart';

import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/domain/services/cell_linearity.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// What a diver entered for a reading: the text as typed, the number it reads
/// as (null when an optional step is left blank) and the note.
typedef ReadingEntry = ({String text, double? value, String? note});

/// Number entry for a `value` item or a `cellLinearity` one.
///
/// A linearity item additionally shows the cell's air reading above the
/// field and a live expected-mV and linearity readout below it, recomputed
/// on each keystroke so the diver sees the result before committing to it.
///
/// Owns its controllers and disposes them in its own [State.dispose] (see
/// the checklist item dialog for why).
class ValueEntryDialog extends StatefulWidget {
  final PreDiveSessionItem item;

  /// The source item's air reading, for a cell linearity item. Null for a
  /// plain value item, and for a linearity item whose air reading has not
  /// been taken yet.
  final double? sourceValue;

  /// What to start from instead of the item's stored reading and note: the
  /// text a diver came back to fix.
  final String? initialText;
  final String? initialNote;

  const ValueEntryDialog({
    super.key,
    required this.item,
    this.sourceValue,
    this.initialText,
    this.initialNote,
  });

  @override
  State<ValueEntryDialog> createState() => _ValueEntryDialogState();
}

class _ValueEntryDialogState extends State<ValueEntryDialog> {
  late final TextEditingController _valueController;
  final _valueFormKey = GlobalKey<FormState>();
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    final value = widget.item.valueNumber;
    _valueController = TextEditingController(
      text:
          widget.initialText ??
          (value == null ? '' : formatDecimalForInput(value)),
    );
    _noteController = TextEditingController(
      text: widget.initialNote ?? widget.item.note,
    );
  }

  @override
  void dispose() {
    _valueController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// The live readout, recomputed on every keystroke from the text in the
  /// field rather than from the stored value, so the diver sees the answer
  /// before committing to it. Null when there is nothing to compute.
  String? _readout(BuildContext context) {
    if (!widget.item.isCellLinearity) return null;
    final typed = switch (readNumber(_valueController.text)) {
      NumberValue(:final value) => value,
      // Nothing to compute yet; an unreadable value shows its own error.
      NumberBlank() || NumberInvalid() => null,
    };
    final expected = CellLinearity.expectedO2Millivolts(widget.sourceValue);
    final percent = CellLinearity.percent(
      airMillivolts: widget.sourceValue,
      o2Millivolts: typed,
    );
    if (expected == null || percent == null) return null;
    return context.l10n.preDive_runner_linearityReadout(
      formatFixedForDisplay(expected, 1),
      percent.round().toString(),
    );
  }

  /// A required reading must be a reading: saved blank, it used to tick the
  /// step with nothing recorded. A diver who cannot take it flags the step.
  /// A step whose template makes the value optional may stay blank (#6271).
  String? _validate(String? text) {
    if (widget.item.requiresValue && readNumber(text ?? '') is NumberBlank) {
      return context.l10n.preDive_runner_valueRequired;
    }
    return numberValidator(context)(text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final isLinearity = widget.item.isCellLinearity;
    final readout = _readout(context);
    return AlertDialog(
      // A long label at a large text size must not push OK off the screen.
      scrollable: true,
      title: Text(widget.item.valueLabel ?? widget.item.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isLinearity)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                widget.sourceValue == null
                    ? '${l10n.preDive_runner_cellInAir}: '
                          '${l10n.preDive_runner_cellInAirMissing}'
                    : '${l10n.preDive_runner_cellInAir}: '
                              '${formatDecimalForDisplay(widget.sourceValue!)} '
                              '${widget.item.valueUnit ?? ''}'
                          .trim(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Form(
            key: _valueFormKey,
            child: TextFormField(
              controller: _valueController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _validate,
              onChanged: isLinearity ? (_) => setState(() {}) : null,
              decoration: InputDecoration(
                labelText: isLinearity
                    ? l10n.preDive_runner_enterO2Value
                    : l10n.preDive_runner_enterValue,
                suffixText: widget.item.valueUnit,
                helperText: widget.item.requiresValue
                    ? null
                    : l10n.preDive_runner_valueOptional,
              ),
            ),
          ),
          if (readout != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(readout, style: theme.textTheme.bodyMedium),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _noteController,
            decoration: InputDecoration(labelText: l10n.preDive_runner_addNote),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () {
            // An unreadable value used to record the item with no value.
            if (!_valueFormKey.currentState!.validate()) return;
            Navigator.of(context).pop((
              text: _valueController.text,
              value: switch (readNumber(_valueController.text)) {
                NumberValue(:final value) => value,
                // Blank records no value. Unreadable text never gets here:
                // it was refused above.
                NumberBlank() || NumberInvalid() => null,
              },
              note: _noteController.text.trim(),
            ));
          },
          child: Text(l10n.common_action_ok),
        ),
      ],
    );
  }
}
