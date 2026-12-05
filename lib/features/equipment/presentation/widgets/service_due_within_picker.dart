import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/query/service_due_within_query.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The window of the filter sheet's "Due within" choice (issue #1713):
/// preset chips, a whole-number field for any other value, and a line
/// saying what the list will hold.
///
/// [days] is the last valid window. A preset or a valid typed value calls
/// [onChanged]; an invalid entry shows an error under the field and leaves
/// [days] as it was, so Apply never writes a window outside the range.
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
  bool _invalid = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _choosePreset(int days) {
    setState(() {
      _controller.text = '$days';
      _invalid = false;
    });
    widget.onChanged(days);
  }

  void _typed(String text) {
    final days = int.tryParse(text);
    final valid =
        days != null &&
        days >= kServiceDueWithinMinDays &&
        days <= kServiceDueWithinMaxDays;
    setState(() => _invalid = !valid);
    if (valid) widget.onChanged(days);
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
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
            child: Text(
              l10n.equipment_filter_serviceDueWithin_error,
              style: textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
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
