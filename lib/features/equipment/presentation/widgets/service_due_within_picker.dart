import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/query/service_due_within_query.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// The window of the filter sheet's "Due within" choice (issue #1713):
/// preset chips, a whole-number field for any other value, and a line
/// saying what the list will hold.
///
/// [days] is the window in force. A preset or a valid typed value calls
/// [onChanged]. An invalid entry shows an error under the field and restores
/// the window the diver had when they started typing: typed one key at a
/// time, "4000" passes through a valid 400 on the way, which must not stick.
/// Leaving the field with invalid text puts that window's number back.
class ServiceDueWithinPicker extends StatefulWidget {
  final int days;
  final ValueChanged<int> onChanged;

  const ServiceDueWithinPicker({
    super.key,
    required this.days,
    required this.onChanged,
  });

  @override
  State<ServiceDueWithinPicker> createState() => _ServiceDueWithinPickerState();
}

class _ServiceDueWithinPickerState extends State<ServiceDueWithinPicker> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.days}',
  );
  final FocusNode _focus = FocusNode();
  bool _invalid = false;

  /// The window when the current edit began.
  late int _beforeEdit = widget.days;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _focusChanged() {
    if (_focus.hasFocus) {
      _beforeEdit = widget.days;
    } else if (_invalid) {
      setState(() {
        _controller.text = '${widget.days}';
        _invalid = false;
      });
    }
  }

  void _choosePreset(int days) {
    setState(() {
      _controller.text = '$days';
      _invalid = false;
    });
    _beforeEdit = days;
    widget.onChanged(days);
  }

  void _typed(String text) {
    // A whole, non-negative number of days; blank, unreadable or
    // fractional text is invalid, and so is anything out of range.
    final days = switch (readNumber(
      text,
      integer: true,
      allowNegative: false,
    )) {
      NumberValue(:final value) => value.toInt(),
      NumberBlank() || NumberInvalid() => null,
    };
    final valid =
        days != null &&
        days >= kServiceDueWithinMinDays &&
        days <= kServiceDueWithinMaxDays;
    setState(() => _invalid = !valid);
    widget.onChanged(valid ? days : _beforeEdit);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.equipment_filter_serviceDueWithin_title,
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: Spacing.s8),
        Wrap(
          spacing: Spacing.s8,
          runSpacing: Spacing.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final preset in kServiceDueWithinPresets)
              ChoiceChip(
                key: ValueKey(
                  'equipment_filter_serviceDueWithin_preset_$preset',
                ),
                label: Text(
                  l10n.equipment_filter_serviceDueWithin_presetDays(preset),
                ),
                selected: widget.days == preset,
                onSelected: (_) => _choosePreset(preset),
              ),
            SizedBox(
              width: _fieldWidth,
              child: TextField(
                key: const ValueKey('equipment_filter_serviceDueWithin_field'),
                controller: _controller,
                focusNode: _focus,
                keyboardType: TextInputType.number,
                inputFormatters: numberInputFormatters(),
                decoration: InputDecoration(
                  labelText: l10n.equipment_filter_serviceDueWithin_fieldLabel,
                  isDense: true,
                ),
                onChanged: _typed,
              ),
            ),
          ],
        ),
        if (_invalid)
          Padding(
            padding: const EdgeInsets.only(top: Spacing.s4),
            // A live region, so a screen reader announces it: the field
            // quietly keeps the earlier window.
            child: Semantics(
              liveRegion: true,
              child: Text(
                l10n.equipment_filter_serviceDueWithin_error(
                  kServiceDueWithinMinDays,
                  kServiceDueWithinMaxDays,
                ),
                style: textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ),
        const SizedBox(height: Spacing.s8),
        Text(
          l10n.equipment_filter_serviceDueWithin_hint(widget.days),
          style: textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Wide enough for four digits and the field's label, so 3650 fits without
/// the field growing with the text.
const double _fieldWidth = 96;
