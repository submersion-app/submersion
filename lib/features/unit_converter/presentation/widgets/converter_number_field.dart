import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// One editable number of the unit converter: the unit as its label, a
/// "Your unit" marker on the side the diver's settings display, an error
/// under it while the text cannot be read, and its unit in words for screen
/// readers.
class ConverterNumberField extends StatelessWidget {
  const ConverterNumberField({
    super.key,
    required this.controller,
    required this.unitLabel,
    required this.semanticLabel,
    required this.isYourUnit,
    required this.onChanged,
    this.errorText,
    this.allowNegative = false,
  });

  final TextEditingController controller;

  /// The unit symbol shown as the field's label ("bar", "psi").
  final String unitLabel;

  /// The quantity and unit in words ("Pressure, Bar").
  final String semanticLabel;

  final bool isYourUnit;
  final String? errorText;
  final bool allowNegative;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        keyboardType: TextInputType.numberWithOptions(
          decimal: true,
          signed: allowNegative,
        ),
        decoration: InputDecoration(
          labelText: unitLabel,
          helperText: isYourUnit ? context.l10n.unitConverter_yourUnit : null,
          errorText: errorText,
        ),
      ),
    );
  }
}

/// Why [text] cannot be converted, or null when it can (or is blank): a
/// negative where [allowNegative] is false gets its own message, so the diver
/// is told what to fix rather than only that something is wrong.
String? converterInputError(
  BuildContext context,
  String text, {
  required bool allowNegative,
}) {
  final read = readNumber(text, allowNegative: allowNegative);
  if (read is! NumberInvalid) return null;
  final signed = readNumber(text);
  return signed is NumberValue && signed.value < 0
      ? context.l10n.unitConverter_error_notNegative
      : context.l10n.unitConverter_error_number;
}
