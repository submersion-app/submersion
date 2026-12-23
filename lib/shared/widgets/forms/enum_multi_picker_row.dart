import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/forms/blank_row_placeholder.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';

/// The multi-select twin of `EnumPickerRow`: a [FormRow.picker] showing the
/// selected values joined by ", ", opening a modal bottom sheet of
/// checkboxes. Each toggle reports the new selection at once, in [values]
/// order, as the dive-type checklist does; an empty selection is allowed.
class EnumMultiPickerRow<T> extends StatefulWidget {
  const EnumMultiPickerRow({
    super.key,
    required this.label,
    required this.value,
    required this.values,
    required this.displayName,
    required this.onChanged,
    this.placeholder,
  });

  final String label;
  final List<T> value;
  final List<T> values;
  final String Function(T value) displayName;
  final ValueChanged<List<T>> onChanged;
  final String? placeholder;

  @override
  State<EnumMultiPickerRow<T>> createState() => _EnumMultiPickerRowState<T>();
}

class _EnumMultiPickerRowState<T> extends State<EnumMultiPickerRow<T>> {
  Future<void> _openSheet(BuildContext context) {
    var selected = widget.value.toSet();
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.s16,
                    0,
                    Spacing.s16,
                    Spacing.s6,
                  ),
                  child: Text(widget.label, style: theme.textTheme.titleMedium),
                ),
                for (final v in widget.values)
                  CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.leading,
                    value: selected.contains(v),
                    title: Text(widget.displayName(v)),
                    onChanged: (checked) {
                      // On the row's value as it is now, not as the sheet
                      // opened on it: a weather fetch may have added to it
                      // meanwhile, and that must survive this toggle. A row
                      // replaced under the sheet (a resized window) no
                      // longer hears of changes, so the sheet's own
                      // selection stands in for it.
                      final next = {...mounted ? widget.value : selected};
                      checked == true ? next.add(v) : next.remove(v);
                      setSheetState(() => selected = next);
                      widget.onChanged([
                        for (final w in widget.values)
                          if (next.contains(w)) w,
                      ]);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FormRow.picker(
      label: widget.label,
      value: widget.value.isEmpty
          ? null
          : widget.value.map(widget.displayName).join(', '),
      placeholder: blankRowPlaceholder(context, widget.placeholder),
      onTap: () => _openSheet(context),
    );
  }
}
