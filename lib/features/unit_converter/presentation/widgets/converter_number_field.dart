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
          // Half-width fields at large text in a long locale would otherwise
          // cut "Deine Einheit" or an error message short.
          helperMaxLines: 2,
          errorMaxLines: 3,
        ),
      ),
    );
  }
}

/// Whether [text] is a number the diver has only started: a lone minus sign
/// or decimal separator. It is neither an error nor a value, so it shows no
/// message and leaves the other fields as they are.
///
/// Hebrew and Arabic write their minus sign as a left-to-right mark and a
/// hyphen, and the converter writes negatives that way, so the marks are
/// ignored here: backspacing such a value down to its sign, or to the
/// invisible mark alone, is still a number being started.
bool isPendingNumber(String text) =>
    RegExp(r'^\s*[-\u2212]?[.,]?\s*$').hasMatch(_withoutBidiMarks(text)) &&
    text.trim().isNotEmpty;

/// The left-to-right, right-to-left and Arabic letter marks: invisible, and
/// no part of the number they sit in.
const Set<int> _bidiMarks = {0x200E, 0x200F, 0x061C};

String _withoutBidiMarks(String text) =>
    String.fromCharCodes(text.runes.where((r) => !_bidiMarks.contains(r)));

/// Why [text] cannot be converted, or null when it can (or is blank): a
/// negative where [allowNegative] is false, or a zero or less where
/// [positive] is set, gets its own message, so the diver is told what to fix
/// rather than only that something is wrong.
String? converterInputError(
  BuildContext context,
  String text, {
  required bool allowNegative,
  bool positive = false,
}) {
  final read = readNumber(text, allowNegative: allowNegative);
  if (read is NumberValue) {
    return positive && read.value <= 0
        ? context.l10n.unitConverter_error_positive
        : null;
  }
  if (read is! NumberInvalid) return null;
  final signed = readNumber(text);
  if (signed is NumberValue && signed.value < 0) {
    return positive
        ? context.l10n.unitConverter_error_positive
        : context.l10n.unitConverter_error_notNegative;
  }
  return context.l10n.unitConverter_error_number;
}
