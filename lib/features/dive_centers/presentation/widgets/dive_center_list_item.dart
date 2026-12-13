import 'package:flutter/material.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/price_labels.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_price_providers.dart';
import 'package:submersion/features/dive_centers/presentation/providers/dive_center_providers.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_avatar.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/dive_center_closed_tag.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_rating.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';

/// One dive center in the list, in detailed or compact mode (issue #5542).
///
/// The logo leads as a rounded square, or a store icon in a circle when the
/// center has none. A permanently closed center stays listed, tagged and
/// greyed (#3379).
class DiveCenterListItem extends ConsumerWidget {
  const DiveCenterListItem({
    super.key,
    required this.center,
    this.mode = ListViewMode.detailed,
    this.isSelected = false,
    this.isChecked = false,
    this.isSelectionMode = false,
    this.onTap,
    this.onCheckChanged,
    this.diveCount,
  });

  final DiveCenter center;
  final ListViewMode mode;
  final bool isSelected;
  final bool isChecked;
  final bool isSelectionMode;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onCheckChanged;

  /// The center's dive count when the host has already read it in a batch,
  /// as global search does. Null reads the center's own count.
  final int? diveCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // `value` keeps the last count through a reload, so the stat does not
    // blink out; before the first count it shows nothing rather than zero.
    final diveCount =
        this.diveCount ??
        ref.watch(diveCenterDiveCountProvider(center.id)).value;
    final price = singleDivePriceLabel(
      ref.watch(singleDivePricesProvider).value?[center.id],
      ref.watch(defaultCurrencyProvider),
    );
    final logo = center.logo;
    final location = center.fullLocationString;

    return EntityListItem(
      featureId: 'dive-centers',
      title: center.name,
      mode: mode,
      leading: logo == null
          ? const EntityListLeading(child: Icon(Icons.store))
          : EntityListLeading(
              shape: EntityListLeadingShape.roundedSquare,
              fill: Colors.transparent,
              // The avatar decodes the logo at the drawn size and falls back
              // to the store icon for bytes that will not decode.
              child: DiveCenterAvatar(
                logo: logo,
                radius: EntityListItemStyle.leadingSize(mode) / 2,
                shape: DiveCenterAvatarShape.roundedSquare,
                cornerRadius: Radii.r8,
              ),
            ),
      titleBadges: [
        // First, so it is never the badge a narrow row folds into "+N".
        if (center.isPermanentlyClosed) const DiveCenterClosedTag(),
        if (center.rating case final rating?) EntityListRating(rating: rating),
      ],
      subtitle: location == null
          ? null
          : _Location(country: center.country, text: location),
      stats: [
        if (diveCount != null)
          EntityListStat(
            icon: Icons.scuba_diving,
            text: l10n.diveCenters_label_diveCount(diveCount),
          ),
        if (price != null)
          EntityListStat(
            icon: Icons.payments_outlined,
            text: l10n.diveCenters_prices_perDive(price),
          ),
      ],
      footer: [
        if (center.affiliations.isNotEmpty)
          Builder(
            builder: (context) => Text(
              center.affiliationsDisplay,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: EntityListItemColors.of(context).secondaryText,
              ),
            ),
          ),
      ],
      decoration: center.isPermanentlyClosed
          ? (row) => greyIfClosed(closed: true, child: row)
          : null,
      isSelected: isSelected,
      isChecked: isChecked,
      isSelectionMode: isSelectionMode,
      onCheckedChanged: onCheckChanged,
      onTap: onTap,
      semanticsLabel: center.name,
    );
  }
}

class _Location extends StatelessWidget {
  const _Location({required this.country, required this.text});

  final String? country;
  final String text;

  @override
  Widget build(BuildContext context) {
    return LocationWithFlag(
      section: FlagSection.diveCenters,
      country: country,
      // The flag takes the pin's place; the pin returns when there is no
      // flag (issue #5333).
      fallbackLeading: const Icon(
        Icons.location_on_outlined,
        size: EntityListItemStyle.statIconSize,
      ),
      text: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
