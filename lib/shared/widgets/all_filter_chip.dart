import 'package:flutter/material.dart';

import 'package:submersion/l10n/l10n_extension.dart';

/// The leading "All" chip of a multi-select filter row (issue #2028).
///
/// In these rows nothing ticked already means "do not filter", so the chip
/// is [selected] while the row is clear and tapping it calls [onClear] to
/// empty the row in one tap. Tapping it while selected does nothing: there
/// is no meaningful state to untick it into.
class AllFilterChip extends StatelessWidget {
  const AllFilterChip({
    super.key,
    required this.selected,
    required this.onClear,
  });

  /// Whether the row filters nothing.
  final bool selected;

  /// Empties the row's selection, including any "not recorded" style chip.
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(context.l10n.common_filter_all),
      selected: selected,
      onSelected: (on) {
        if (on) onClear();
      },
    );
  }
}
