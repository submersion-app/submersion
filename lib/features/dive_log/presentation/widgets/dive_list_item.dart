import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/constants/dive_field.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart'
    show DiveListTile;
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart'
    show diveSurfaceIntervalsProvider;
import 'package:submersion/features/dive_log/presentation/providers/view_config_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_list_tile.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_dive_stat_line.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// Renders a single dive in a list according to the active [ListViewMode] and
/// card configuration, so every dive list honours the same display settings.
///
/// This is the single source of truth for "how a dive row looks": every list
/// of dives (the Dives tab, a trip's pages, search) draws its rows with it,
/// so they all honour the list settings (issue #506). The home page's Recent
/// dives panel is its own small table and does not.
class DiveListItem extends ConsumerStatefulWidget {
  /// Summary used for slot/field extraction (title, date, stats, extra fields).
  final DiveSummary summary;

  /// Full dive, when available, for fields not on [DiveSummary] (tanks, SAC,
  /// buddy, weights). Enables the detailed card's configurable extra fields.
  final Dive? fullDive;

  /// Whether this list hands over a [fullDive] when a card shows a field
  /// [DiveSummary] lacks. A list that never does leaves out the optional
  /// compact stats it would only ever show empty (issue #6240).
  final bool loadsFullDives;

  /// How many of the optional compact stats the list's rows show, as far as
  /// the list knows. A new row starts from it, so that it asks for a surface
  /// interval in its first frame: with no row asking, the whole-log query
  /// behind the intervals is dropped and runs again.
  final int optionalStatsShown;

  /// Display number for the leading badge (caller resolves any fallback).
  final int diveNumber;

  /// Value/range for attribute-based card coloring.
  final double? colorValue;
  final double? minValueInList;
  final double? maxValueInList;
  final Color? gradientStartColor;
  final Color? gradientEndColor;

  /// Card margin override (detailed tile only).
  final EdgeInsetsGeometry? margin;

  /// The card to draw, for a list with no view mode of its own to follow.
  /// Null follows the Dives list.
  final ListViewMode? viewMode;

  final VoidCallback? onTap;

  /// Selection / highlight state (defaults suit read-only lists like Recent).
  ///
  /// [isChecked] and [isHighlighted] are independent channels and may both be
  /// true at once: a dive can be in the bulk selection while also being the
  /// one open in the detail pane. Checked renders as a fill tint plus the
  /// leading checkbox; highlighted renders as a leading edge stripe.
  final bool isSelectionMode;
  final bool isChecked;
  final bool isHighlighted;

  /// Resolves a dive-type slug to its localized label (issue #643).
  ///
  /// Required rather than optional: every list that renders dives must build
  /// one via [watchDiveTypeLabelResolver], once above its item builder. Making
  /// it optional would let a new list silently fall back to English dive-type
  /// names, which is the bug #643 fixed.
  final DiveTypeLabelResolver diveTypeLabelResolver;

  /// Resolves a dive-type slug to its short-form abbreviation, for the
  /// compact and detailed cards' type-badge row (issue #1269 follow-up).
  /// Required for the same reason as [diveTypeLabelResolver]: a badge row
  /// falling back to English slugs under a non-English locale is the exact
  /// bug #643 fixed for the Dive Type slot.
  final DiveTypeLabelResolver diveTypeShortLabelResolver;

  /// Whether a dive-type slug's badge should appear in the compact and
  /// detailed cards' type-badge row (issue #1269 follow-up). Required for
  /// the same reason as the resolvers above.
  final DiveTypeListVisibilityPredicate diveTypeListVisibilityPredicate;

  /// Sorts each dive's type badges into the diver's own order of dive types
  /// (issue #5418). Required for the same reason as the resolvers above.
  final DiveTypeIdOrder diveTypeIdOrder;

  const DiveListItem({
    super.key,
    required this.summary,
    required this.diveNumber,
    required this.diveTypeLabelResolver,
    required this.diveTypeShortLabelResolver,
    required this.diveTypeListVisibilityPredicate,
    required this.diveTypeIdOrder,
    this.fullDive,
    this.loadsFullDives = true,
    this.optionalStatsShown = 0,
    this.colorValue,
    this.minValueInList,
    this.maxValueInList,
    this.gradientStartColor,
    this.gradientEndColor,
    this.margin,
    this.viewMode,
    this.onTap,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.isHighlighted = false,
  });

  @override
  ConsumerState<DiveListItem> createState() => _DiveListItemState();
}

class _DiveListItemState extends ConsumerState<DiveListItem> {
  /// How many of the optional compact stats this row has room for.
  late int _optionalStatsShown = widget.optionalStatsShown;

  /// Keeps the count of [optional] stats on show. Only the surface interval
  /// lookup reads it, so the row rebuilds only when that one comes or goes.
  /// Lets the notification through to the list.
  bool _onOptionalStatsShown(int count, List<DiveField> optional) {
    bool showsInterval() =>
        optional.take(_optionalStatsShown).contains(DiveField.surfaceInterval);
    final before = showsInterval();
    _optionalStatsShown = count;
    if (showsInterval() != before) setState(() {});
    return false;
  }

  static DiveField _slotField(
    List<CardSlotConfig> slots,
    String slotId,
    DiveField defaultField,
  ) {
    for (final slot in slots) {
      if (slot.slotId == slotId) return slot.field;
    }
    return defaultField;
  }

  /// The field of an optional compact slot, or null when it is empty or this
  /// list cannot read it.
  DiveField? _optionalField(CardViewConfig config, String slotId) {
    final field = config.fieldOf(slotId);
    return widget.loadsFullDives || DiveField.summaryFields.contains(field)
        ? field
        : null;
  }

  /// The full dive carrying the surface interval the dive page shows, when the
  /// card shows Surface Interval among [fields] and nothing is stored:
  /// the gap from the previous dive, from the same whole-log map the dive
  /// table reads (issue #5999 follow-up). Any other card leaves the map
  /// unread, so it costs a list nothing.
  Dive? _withSurfaceInterval(Iterable<DiveField> fields) {
    final dive = widget.fullDive;
    if (dive == null ||
        dive.surfaceInterval != null ||
        !fields.contains(DiveField.surfaceInterval)) {
      return dive;
    }
    final interval = ref.watch(
      diveSurfaceIntervalsProvider.select((a) => a.value?[dive.id]),
    );
    return interval == null ? dive : dive.copyWith(surfaceInterval: interval);
  }

  @override
  Widget build(BuildContext context) {
    final ListViewMode viewMode =
        widget.viewMode ?? ref.watch(diveListViewModeProvider);

    final summary = widget.summary;
    final duration = summary.runtime ?? summary.bottomTime;

    switch (viewMode) {
      case ListViewMode.compact:
        final config = ref.watch(compactCardConfigProvider);
        final slots = config.slots;
        final stat3 = _optionalField(config, CardViewConfig.stat3SlotId);
        final stat4 = _optionalField(config, CardViewConfig.stat4SlotId);
        final optional = [?stat3, ?stat4];
        final cardDive = _withSurfaceInterval([
          for (final slot in slots)
            if (!CardViewConfig.optionalSlotIds.contains(slot.slotId))
              slot.field,
          ...optional.take(_optionalStatsShown),
        ]);
        final tile = CompactDiveListTile(
          diveId: summary.id,
          diveNumber: widget.diveNumber,
          dateTime: summary.dateTime,
          siteName: summary.siteName,
          siteCountry: summary.siteCountry,
          siteCountryCode: summary.siteCountryCode,
          maxDepth: summary.maxDepth,
          duration: duration,
          isSelectionMode: widget.isSelectionMode,
          isChecked: widget.isChecked,
          isHighlighted: widget.isHighlighted,
          colorValue: widget.colorValue,
          minValueInList: widget.minValueInList,
          maxValueInList: widget.maxValueInList,
          gradientStartColor: widget.gradientStartColor,
          gradientEndColor: widget.gradientEndColor,
          summary: summary,
          fullDive: cardDive,
          titleField: _slotField(slots, 'title', DiveField.siteName),
          dateField: _slotField(slots, 'date', DiveField.dateTime),
          stat1Field: _slotField(slots, 'stat1', DiveField.maxDepth),
          stat2Field: _slotField(slots, 'stat2', DiveField.runtime),
          stat3Field: stat3,
          stat4Field: stat4,
          diveTypeLabelResolver: widget.diveTypeLabelResolver,
          diveTypeShortLabelResolver: widget.diveTypeShortLabelResolver,
          diveTypeListVisibilityPredicate:
              widget.diveTypeListVisibilityPredicate,
          diveTypeIdOrder: widget.diveTypeIdOrder,
          onTap: widget.onTap,
        );
        return optional.isEmpty
            ? tile
            : NotificationListener<CompactOptionalStatsShown>(
                onNotification: (shown) =>
                    _onOptionalStatsShown(shown.count, optional),
                child: tile,
              );
      case ListViewMode.detailed:
      case ListViewMode.dense:
      case ListViewMode.table:
        // DiveListTile draws the detailed card config in every one of these
        // modes.
        final config = ref.watch(detailedCardConfigProvider);
        final cardDive = _withSurfaceInterval([
          for (final slot in config.slots) slot.field,
          ...config.extraFields,
        ]);
        return DiveListTile(
          diveId: summary.id,
          diveNumber: widget.diveNumber,
          dateTime: summary.dateTime,
          siteName: summary.siteName,
          siteLocation: summary.siteLocation,
          siteCountry: summary.siteCountry,
          siteCountryCode: summary.siteCountryCode,
          maxDepth: summary.maxDepth,
          duration: duration,
          waterTemp: summary.waterTemp,
          rating: summary.rating,
          isFavorite: summary.isFavorite,
          tags: summary.tags,
          isSelectionMode: widget.isSelectionMode,
          isChecked: widget.isChecked,
          isHighlighted: widget.isHighlighted,
          colorValue: widget.colorValue,
          minValueInList: widget.minValueInList,
          maxValueInList: widget.maxValueInList,
          gradientStartColor: widget.gradientStartColor,
          gradientEndColor: widget.gradientEndColor,
          siteLatitude: summary.siteLatitude,
          siteLongitude: summary.siteLongitude,
          margin: widget.margin,
          onTap: widget.onTap,
          summary: summary,
          fullDive: cardDive,
          diveTypeLabelResolver: widget.diveTypeLabelResolver,
          diveTypeShortLabelResolver: widget.diveTypeShortLabelResolver,
          diveTypeListVisibilityPredicate:
              widget.diveTypeListVisibilityPredicate,
          diveTypeIdOrder: widget.diveTypeIdOrder,
        );
    }
  }
}
