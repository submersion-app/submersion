import 'package:flutter/material.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Select Buddies sheet's sort button and its menu of orders (issue
/// #6026). A menu rather than a tap-to-cycle toggle, so every order can be
/// seen before one is picked.
///
/// No direction to choose: each order has one that suits picking a buddy
/// (most dives, A to Z, newest first).
class BuddyPickerSortMenu extends StatelessWidget {
  final BuddySortField current;
  final ValueChanged<BuddySortField> onSelected;

  const BuddyPickerSortMenu({
    super.key,
    required this.current,
    required this.onSelected,
  });

  /// The sheet's starting order first.
  static const _fields = [
    BuddySortField.diveCount,
    BuddySortField.name,
    BuddySortField.lastDive,
  ];

  static const double _iconSize = 18;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return MenuAnchor(
      // A tap to close the menu does not also press the row under it, or
      // close the sheet and lose the buddies picked so far.
      consumeOutsideTap: true,
      // Keeps the menu on the screen: with large text its labels wrap, where
      // they would run off the edge and take the check mark with them.
      crossAxisUnconstrained: false,
      menuChildren: [
        for (final field in _fields)
          MergeSemantics(
            child: Semantics(
              selected: field == current,
              child: MenuItemButton(
                leadingIcon: Icon(field.icon, size: _iconSize),
                trailingIcon: field == current
                    ? const Icon(Icons.check, size: _iconSize)
                    : null,
                onPressed: () => onSelected(field),
                child: Text(field.localizedName(l10n)),
              ),
            ),
          ),
      ],
      // The menu is not a route, so back and Escape would close the sheet
      // under it: hold that pop and close the menu instead.
      builder: (context, controller, _) => PopScope(
        canPop: !controller.isOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) controller.close();
        },
        child: TextButton.icon(
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          icon: Icon(current.icon, size: _iconSize),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  '${l10n.buddies_action_sort}: ${current.localizedName(l10n)}',
                ),
              ),
              const Icon(Icons.arrow_drop_down, size: _iconSize),
            ],
          ),
        ),
      ),
    );
  }
}
