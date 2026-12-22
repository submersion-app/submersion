import 'package:flutter/material.dart';

/// A dense dropdown as wide as its widest choice, but never wider than the
/// room it is given (issue #5028). A long choice, such as German
/// "Gleichmäßig verteilt" on a narrow phone, ends in an ellipsis instead of
/// overflowing the row.
class TrimFitDropdown<T> extends StatelessWidget {
  const TrimFitDropdown({
    super.key,
    required this.value,
    required this.choices,
    required this.onChanged,
  });

  /// The chosen value, or null for none chosen yet.
  final T? value;

  /// Each choice and its label, in menu order.
  final List<(T, String)> choices;

  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => IntrinsicWidth(
    child: DropdownButton<T>(
      value: value,
      isDense: true,
      isExpanded: true,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      items: [
        for (final (v, label) in choices)
          DropdownMenuItem(
            value: v,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
    ),
  );
}
