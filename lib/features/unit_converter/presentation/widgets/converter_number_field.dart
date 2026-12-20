import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// How prominent a [ConverterNumberField] is: [large] for the figures a
/// diver came to convert, [compact] for what they are measured against (a
/// cylinder's working pressure).
enum ConverterFieldSize { large, compact }

/// One editable number of the unit converter, drawn as a card: the unit (and
/// an optional [title]) small above a large figure, the card filled with the
/// primary container colour on the side the diver's settings display and
/// marked "Your unit", an error outline and message while the text cannot be
/// read, and the quantity and unit in words for screen readers.
class ConverterNumberField extends StatefulWidget {
  const ConverterNumberField({
    super.key,
    required this.controller,
    required this.unitLabel,
    required this.semanticLabel,
    required this.isYourUnit,
    required this.onChanged,
    this.errorText,
    this.allowNegative = false,
    this.title,
    this.size = ConverterFieldSize.large,
  });

  final TextEditingController controller;

  /// The unit symbol shown above the figure ("bar", "psi").
  final String unitLabel;

  /// The quantity and unit in words ("Pressure, Bar").
  final String semanticLabel;

  final bool isYourUnit;
  final String? errorText;
  final bool allowNegative;
  final ValueChanged<String> onChanged;

  /// What the figure is, when the screen around it does not already say
  /// ("Water volume" beside "Rated capacity").
  final String? title;

  final ConverterFieldSize size;

  /// The style of the label above the figure, before its colour; a pair
  /// sizes its cards by how much it grows.
  static TextStyle? labelStyle(ThemeData theme) => theme.textTheme.titleSmall;

  @override
  State<ConverterNumberField> createState() => _ConverterNumberFieldState();
}

class _ConverterNumberFieldState extends State<ConverterNumberField> {
  /// Whether the field is being typed in: the card then takes a full frame,
  /// as an open editor does across the app, so a keyboard user sees where
  /// they are.
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final yours = widget.isYourUnit;
    final fill = yours ? scheme.primaryContainer : scheme.surfaceContainerLow;
    final outline = widget.errorText != null
        ? scheme.error
        : _focused || yours
        ? scheme.primary
        : scheme.outlineVariant;
    final ink = yours ? scheme.onPrimaryContainer : scheme.onSurface;
    final labelStyle = ConverterNumberField.labelStyle(theme)?.copyWith(
      color: yours ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
    );
    final figureStyle =
        (widget.size == ConverterFieldSize.large
                ? theme.textTheme.headlineMedium
                : theme.textTheme.titleLarge)
            ?.copyWith(color: ink);
    final title = widget.title;
    final yourUnit = context.l10n.unitConverter_yourUnit;

    return Semantics(
      label: yours
          ? '${widget.semanticLabel}, $yourUnit'
          : widget.semanticLabel,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(Radii.r12),
          border: Border.all(color: outline, width: _focused ? 2 : 1),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s12,
            vertical: Spacing.s8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Spacing.s4,
            children: [
              // A row of its own, not the field's floating label: that label
              // gets one line, so a wrapped second line would paint over the
              // figure. Its words are in the semantic label above, so screen
              // readers hear them once and never the separator dots.
              ExcludeSemantics(
                child: DefaultTextStyle.merge(
                  style: labelStyle,
                  child: Wrap(
                    spacing: Spacing.s4,
                    children: [
                      if (title != null) ...[Text(title), const Text('\u00b7')],
                      Text(widget.unitLabel),
                      if (yours) ...[const Text('\u00b7'), Text(yourUnit)],
                    ],
                  ),
                ),
              ),
              Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (focused) => setState(() => _focused = focused),
                child: TextField(
                  controller: widget.controller,
                  onChanged: widget.onChanged,
                  style: figureStyle,
                  cursorColor: ink,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: true,
                    signed: widget.allowNegative,
                  ),
                  decoration: InputDecoration(
                    // The card is the frame; the field draws none of its own.
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                    // With no padding there is nothing for density to take
                    // away, yet desktop's compact density still makes the
                    // field report itself 8 px shorter than it draws; a pair
                    // sized to that report (IntrinsicHeight) then overflows.
                    visualDensity: VisualDensity.standard,
                    errorText: widget.errorText,
                    // Half-width cards at large text in a long locale would
                    // otherwise cut an error message short.
                    errorMaxLines: 3,
                  ),
                ),
              ),
            ],
          ),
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
