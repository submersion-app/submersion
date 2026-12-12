import 'package:flutter/material.dart';

import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/buddy_certification_l10n.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_button.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_context.dart';
import 'package:submersion/features/certification_agencies/presentation/providers/certification_catalog_providers.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/dive_role_display.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/entity_card/card_slot_resolver.dart';
import 'package:submersion/shared/widgets/entity_card/entity_card_extra_fields.dart';
import 'package:submersion/shared/widgets/entity_card/entity_card_stat.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';
import 'package:submersion/shared/widgets/feature_accent.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';

/// One buddy in the list, in detailed or compact mode (issue #5542).
///
/// The title, subtitle and two stats come from the mode's card config
/// ([buddyDetailedCardConfigProvider] or [buddyCompactCardConfigProvider]).
/// The avatar with its flag badge (issue #5001) and the favourite star
/// (issue #1336) are fixed; a detailed row adds the certification, usual
/// role and contact chips, then any extra fields.
class BuddyListItem extends ConsumerWidget {
  const BuddyListItem({
    super.key,
    required this.entry,
    this.mode = ListViewMode.detailed,
    this.isSelected = false,
    this.isChecked = false,
    this.isSelectionMode = false,
    this.onTap,
  });

  final BuddyWithDiveCount entry;
  final ListViewMode mode;
  final bool isSelected;
  final bool isChecked;
  final bool isSelectionMode;

  /// Opens the buddy, or toggles its check in selection mode.
  final VoidCallback? onTap;

  Buddy get buddy => entry.buddy;

  bool get _detailed => mode == ListViewMode.detailed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(certificationCatalogSyncProvider);
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final config = ref.watch(
      _detailed
          ? buddyDetailedCardConfigProvider
          : buddyCompactCardConfigProvider,
    );
    final slots = config.slots;
    final adapter = BuddyFieldAdapter.withCatalog(context.certificationCatalog);

    String? slotText(BuddyField field) => EntityCardStat.displayText(
      adapter: adapter,
      entity: entry,
      field: field,
      units: units,
    );

    final titleField = resolveCardSlot(slots, 'title', BuddyField.buddyName);
    final subtitleField = resolveCardSlot(slots, 'subtitle', BuddyField.email);
    final stat1Field = resolveCardSlot(slots, 'stat1', BuddyField.diveCount);
    final stat2Field = resolveCardSlot(slots, 'stat2', BuddyField.lastDive);
    final subtitle = slotText(subtitleField);

    // The buddy's flag is a badge on the avatar, whatever the subtitle shows
    // (issue #5001), so the subtitle draws none and the row never shows two.
    // With no country text to name there is no badge.
    final country = buddy.country?.trim() ?? '';
    final flagCode = country.isEmpty
        ? null
        : shownFlagCode(
            ref,
            section: FlagSection.buddies,
            country: country,
            code: buddy.countryCode,
          );
    // The badge may be the row's only sign of the country, so the label
    // names it, unless a spoken slot or extra field already shows it.
    final rowShowsCountry =
        [
          titleField,
          subtitleField,
          stat1Field,
          stat2Field,
        ].contains(BuddyField.country) ||
        config.extraFields.contains(BuddyField.country);
    final label = flagCode != null && !rowShowsCountry
        ? l10n.buddies_listTile_semanticsWithCountry(buddy.name, country)
        : buddy.name;

    EntityListStat? stat(BuddyField field) {
      final text = EntityCardStat.displayText(
        adapter: adapter,
        entity: entry,
        field: field,
        units: units,
        formatter: (field, value) => field == BuddyField.diveCount
            ? l10n.buddies_label_diveCount(value as int)
            : adapter.formatValue(field, value, units),
      );
      return text == null ? null : EntityListStat(icon: field.icon, text: text);
    }

    return EntityListItem(
      featureId: 'buddies',
      title: slotText(titleField) ?? buddy.name,
      mode: mode,
      leading: EntityListLeading(
        fill: Colors.transparent,
        badge: flagCode == null ? null : _AvatarFlagBadge(code: flagCode),
        child: _BuddyAvatar(
          buddy: buddy,
          radius: EntityListItemStyle.leadingSize(mode) / 2,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      stats: [?stat(stat1Field), ?stat(stat2Field)],
      // The favourite (issue #1336) shows and saves at once whatever the
      // bulk selection, unlike the chevron, which selection mode hides.
      trailing: Builder(
        builder: (context) => BuddyFavoriteButton(
          buddyId: buddy.id,
          isFavorite: buddy.isFavorite,
          iconSize: _detailed ? 20 : 18,
          unselectedColor: EntityListItemColors.of(context).secondaryText,
        ),
      ),
      footer: _detailed
          ? [
              _BuddyChips(entry: entry),
              if (config.extraFields.isNotEmpty)
                Builder(
                  builder: (context) {
                    final colors = EntityListItemColors.of(context);
                    return EntityCardExtraFields<
                      BuddyWithDiveCount,
                      BuddyField
                    >(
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
      isSelected: isSelected,
      isChecked: isChecked,
      isSelectionMode: isSelectionMode,
      onCheckedChanged: (_) => onTap?.call(),
      onTap: onTap,
      semanticsLabel: label,
    );
  }
}

/// The certification, usual role and linked-profile chips, then the contact
/// icons, of a detailed buddy row. Nothing when the buddy has none of them.
class _BuddyChips extends ConsumerWidget {
  const _BuddyChips({required this.entry});

  final BuddyWithDiveCount entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final buddy = entry.buddy;
    final colors = EntityListItemColors.of(context);
    final roleMap = ref.watch(diveRoleMapProvider).value;
    final accent = colors.accent;
    final agencyId = buddy.certificationAgency;
    final agencyColor = agencyId == null
        ? null
        : context.certificationCatalog.agency(agencyId).primaryColor;
    final usualRoleId = entry.usualRoleId;
    final usualRole = usualRoleId == null || usualRoleId == DiveRole.buddyId
        ? null
        : (roleMap?[usualRoleId] ?? DiveRole.synthetic(usualRoleId));
    final certLine = buddyCertificationLineL10n(
      buddy,
      l10n,
      catalog: context.certificationCatalog,
    );
    final email = buddy.email;
    final phone = buddy.phone;

    final chips = <Widget>[
      // A buddy that IS a local profile (issue #2002).
      if (buddy.linkedDiverId != null)
        _BuddyChip(
          icon: Icons.account_circle_outlined,
          label: l10n.buddies_linkedProfile_chip,
          color: accent,
        ),
      if (certLine != null)
        _BuddyChip(
          icon: Icons.card_membership,
          label: certLine,
          color: agencyColor ?? accent,
        ),
      if (usualRole != null)
        _BuddyChip(
          icon: Icons.badge_outlined,
          label: usualRole.localizedName(l10n),
          color: accent,
        ),
      if (email != null && email.isNotEmpty)
        Tooltip(
          message: email,
          child: Icon(
            Icons.mail_outline,
            size: _contactIconSize,
            color: colors.secondaryText,
          ),
        ),
      if (phone != null && phone.isNotEmpty)
        Tooltip(
          message: phone,
          child: Icon(
            Icons.phone_outlined,
            size: _contactIconSize,
            color: colors.secondaryText,
          ),
        ),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Spacing.s8,
      runSpacing: Spacing.s4,
      children: chips,
    );
  }

  static const double _contactIconSize = 16;
}

/// Photo when the stored file exists, initials otherwise. No ring, so it
/// matches the leading badge in every other section (issue #3466); the
/// agency colour shows on the certification chip. A buddy without a photo
/// that is a local profile borrows that profile's photo (issue #2002).
class _BuddyAvatar extends ConsumerWidget {
  const _BuddyAvatar({required this.buddy, required this.radius});

  final Buddy buddy;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = resolveFeatureAccent(
      context,
      ref,
      surface: AccentSurface.list,
      featureId: 'buddies',
    );
    final scheme = Theme.of(context).colorScheme;
    final linkedId = buddy.linkedDiverId;
    final profilePhoto = buddy.photo == null && linkedId != null
        ? ref.watch(diverByIdProvider(linkedId)).value?.photo
        : null;
    return ProfileAvatar(
      photo: buddy.photo ?? profilePhoto,
      initials: buddy.initials,
      radius: radius,
      backgroundColor:
          accent?.withValues(alpha: EntityListItemStyle.leadingAccentAlpha) ??
          scheme.primaryContainer,
      foregroundColor: accent ?? scheme.onPrimaryContainer,
    );
  }
}

/// The buddy's flag on the lower trailing corner of the avatar (issue
/// #5001). A ring in the surface colour parts it from a photo behind it.
class _AvatarFlagBadge extends StatelessWidget {
  const _AvatarFlagBadge({required this.code});

  final String code;

  static const double _ringRadius = 3.5;
  static const double _ringWidth = 1.5;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('buddy-avatar-flag'),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(_ringRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(_ringWidth),
        child: CountryFlag(code: code),
      ),
    );
  }
}

class _BuddyChip extends StatelessWidget {
  const _BuddyChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  static const double _iconSize = 12;
  static const double _fillAlpha = 0.12;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Spacing.s8,
        vertical: Spacing.s2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: _fillAlpha),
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
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
