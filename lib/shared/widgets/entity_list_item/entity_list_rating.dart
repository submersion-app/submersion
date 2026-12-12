import 'package:flutter/material.dart';

import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/number_display.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';

/// A star and a rating, as a title badge on any [EntityListItem] that rates
/// its record: dive centers, sites and dives draw it the same way.
class EntityListRating extends StatelessWidget {
  const EntityListRating({super.key, required this.rating});

  final double rating;

  /// The star's size.
  static const double starSize = 16;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star, size: starSize, color: AppColors.rating),
        const SizedBox(width: Spacing.s2),
        Text(
          formatRatingForDisplay(rating),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: EntityListItemColors.of(context).primaryText,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
