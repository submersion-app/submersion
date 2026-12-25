import 'package:flutter/foundation.dart';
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
    this.currentValue,
    this.placeholder,
  });

  final String label;
  final List<T> value;
  final List<T> values;
  final String Function(T value) displayName;
  final ValueChanged<List<T>> onChanged;

  /// Reads the owner's selection as it is when called. [value] is the one
  /// the row was last built with, which a change from elsewhere (a weather
  /// fetch, say) can have overtaken by the time an option is tapped. An
  /// owner whose selection can change under the open sheet gives this, and
  /// each toggle builds on what it returns.
  final ValueGetter<List<T>>? currentValue;
  final String? placeholder;

  @override
  State<EnumMultiPickerRow<T>> createState() => _EnumMultiPickerRowState<T>();
}

class _EnumMultiPickerRowState<T> extends State<EnumMultiPickerRow<T>> {
  /// What the open sheet shows ticked, or null while none is open. With no
  /// [EnumMultiPickerRow.currentValue] the sheet's toggles build on it, so
  /// two that land before the owner has rebuilt the row both count. It
  /// belongs to the sheet, which can outlive this row (a resized window
  /// replaces the row under it).
  ValueNotifier<Set<T>>? _sheetSelection;

  @override
  void didUpdateWidget(EnumMultiPickerRow<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sheetSelection == null) return;
    // The value may have changed under the open sheet, by a weather fetch
    // say. The sheet is another route, so it cannot be marked for a rebuild
    // while this one builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selection = _sheetSelection;
      if (!mounted || selection == null) return;
      final now = widget.value.toSet();
      if (!setEquals(selection.value, now)) selection.value = now;
    });
  }

  Future<void> _openSheet(BuildContext context) async {
    final selection = ValueNotifier(widget.value.toSet());
    _sheetSelection = selection;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return ValueListenableBuilder<Set<T>>(
          valueListenable: selection,
          builder: (sheetContext, selected, _) => SafeArea(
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
                      final next = {
                        ...widget.currentValue?.call() ?? selection.value,
                      };
                      checked == true ? next.add(v) : next.remove(v);
                      selection.value = next;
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
    if (identical(_sheetSelection, selection)) _sheetSelection = null;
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
