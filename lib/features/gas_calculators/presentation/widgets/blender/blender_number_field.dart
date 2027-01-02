import 'package:flutter/material.dart';
import 'package:submersion/features/gas_calculators/presentation/widgets/blender/blender_decimal_digits_formatter.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// One decimal field: digit-limited and auto-correcting an unambiguous
/// wrong decimal separator the same way as the rest of the mixer
/// (issue #1876), with a visible error only for what is left genuinely
/// unreadable after that correction. [sharedErrorText] is the "invalid mix"
/// message a caller passes in per field, shown only when this field's own
/// text is readable -- an unreadable keystroke is the more immediate problem
/// for the diver to fix first.
class BlenderNumberField extends StatelessWidget {
  const BlenderNumberField({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.onSave,
    this.sharedErrorText,
    this.maxIntDigits = 3,
  });

  final TextEditingController controller;
  final String? label;
  final ValueChanged<String> onChanged;

  /// Fired on blur/submit, not per keystroke. Null when nothing is persisted.
  final VoidCallback? onSave;
  final String? sharedErrorText;
  final int maxIntDigits;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final errorText =
            invalidNumberText(context, controller.text, allowNegative: false) ??
            sharedErrorText;
        return TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            ...numberInputFormatters(),
            BlenderDecimalDigitsFormatter(maxIntDigits: maxIntDigits),
          ],
          decoration: InputDecoration(
            labelText: label,
            errorText: errorText,
            errorMaxLines: 4,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onChanged: onChanged,
          onEditingComplete: onSave,
          onSubmitted: onSave == null ? null : (_) => onSave!(),
        );
      },
    );
  }
}
