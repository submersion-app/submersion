import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/favorite_tap.dart';

/// The favourite star on every buddy surface: the list tiles, the detail
/// page and the "Add buddy" picker sheet (issues #1336, #638). A tap saves
/// the favourite at once, without unlocking the buddy (issue #5298): the
/// favourite sorts the diver's lists and is not part of the record a
/// sitting guards. A sitting open on the same buddy keeps following it.
/// A quick second tap undoes the first ([FavoriteTap]).
///
/// [unselectedColor] lets a list row match its own secondary-text tint;
/// left null, the star inherits the surrounding IconTheme (the app bar's
/// icon color, for instance). The favorite color is always the theme's
/// primary color, unlike the unselected one.
///
/// The tap target has an explicit 32x32 floor whatever [iconSize] is:
/// without it a small star shrinks the button's hit area to the icon, and a
/// near miss falls through to the row's own navigation. On touch platforms
/// the theme's padded tap-target size lifts it to the 48x48 minimum.
class BuddyFavoriteButton extends ConsumerStatefulWidget {
  final String buddyId;
  final bool isFavorite;
  final double iconSize;
  final Color? unselectedColor;

  const BuddyFavoriteButton({
    super.key,
    required this.buddyId,
    required this.isFavorite,
    this.iconSize = 24,
    this.unselectedColor,
  });

  @override
  ConsumerState<BuddyFavoriteButton> createState() =>
      _BuddyFavoriteButtonState();
}

class _BuddyFavoriteButtonState extends ConsumerState<BuddyFavoriteButton>
    with FavoriteTap {
  @override
  bool get storedFavorite => widget.isFavorite;

  @override
  void didUpdateWidget(BuddyFavoriteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    followStoredFavorite(oldWidget.isFavorite);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final favorite = shownFavorite(widget.isFavorite);
    return IconButton(
      icon: Icon(
        favorite ? Icons.star : Icons.star_border,
        size: widget.iconSize,
        color: favorite
            ? Theme.of(context).colorScheme.primary
            : widget.unselectedColor,
      ),
      tooltip: !offersLogbookChanges
          ? null
          : favorite
          ? l10n.diveLog_detail_tooltip_removeFromFavorites
          : l10n.diveLog_detail_tooltip_addToFavorites,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      // A view-only browser shows it and does not change it.
      onPressed: !offersLogbookChanges
          ? null
          : () => tapFavorite(
              (next) => ref
                  .read(buddyListNotifierProvider.notifier)
                  .setFavorite(widget.buddyId, next),
              BuddyFavoriteButton,
            ),
    );
  }
}
