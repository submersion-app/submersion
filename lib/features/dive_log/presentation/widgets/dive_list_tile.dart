import 'package:flutter/material.dart';

import 'package:submersion/core/constants/card_color.dart';
import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/services/estimated_profile.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_log/presentation/providers/card_photo_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_profile_batcher.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_card_photo_background.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_mini_profile.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_tile_parts.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_mode_badge.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/estimated_profile_chart.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_badge.dart';
import 'package:submersion/features/dive_log/presentation/widgets/unfilled_dive_chip.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_input_widget.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_colors.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_leading.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_rating.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_stat.dart';

/// One dive in a list, in detailed or compact mode (issue #5542).
///
/// The title, date and two stats come from the mode's card config, or from
/// the fields a host passes. Behind the row sits the cover the diver chose
/// (issue #2023), then a photo of the dive, then a map of its site, each by
/// setting; without one, the row may take the colour of the active colour
/// attribute. Hosts reach it through [DiveListItem], which picks the mode.
class DiveListTile extends ConsumerWidget {
  const DiveListTile({
    super.key,
    required this.diveId,
    required this.diveNumber,
    this.mode = ListViewMode.detailed,
    this.isPlanned = false,
    required this.dateTime,
    this.siteName,
    this.siteLocation,
    this.siteCountry,
    this.siteCountryCode,
    this.maxDepth,
    this.duration,
    this.waterTemp,
    this.rating,
    this.isFavorite = false,
    this.tags = const [],
    this.onTap,
    this.onDoubleTap,
    this.isHighlighted = false,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.colorValue,
    this.minValueInList,
    this.maxValueInList,
    this.gradientStartColor,
    this.gradientEndColor,
    this.siteLatitude,
    this.siteLongitude,
    this.showDivider = true,
    this.summary,
    this.fullDive,
    this.titleField,
    this.dateField,
    this.stat1Field,
    this.stat2Field,
    this.diveTypeLabelResolver,
    this.diveTypeShortLabelResolver,
    this.diveTypeListVisibilityPredicate,
    this.diveTypeIdOrder,
  });

  final String diveId;
  final int diveNumber;
  final ListViewMode mode;

  /// The dive is planned and therefore unnumbered (issue #2002). A
  /// [summary]'s own flag is honoured too.
  final bool isPlanned;
  final DateTime dateTime;
  final String? siteName;
  final String? siteLocation;

  /// The site's country text and stored ISO code, for the flag beside the
  /// location (issue #5001).
  final String? siteCountry;
  final String? siteCountryCode;
  final double? maxDepth;
  final Duration? duration;
  final double? waterTemp;
  final int? rating;
  final bool isFavorite;
  final List<Tag> tags;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  /// Open in the detail pane.
  final bool isHighlighted;
  final bool isSelectionMode;

  /// In the current bulk selection. Independent of [isHighlighted].
  final bool isChecked;

  /// The dive's value for the active colour attribute, and the list's range
  /// and gradient it is read against.
  final double? colorValue;
  final double? minValueInList;
  final double? maxValueInList;
  final Color? gradientStartColor;
  final Color? gradientEndColor;

  /// The site's position, for the map background.
  final double? siteLatitude;
  final double? siteLongitude;

  /// False in a host that bounds the row with a card of its own.
  final bool showDivider;

  /// The dive's summary, for the configurable slots and extra fields.
  final DiveSummary? summary;

  /// The full dive, for fields a summary does not carry (tanks, buddy, SAC).
  final Dive? fullDive;

  /// Slot fields a host passes, as the compact row does from its own
  /// config. Null reads the detailed card config.
  final DiveField? titleField;
  final DiveField? dateField;
  final DiveField? stat1Field;
  final DiveField? stat2Field;

  /// Localized dive-type labels and the diver's own order and visibility
  /// of types, built once per list.
  final DiveTypeLabelResolver? diveTypeLabelResolver;
  final DiveTypeLabelResolver? diveTypeShortLabelResolver;
  final DiveTypeListVisibilityPredicate? diveTypeListVisibilityPredicate;
  final DiveTypeIdOrder? diveTypeIdOrder;

  static const int _mapZoom = 13;
  static const int _maxTags = 3;
  static const double _favoriteSize = 18;
  static const double _badgeIconSize = 16;

  bool get _detailed => mode == ListViewMode.detailed;

  bool get _hasLocation => siteLatitude != null && siteLongitude != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    final tinted = isSelectionMode ? isChecked : isHighlighted;

    final unfilledState = unfilledDiveStateOf(
      isPlanned: isPlanned || summary?.isPlanned == true,
      isDraft: summary?.isDraft == true,
      isOpenDraft: summary?.isOpenDraft == true,
    );
    final chipState = unfilledDiveStateOf(
      isPlanned: summary?.isPlanned == true,
      isDraft: summary?.isDraft == true,
      isOpenDraft: summary?.isOpenDraft == true,
    );

    // The cover comes first whatever the photo setting says (issue #2023),
    // then a photo of the dive, then the map, each only on an untinted
    // detailed row; a compact row keeps to its colour, as it always has.
    final backgrounds = _detailed && !tinted;
    final cover = backgrounds
        ? ref.watch(
            coverCardPhotoProvider((owner: CoverOwner.dive, ownerId: diveId)),
          )
        : null;
    final photo =
        cover ??
        (backgrounds && ref.watch(showPhotoBackgroundOnDiveCardsProvider)
            ? ref.watch(cardPhotoForDiveProvider(diveId))
            : null);
    final showMap =
        photo == null &&
        backgrounds &&
        _hasLocation &&
        ref.watch(showMapBackgroundOnDiveCardsProvider);
    // Read here, in build, so a style change rebuilds the row.
    final mapStyle = showMap
        ? ref.watch(settingsProvider.select((s) => s.mapStyle))
        : null;
    final colorAttribute = ref.watch(cardColorAttributeProvider);
    final attributeColor =
        colorAttribute != CardColorAttribute.none && photo == null && !showMap
        ? normalizeAndLerp(
            value: colorValue,
            min: minValueInList,
            max: maxValueInList,
            startColor: gradientStartColor ?? AppColors.attributeGradientLow,
            endColor: gradientEndColor ?? AppColors.attributeGradientHigh,
          )
        : null;

    // A host that passes every slot (the compact row) needs no card config.
    final needsConfig =
        _detailed ||
        titleField == null ||
        dateField == null ||
        stat1Field == null ||
        stat2Field == null;
    final config = needsConfig ? ref.watch(detailedCardConfigProvider) : null;
    DiveField slot(DiveField? passed, String slotId, DiveField fallback) {
      if (passed != null) return passed;
      for (final s in config?.slots ?? const []) {
        if (s.slotId == slotId) return s.field;
      }
      return fallback;
    }

    final titleSlot = slot(titleField, 'title', DiveField.siteName);
    final dateSlot = slot(dateField, 'date', DiveField.dateTime);
    final stat1Slot = slot(stat1Field, 'stat1', DiveField.maxDepth);
    final stat2Slot = slot(stat2Field, 'stat2', DiveField.runtime);

    String text(DiveField field, String Function() legacy, DiveField legacyOf) {
      if ((summary == null && fullDive == null) || field == legacyOf) {
        return legacy();
      }
      return field.formatValue(_slotValue(field, units), units);
    }

    final title = text(
      titleSlot,
      () => siteName ?? l10n.diveLog_listPage_unknownSite,
      DiveField.siteName,
    );
    final date = text(
      dateSlot,
      () => units.formatDateTime(dateTime, l10n: l10n),
      DiveField.dateTime,
    );

    EntityListStat stat(DiveField field) {
      final value = _slotValue(field, units);
      final formatted = field.formatValue(value, units);
      final icon = field.icon;
      return EntityListStat(
        icon: icon,
        // A missing value reads as absent, not as a figure.
        muted: value == null,
        text: icon != null
            ? formatted
            : '${field.localizedShortLabel(l10n)}: $formatted',
      );
    }

    final storedTypeIds = summary?.diveTypeIds ?? const <String>[];
    final typeLabels = [
      for (final id in diveTypeIdOrder?.call(storedTypeIds) ?? storedTypeIds)
        if (diveTypeListVisibilityPredicate?.call(id) ?? true)
          (diveTypeShortLabelResolver ?? Dive.diveTypeDisplayName)(id),
    ];
    final location = siteLocation ?? summary?.siteLocation;
    // A stored code with no country text to name draws no flag (#5001).
    final country = (siteCountry ?? summary?.siteCountry)?.trim();
    final countryCode = country == null || country.isEmpty
        ? null
        : siteCountryCode ?? summary?.siteCountryCode;
    final excluded =
        summary?.excludedFromStats == true ||
        summary?.excludedFromGasStats == true;
    final showSafety =
        (summary?.safetyFindingCount ?? 0) > 0 &&
        ref.watch(safetyReviewEnabledProvider);
    final extraFields = _detailed ? config!.extraFields : const <DiveField>[];

    return EntityListItem(
      featureId: 'dives',
      title: title,
      mode: mode,
      leading: EntityListLeading(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.s4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                // A planned dive holds no number, and the list passes its
                // position as a fallback, so the badge would show a number
                // that belongs to another dive (issue #2002).
                child: unfilledState != null
                    ? Icon(unfilledDiveIcon(unfilledState))
                    : Text('#$diveNumber', maxLines: 1),
              ),
            ),
            // Marks the open dive's row for tests. It sits inside the row,
            // so a tap that highlights the dive keeps everything down to the
            // InkWell and the splash it started (issue #3474).
            if (isHighlighted)
              const SizedBox.shrink(key: ValueKey('dive_row_highlight')),
          ],
        ),
      ),
      titleBadges: [
        // A plan or draft awaiting its computer data (#2002, #637).
        if (chipState != null) UnfilledDiveChip(state: chipState),
        if (isFavorite || summary?.isFavorite == true)
          const ExcludeSemantics(
            child: Icon(
              Icons.favorite,
              size: _favoriteSize,
              color: AppColors.favorite,
            ),
          ),
        // Why this dive is missing from the totals (#526, #1272).
        if (excluded)
          Tooltip(
            key: const Key('dive-excluded-badge'),
            message: summary!.excludedFromStats
                ? l10n.diveLog_badge_excludedFromStats
                : l10n.diveLog_badge_excludedFromGasStats,
            child: Icon(
              summary!.excludedFromStats
                  ? Icons.bar_chart_outlined
                  : Icons.local_gas_station_outlined,
              size: _badgeIconSize,
              color: theme.colorScheme.outline,
            ),
          ),
        if (showSafety)
          SafetyFindingBadge(
            count: summary!.safetyFindingCount,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        if ((rating ?? summary?.rating) case final r?)
          EntityListRating(rating: r.toDouble()),
      ],
      subtitle: location == null || location.isEmpty
          ? null
          : LocationWithFlag(
              section: FlagSection.dives,
              country: country,
              countryCode: countryCode,
              text: Text(
                location,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
      trailing: _detailed
          ? DiveRowTrailing(date: date, chart: _chart(ref))
          : Builder(
              builder: (context) => Text(
                date,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
      stats: [stat(stat1Slot), stat(stat2Slot)],
      statBadges: [
        if (typeLabels.isNotEmpty)
          DiveTypeBadgeRow(labels: typeLabels, dense: true),
        DiveModeBadge(mode: summary?.diveMode ?? DiveMode.oc, dense: true),
      ],
      footer: [
        if (_detailed && tags.isNotEmpty && config!.showTags)
          TagChips(tags: tags, maxTags: _maxTags),
        if (extraFields.isNotEmpty && (fullDive != null || summary != null))
          DiveRowExtraFields(
            fields: extraFields,
            valueOf: (field) => _slotValue(field, units),
            units: units,
          ),
      ],
      background: photo != null
          ? (context, content) =>
                DiveCardPhotoBackground(photo: photo, child: content)
          : showMap
          ? (context, content) => DiveMapBackground(
              tileUrl: diveMapTileUrl(
                siteLatitude!,
                siteLongitude!,
                _mapZoom,
                mapStyle!,
              ),
              child: content,
            )
          : null,
      fill: photo != null
          ? DiveCardPhotoScrim.textBase(theme.brightness)
          : showMap
          ? kDiveMapTextBase
          : attributeColor,
      isSelected: isHighlighted,
      isChecked: isChecked,
      isSelectionMode: isSelectionMode,
      onCheckedChanged: (_) => onTap?.call(),
      onTap: onTap,
      onDoubleTap: onDoubleTap,
      showDivider: showDivider,
      semanticsLabel: diveTileSemanticsLabel(
        context,
        unfilledState,
        diveNumber,
        siteName,
      ),
    );
  }

  /// The mini profile for a detailed row: the recorded samples, a faded
  /// estimate for a dive known to have none (#4112), or nothing while they
  /// load.
  Widget? _chart(WidgetRef ref) {
    // This dive's entry only: watching the whole map re-rendered every row
    // on every page load (#3506).
    final cached = ref.watch(
      batchProfileCacheProvider.select((cache) => cache[diveId]),
    );
    if (cached == null) {
      ref.read(diveProfileBatcherProvider).request(diveId);
      return null;
    }
    if (cached.isNotEmpty) {
      return Builder(
        builder: (context) => DiveListMiniProfile(
          diveId: diveId,
          profile: cached,
          height: DiveRowTrailing.chartSize.height,
          color: _accentOf(context),
        ),
      );
    }
    final estimate = EstimatedProfile.estimate(
      maxDepth: summary?.maxDepth,
      runtime: summary?.runtime,
      bottomTime: summary?.bottomTime,
    );
    if (estimate == null) return null;
    return Builder(
      builder: (context) => EstimatedProfileMiniChart(
        profile: estimate,
        height: DiveRowTrailing.chartSize.height,
        color: _accentOf(context),
      ),
    );
  }

  static Color _accentOf(BuildContext context) =>
      EntityListItemColors.of(context).accent;

  /// The value of [field] for a slot or an extra field: from the full dive
  /// when there is one, then the summary, then the constructor's values. The
  /// constructor's [duration] is either of runtime and bottom time, so it
  /// fills a slot only with neither (issue #3304).
  dynamic _slotValue(DiveField field, UnitFormatter units) {
    if (fullDive case final dive?) {
      return field.extractFromDive(
        dive,
        gasModel: units.settings.gasModel,
        diveTypeLabel: diveTypeLabelResolver,
      );
    }
    if (summary case final summary?) {
      return field.extractFromSummary(
        summary,
        diveTypeLabel: diveTypeLabelResolver,
      );
    }
    return switch (field) {
      DiveField.maxDepth => maxDepth,
      DiveField.bottomTime => duration,
      DiveField.runtime => duration,
      DiveField.waterTemp => waterTemp,
      DiveField.ratingStars => rating,
      DiveField.isFavorite => isFavorite,
      DiveField.siteName => siteName,
      DiveField.siteLocation => siteLocation,
      DiveField.dateTime => dateTime,
      _ => null,
    };
  }
}
