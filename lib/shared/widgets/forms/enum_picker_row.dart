import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/blank_row_placeholder.dart';
import 'package:submersion/shared/widgets/forms/form_row.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';

/// A [FormRow.picker] over a fixed list of enum-like values, opening a
/// modal bottom sheet of radio options. Replaces the outlined
/// DropdownButtonFormField pattern inside edit-form sections.
class EnumPickerRow<T> extends StatelessWidget {
  const EnumPickerRow({
    super.key,
    required this.label,
    required this.value,
    required this.values,
    required this.displayName,
    required this.onChanged,
    this.allowClear = true,
    this.placeholder,
    this.hint,
    this.unlistedValue,
  });

  final String label;
  final T? value;
  final List<T> values;
  final String Function(T value) displayName;

  /// Called with the picked value, or null when "Not set" is chosen.
  final ValueChanged<T?> onChanged;
  final bool allowClear;

  /// What the resting row shows, and the sheet's clear option is called,
  /// while nothing is picked. Defaults to "Not set", as a blank text row
  /// reads (issue #5936), and like it the resting row leaves the default out
  /// under a [BlankRowCue] that says so.
  final String? placeholder;

  /// What the resting row shows instead of [placeholder] while nothing is
  /// picked: a value that applies anyway, such as one inherited from
  /// elsewhere. It is not a choice, so the sheet's clear option keeps
  /// [placeholder] as its name.
  final String? hint;

  /// The text of a value that is set but is none of [values], such as a
  /// measured height where the options are bands. While [value] is null the
  /// row shows it as its value, and the sheet marks no option as picked.
  final String? unlistedValue;

  Future<void> _openSheet(BuildContext context) async {
    final result = await showModalBottomSheet<_EnumChoice<T>>(
      context: context,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Spacing.s16,
                  FormStyle.rowInset,
                  Spacing.s16,
                  Spacing.s6,
                ),
                child: Text(label, style: theme.textTheme.titleMedium),
              ),
              if (allowClear)
                ListTile(
                  leading: Icon(
                    value == null && unlistedValue == null
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(
                    placeholder ?? sheetContext.l10n.common_placeholder_notSet,
                  ),
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_EnumChoice<T>(null)),
                ),
              for (final v in values)
                ListTile(
                  leading: Icon(
                    v == value
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(displayName(v)),
                  onTap: () => Navigator.of(sheetContext).pop(_EnumChoice(v)),
                ),
            ],
          ),
        );
      },
    );
    if (result != null) onChanged(result.value);
  }

  @override
  Widget build(BuildContext context) {
    return FormRow.picker(
      label: label,
      value: value == null ? unlistedValue : displayName(value as T),
      placeholder: hint ?? blankRowPlaceholder(context, placeholder),
      onTap: () => _openSheet(context),
    );
  }
}

/// Wrapper distinguishing "picked null (clear)" from "sheet dismissed".
class _EnumChoice<T> {
  const _EnumChoice(this.value);

  final T? value;
}
