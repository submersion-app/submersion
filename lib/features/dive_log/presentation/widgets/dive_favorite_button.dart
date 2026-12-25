import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/favorite_tap.dart';

/// The heart on a locked dive page's bar and the list pane's header. A tap
/// saves the favourite at once, without unlocking the dive (issue #5298):
/// the favourite sorts and filters the diver's log and is not part of the
/// record a sitting guards. While the dive is unlocked the header card's
/// editor sets it instead, saved with the sitting. A quick second tap undoes
/// the first ([FavoriteTap]).
class DiveFavoriteButton extends ConsumerStatefulWidget {
  const DiveFavoriteButton({
    super.key,
    required this.diveId,
    required this.isFavorite,
    this.compact = false,
  });

  final String diveId;
  final bool isFavorite;

  /// A smaller heart and a compact hit box, for the pane's header row.
  final bool compact;

  @override
  ConsumerState<DiveFavoriteButton> createState() => _DiveFavoriteButtonState();
}

class _DiveFavoriteButtonState extends ConsumerState<DiveFavoriteButton>
    with FavoriteTap {
  @override
  bool get storedFavorite => widget.isFavorite;

  @override
  void didUpdateWidget(DiveFavoriteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    followStoredFavorite(oldWidget.isFavorite);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final favorite = shownFavorite(widget.isFavorite);
    return IconButton(
      icon: Icon(
        favorite ? Icons.favorite : Icons.favorite_border,
        color: favorite ? AppColors.favorite : null,
        size: widget.compact ? 20 : null,
      ),
      visualDensity: widget.compact ? VisualDensity.compact : null,
      tooltip: !offersLogbookChanges
          ? null
          : favorite
          ? l10n.diveLog_detail_tooltip_removeFromFavorites
          : l10n.diveLog_detail_tooltip_addToFavorites,
      // A view-only browser shows it and does not change it.
      onPressed: !offersLogbookChanges
          ? null
          : () => tapFavorite(
              (next) => ref
                  .read(paginatedDiveListProvider.notifier)
                  .setFavorite(widget.diveId, next),
              DiveFavoriteButton,
            ),
    );
  }
}
