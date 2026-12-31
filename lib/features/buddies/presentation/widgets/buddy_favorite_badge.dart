import 'package:flutter/material.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The star that marks a favourite in a list (issue #6081). It only shows:
/// a favourite is set from the buddy's page or the list's selection bar, so
/// a tap here opens the row like a tap anywhere else on it.
class BuddyFavoriteBadge extends StatelessWidget {
  const BuddyFavoriteBadge({super.key, this.size = 16});

  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.star,
    size: size,
    color: Theme.of(context).colorScheme.primary,
    semanticLabel: context.l10n.query_buddies_favorite,
  );
}

/// [name], a buddy's name in a list row, with a [BuddyFavoriteBadge] after
/// it when [buddy] is a favourite. The star keeps its room, so a long name
/// is cut or wraps before it.
class BuddyNameWithBadge extends StatelessWidget {
  const BuddyNameWithBadge({
    super.key,
    required this.buddy,
    required this.name,
    this.badgeSize = 16,
  });

  final Buddy buddy;
  final Widget name;
  final double badgeSize;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Flexible(child: name),
      if (buddy.isFavorite) ...[
        const SizedBox(width: Spacing.s4),
        BuddyFavoriteBadge(size: badgeSize),
      ],
    ],
  );
}
