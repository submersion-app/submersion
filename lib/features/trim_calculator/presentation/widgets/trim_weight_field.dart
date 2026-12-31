import 'package:flutter/material.dart';

import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// A short field for one weight in the diver's unit (issue #5249).
///
/// It reports kilograms on every keystroke that reads as a weight, so the
/// diver moves as it is typed. Text that does not read, a negative, or more
/// than [maxKg] reports nothing and marks the field; the weight the host
/// holds stays as it was, and comes back as text when the field is left.
class TrimWeightField extends StatefulWidget {
  const TrimWeightField({
    super.key,
    required this.kg,
    required this.units,
    required this.onChanged,
    this.label,
  });

  final double kg;
  final UnitFormatter units;

  /// Called with kilograms on every valid keystroke.
  final ValueChanged<double> onChanged;

  /// What the field sets, shown as its label.
  final String? label;

  /// The most one weight may be: more than any diver carries in one place.
  static const double maxKg = 50;

  /// The field's width at the normal text size; it widens with larger
  /// text, up to twice this, so the weight it holds always shows whole.
  static const double width = 96;
  static const double _maxWidthFactor = 2;

  @override
  State<TrimWeightField> createState() => _TrimWeightFieldState();
}

class _TrimWeightFieldState extends State<TrimWeightField> {
  late final TextEditingController _controller = TextEditingController(
    text: _textOf(widget.kg),
  );
  final FocusNode _focus = FocusNode();
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void didUpdateWidget(TrimWeightField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A drag, a fix or Reset changed the weight: show it, unless the diver
    // is typing and what they have typed already means that weight ("4."
    // must not snap to "4.0" under the cursor).
    if (_focus.hasFocus && _means(_controller.text, widget.kg)) return;
    final text = _textOf(widget.kg);
    if (_controller.text != text) _controller.text = text;
    _invalid = false;
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocusChange)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  String _textOf(double kg) =>
      formatFixedForInput(widget.units.convertWeight(kg), 1);

  /// Whether [text] reads as [kg] to the decimal the field shows.
  bool _means(String text, double kg) => switch (readNumber(text)) {
    NumberValue(:final value) =>
      (value - widget.units.convertWeight(kg)).abs() < 0.05,
    _ => false,
  };

  void _onFocusChange() {
    if (_focus.hasFocus) return;
    // Left with text that was never a weight: back to the one it holds.
    setState(() {
      _controller.text = _textOf(widget.kg);
      _invalid = false;
    });
  }

  void _onChanged(NumberRead read) {
    final kg = switch (read) {
      NumberValue(:final value) when value >= 0 => widget.units.weightToKg(
        value,
      ),
      _ => null,
    };
    final valid = kg != null && kg <= TrimWeightField.maxKg + 1e-9;
    if (valid != !_invalid) setState(() => _invalid = !valid);
    if (valid) widget.onChanged(kg);
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width:
        TrimWeightField.width *
        MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, TrimWeightField._maxWidthFactor),
    child: NumberField(
      controller: _controller,
      focusNode: _focus,
      // Its own mark below: a sentence of help does not fit a field this
      // short, and the weight it holds is in the text again once left.
      validates: false,
      textAlign: TextAlign.end,
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        suffixText: widget.units.weightSymbol,
        error: _invalid ? const SizedBox.shrink() : null,
      ),
      onChanged: _onChanged,
    ),
  );
}
