import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_enum_display.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_picker.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The trailing asterisk a required field's label carries.
final RegExp _requiredMark = RegExp(r'\s*\*\s*$');

/// A form field showing one equipment type that opens
/// [showEquipmentTypePicker] when tapped (#5248).
///
/// A null [onChanged] disables it: it shows the type but does not open, and
/// [helperText] can say why. A null [value] shows [noneLabel], which also
/// adds the None entry to the picker.
class EquipmentTypeField extends StatefulWidget {
  const EquipmentTypeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.icon,
    this.helperText,
    this.errorText,
    this.noneLabel,
    this.onSuggest,
    this.hidden = const {},
  });

  final String label;
  final EquipmentType? value;
  final ValueChanged<EquipmentType?>? onChanged;
  final IconData? icon;
  final String? helperText;

  /// Shown in place of [helperText], for a required type not picked yet.
  final String? errorText;
  final String? noneLabel;

  /// Offered by the picker when a search finds nothing; called with the
  /// search text, so the suggestion can start from it.
  final ValueChanged<String>? onSuggest;

  /// Types the picker leaves out, which make no sense where this is shown.
  final Set<EquipmentType> hidden;

  @override
  State<EquipmentTypeField> createState() => _EquipmentTypeFieldState();
}

class _EquipmentTypeFieldState extends State<EquipmentTypeField> {
  Future<void> _open() async {
    final choice = await showEquipmentTypePicker(
      context,
      // "Type *" marks a required field; the picker's title is a heading.
      title: widget.label.replaceFirst(_requiredMark, ''),
      selected: widget.value,
      noneLabel: widget.noneLabel,
      onSuggest: widget.onSuggest,
      hidden: widget.hidden,
    );
    if (!mounted || choice == null || choice.type == widget.value) return;
    // Read after the pick, not before: the field may have been disabled
    // while the picker was open (a type lock, an unchecked host).
    widget.onChanged?.call(choice.type);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final type = widget.value;
    final shown = type == null
        ? widget.noneLabel
        : type.localizedName(context.l10n);
    final icon = widget.icon;
    return Semantics(
      button: true,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? _open : null,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: icon == null ? null : Icon(icon),
            helperText: widget.helperText,
            helperMaxLines: 2,
            errorText: widget.errorText,
            errorMaxLines: 2,
            suffixIcon: const Icon(Icons.arrow_drop_down),
            enabled: enabled,
          ),
          isEmpty: shown == null,
          child: Text(
            shown ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

/// A form field showing a set of equipment types as removable chips, which
/// opens [showEquipmentTypesPicker] when tapped (#5248). An empty set reads
/// "Any type", as a service type with no types applies to all of them.
class EquipmentTypesField extends StatelessWidget {
  const EquipmentTypesField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onSuggest,
  });

  final String label;
  final Set<EquipmentType> value;
  final ValueChanged<Set<EquipmentType>> onChanged;

  /// As [EquipmentTypeField.onSuggest]; the ticks made so far are kept.
  final ValueChanged<String>? onSuggest;

  Future<void> _open(BuildContext context) async {
    final picked = await showEquipmentTypesPicker(
      context,
      title: label,
      selected: value,
      onSuggest: onSuggest,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () => _open(context),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          child: value.isEmpty
              ? Text(l10n.equipment_typePicker_anyType)
              : Wrap(
                  spacing: Spacing.s8,
                  runSpacing: Spacing.s4,
                  children: [
                    for (final type in value.sortedByLocalizedName(l10n))
                      InputChip(
                        key: ValueKey('equipment-types-chip-${type.name}'),
                        label: Text(type.localizedName(l10n)),
                        onPressed: () => _open(context),
                        deleteIcon: const Icon(Icons.close, size: 18),
                        onDeleted: () => onChanged({...value}..remove(type)),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
