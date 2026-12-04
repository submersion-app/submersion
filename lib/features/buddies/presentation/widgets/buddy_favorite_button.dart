import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/log_failure.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The favourite star on every buddy surface: the list tiles, the detail
/// page and the "Add buddy" picker sheet (issues #1336, #638). A tap saves
/// the favourite at once, without unlocking the buddy (issue #5298): the
/// favourite sorts the diver's lists and is not part of the record a
/// sitting guards. A sitting open on the same buddy keeps following it.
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
class BuddyFavoriteButton extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return IconButton(
      icon: Icon(
        isFavorite ? Icons.star : Icons.star_border,
        size: iconSize,
        color: isFavorite
            ? Theme.of(context).colorScheme.primary
            : unselectedColor,
      ),
      tooltip: isFavorite
          ? l10n.diveLog_detail_tooltip_removeFromFavorites
          : l10n.diveLog_detail_tooltip_addToFavorites,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: () => logFailure(
        ref
            .read(buddyListNotifierProvider.notifier)
            .setFavorite(buddyId, !isFavorite),
        BuddyFavoriteButton,
        'set favourite',
      ),
    );
  }
}
