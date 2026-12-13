import 'package:flutter/material.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_photo_background.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/environment_enum_display.dart';
import 'package:submersion/features/dive_sites/domain/constants/site_field.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_with_dive_count.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_list_item_map_background.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/shared_library/presentation/widgets/library_site_badge.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_glyph.dart';
import 'package:submersion/features/site_scape/presentation/site_feature_sheet.dart';
import 'package:submersion/features/site_types/presentation/site_type_display.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_chip.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/entity_card/card_slot_resolver.dart';
import 'package:submersion/shared/widgets/entity_card/entity_card_extra_fields.dart';
import 'package:submersion/shared/widgets/entity_card/entity_card_stat.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_rating.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';

/// One dive site in the list, in detailed or compact mode (issue #5542).
///
/// The title, subtitle and two stats come from the mode's card config
/// ([siteDetailedCardConfigProvider] or [siteCompactCardConfigProvider]).
/// Behind the row sits the cover the diver chose (issue #2023), or a map of
/// the site when that setting is on; neither while the row is tinted.
class SiteListItem extends ConsumerWidget {
  const SiteListItem({
    super.key,
    required this.entry,
    this.mode = ListViewMode.detailed,
    this.onTap,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.isChecked = false,
    this.showSharedBadge = false,
  });

  final SiteWithDiveCount entry;
  final ListViewMode mode;

  /// Opens the site, or toggles its check in selection mode.
  final VoidCallback? onTap;
  final bool isSelectionMode;
  final bool isSelected;
  final bool isChecked;
  final bool showSharedBadge;

  static const int _shownTags = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final site = entry.site;
    final l10n = context.l10n;
    final detailed = mode == ListViewMode.detailed;
    final units = ref.watch(unitFormatterProvider);
    final config = ref.watch(
      detailed ? siteDetailedCardConfigProvider : siteCompactCardConfigProvider,
    );
    final tinted = isSelectionMode ? isChecked : isSelected;
    final cover = tinted
        ? null
        : ref.watch(
            coverCardPhotoProvider((owner: CoverOwner.site, ownerId: site.id)),
          );
    final location = site.location;
    final showMap =
        cover == null &&
        location != null &&
        !tinted &&
        ref.watch(showMapBackgroundOnSiteCardsProvider);

    final adapter = SiteFieldAdapter.instance;
    final slots = config.slots;
    final titleField = resolveCardSlot(slots, 'title', SiteField.siteName);
    final subtitleField = resolveCardSlot(
      slots,
      'subtitle',
      SiteField.location,
    );
    final stat1Field = resolveCardSlot(slots, 'stat1', SiteField.depthRange);
    final stat2Field = resolveCardSlot(slots, 'stat2', SiteField.diveCount);

    String? slotText(SiteField field) {
      final value = adapter.extractValue(field, entry);
      if (value == null) return null;
      final text = adapter.formatValue(field, value, units);
      return text.isEmpty ? null : text;
    }

    final subtitle = slotText(subtitleField);
    // A flag only beside a line that names the place.
    final flagSite = showsPlace(subtitleField) ? site : null;

    EntityListStat? stat(SiteField field) {
      // A count of zero reads as noise; the site simply has no dives yet.
      if (field == SiteField.diveCount && entry.diveCount == 0) return null;
      final text = EntityCardStat.displayText(
        adapter: adapter,
        entity: entry,
        field: field,
        units: units,
        formatter: (field, value) => field == SiteField.diveCount
            ? l10n.diveSites_list_tile_diveCount(value as int)
            : adapter.formatValue(field, value, units),
      );
      return text == null ? null : EntityListStat(icon: field.icon, text: text);
    }

    final waterType = site.waterType;
    // Site types (issue #1765) render like a dive's type badges, at the end
    // of the stat line (issue #4353).
    final siteTypeLabels = [
      for (final type in entry.siteTypes) type.localizedName(l10n),
    ];
    final semanticsLabel = [
      l10n.diveSites_list_tile_semantics(site.name),
      if (entry.diveCount > 0)
        l10n.diveSites_list_tile_diveCount(entry.diveCount),
    ].join(', ');

    return EntityListItem(
      featureId: 'sites',
      title: slotText(titleField) ?? site.name,
      mode: mode,
      leading: const EntityListLeading(child: Icon(Icons.location_on)),
      titleBadges: [
        if (site.rating case final rating?) EntityListRating(rating: rating),
        if (showSharedBadge)
          Builder(
            builder: (context) => Tooltip(
              message: l10n.accessibility_label_sharedWithProfiles,
              child: Icon(
                Icons.people_outline,
                size: EntityListRating.starSize,
                color: EntityListItemColors.of(context).accent,
              ),
            ),
          ),
        LibrarySiteBadge(site: site),
      ],
      subtitle: subtitle == null
          ? null
          : LocationWithFlag(
              section: FlagSection.sites,
              country: flagSite?.country,
              countryCode: flagSite?.countryCode,
              text: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      stats: [
        ?stat(stat1Field),
        ?stat(stat2Field),
        // The water type follows the stats rather than opening a line of its
        // own (issue #4469).
        if (waterType != null && detailed)
          EntityListStat(
            icon: Icons.water_drop,
            text: waterType.localizedName(l10n),
          ),
      ],
      statBadges: [
        if (siteTypeLabels.isNotEmpty && detailed)
          DiveTypeBadgeRow(labels: siteTypeLabels, dense: true),
      ],
      footer: detailed
          ? [
              _SiteChips(entry: entry),
              if (config.extraFields.isNotEmpty)
                Builder(
                  builder: (context) {
                    final colors = EntityListItemColors.of(context);
                    return EntityCardExtraFields<SiteWithDiveCount, SiteField>(
                      adapter: adapter,
                      entity: entry,
                      fields: config.extraFields,
                      units: units,
                      labelColor: colors.secondaryText,
                      valueColor: colors.primaryText,
                    );
                  },
                ),
            ]
          : const [],
      background: cover != null
          ? (context, content) =>
                DiveCardPhotoBackground(photo: cover, child: content)
          : showMap
          ? (context, content) =>
                SiteMapBackground(location: location, child: content)
          : null,
      fill: cover != null
          ? DiveCardPhotoScrim.textBase(Theme.of(context).brightness)
          : showMap
          ? kSiteMapBackgroundTextBase
          : null,
      isSelected: isSelected,
      isChecked: isChecked,
      isSelectionMode: isSelectionMode,
      onCheckedChanged: (_) => onTap?.call(),
      onTap: onTap,
      semanticsLabel: semanticsLabel,
    );
  }
}

/// A detailed site row's identity chips: its feature pins, then its first
/// tags and a count of the rest. Nothing when it has none.
class _SiteChips extends StatelessWidget {
  const _SiteChips({required this.entry});

  final SiteWithDiveCount entry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = EntityListItemColors.of(context);
    final typeIds = {for (final t in entry.siteTypes) t.id};
    final shownTags = entry.tags.take(SiteListItem._shownTags).toList();
    final hiddenTagCount = entry.tags.length - shownTags.length;
    final chips = <Widget>[
      // A wreck pin on a site typed wreck would read "Wreck Wreck".
      for (final typeName in entry.featureTypes)
        if (!(typeName == 'wreck' && typeIds.contains('wreck')))
          _SiteChip(
            icon: SiteFeatureGlyph.styleFor(typeName).$1,
            label: siteFeatureTypeLabel(l10n, typeName),
            color: SiteFeatureGlyph.styleFor(typeName).$2,
            textColor: colors.primaryText,
          ),
      // A tag carries the diver's own colour, so it is filled with it rather
      // than outlined like the feature chips (issue #2254).
      for (final tag in shownTags) TagChip(tag: tag, dense: true),
      if (hiddenTagCount > 0)
        _SiteChip(
          icon: Icons.sell_outlined,
          label: l10n.diveSites_list_moreTags(hiddenTagCount),
          color: colors.accent,
          textColor: colors.primaryText,
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: Spacing.s6, runSpacing: Spacing.s4, children: chips);
  }
}

/// A small outlined chip with an icon, for the feature pins and the
/// hidden-tag count. The outline uses the muted outlineVariant tone a dive's
/// type badges use: the icon already carries the colour (issue #4353).
class _SiteChip extends StatelessWidget {
  const _SiteChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.textColor,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;

  static const double _iconSize = 12;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s8,
        vertical: Spacing.s2,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(icon, size: _iconSize, color: color),
          ),
          const SizedBox(width: Spacing.s4),
          Flexible(
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: textColor),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
