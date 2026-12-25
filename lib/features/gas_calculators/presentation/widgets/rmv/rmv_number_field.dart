import 'package:flutter/material.dart';

import 'package:submersion/core/utils/number_input.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/number_field.dart';
import 'package:submersion/shared/widgets/forms/number_input_validation.dart';

/// One figure of the RMV calculator, in display units.
///
/// Text that cannot be read reports null, so the result clears instead of
/// standing beside a figure it was not worked out from. The field shows
/// [value] only when it is created: give it a new key to replace its text.
class RmvNumberField extends StatefulWidget {
  const RmvNumberField({
    super.key,
    required this.label,
    required this.unit,
    required this.value,
    required this.decimals,
    required this.onChanged,
    this.allowZero = true,
  });

  final String label;
  final String unit;
  final double? value;
  final int decimals;
  final ValueChanged<double?> onChanged;

  /// Whether 0 is a figure the calculation can use, as an empty cylinder is
  /// and a dive of no minutes is not.
  final bool allowZero;

  @override
  State<RmvNumberField> createState() => _RmvNumberFieldState();
}

class _RmvNumberFieldState extends State<RmvNumberField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final value = widget.value;
    _controller = TextEditingController(
      text: value == null ? '' : formatRoundedForInput(value, widget.decimals),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// A negative figure is never one: it would give a rate that is wrong.
  bool _usable(double value) => widget.allowZero ? value >= 0 : value > 0;

  @override
  Widget build(BuildContext context) => NumberField(
    controller: _controller,
    decoration: InputDecoration(
      labelText: widget.label,
      suffixText: widget.unit,
      border: const OutlineInputBorder(),
    ),
    check: (value) => _usable(value)
        ? null
        : widget.allowZero
        ? context.l10n.numberInput_notNegative
        : context.l10n.unitConverter_error_positive,
    onChanged: (read) => widget.onChanged(switch (read) {
      NumberValue(:final value) when _usable(value) => value,
      _ => null,
    }),
  );
}
