import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/profile_temperature_stats.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_title.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_locations_map.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_mode_badge.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_type_badge_row.dart';
import 'package:submersion/features/dive_log/presentation/widgets/header_map_backdrop.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_log/presentation/formatters/dive_type_label_resolver.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/ink_centered_text_style.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/features/shared_library/presentation/widgets/library_site_badge.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/media/presentation/widgets/cover_editor.dart';

/// A dive's hero header: map backdrop, number badge, name and site, entry and
/// exit times, rating/mode/type badges, and the depth, runtime, bottom-time
/// and water-temperature stat row.
///
/// Shared by DiveDetailPage and the CNS/OTU readout. The detail page passes
/// its per-source stat values, its data-quality chip ([belowTitle]) and a
/// site link ([onSiteTap]); the readout passes none of them and gets a purely
/// decorative header for the dive its load is projected from.
class DiveHeroHeader extends ConsumerWidget {
  final Dive dive;
  final UnitFormatter units;

  /// Max depth to show in place of the dive's own (a viewed source's).
  final double? maxDepth;

  /// Water temperature to show in place of the dive's own. Like the dive's
  /// own, it is the minimum the computer logged, and is labelled so.
  final double? waterTemp;

  /// The profile's average and warmest temperature, shown under the minimum
  /// (issue #5273), and its coldest, shown as the minimum when the dive
  /// stores none. Null shows the stored minimum alone.
  final ProfileTemperatureStats? profileTemperatures;

  /// Runtime text in place of [formatRuntime] of the dive.
  final String? runtimeText;

  /// Bottom-time text in place of [formatBottomTime] of the dive.
  final String? bottomTimeText;

  /// Shown under the dive's name, above the site lines.
  final Widget? belowTitle;

  /// Opens the dive's site. When set and the header has a map, the whole
  /// card is a button; when null the map is purely decorative.
  final VoidCallback? onSiteTap;

  /// Drawn at the top right of the card, after the rating and badges, such
  /// as the header card's pencil on a dive page that offers editing. Every
  /// other card's pencil sits at the far right of its title row, so this one
  /// does too rather than following the name (issue #4888).
  final Widget? trailing;

  /// The size [trailing] takes; [Size.zero] while it draws nothing. It is
  /// laid over the card's corner, so the rating/mode row keeps its width at
  /// its end, clear of the rating and mode badge. Only the width: keeping
  /// its height as well would make that row taller than its text and the
  /// card grow on unlock. The type badges start below the row and its gap,
  /// under the trailing widget, which is no taller than a title's line.
  final Size trailingSize;

  const DiveHeroHeader({
    required this.dive,
    required this.units,
    this.maxDepth,
    this.waterTemp,
    this.profileTemperatures,
    this.runtimeText,
    this.bottomTimeText,
    this.belowTitle,
    this.onSiteTap,
    this.trailing,
    this.trailingSize = Size.zero,
    super.key,
  });

  /// The runtime the dive measured, '--' when it measured none.
  static String formatRuntime(Dive dive) {
    final runtime = dive.measuredRuntime;
    return runtime != null ? '${runtime.inMinutes} min' : '--';
  }

  /// The dive's stored bottom time.
  static String formatBottomTime(Dive dive) =>
      formatBottomTimeSeconds(dive.bottomTime?.inSeconds);

  /// Bottom time from a seconds count, '--' when unknown.
  static String formatBottomTimeSeconds(int? seconds) =>
      seconds != null ? '${seconds ~/ 60} min' : '--';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entryLoc = dive.entryLocation;
    final exitLoc = dive.exitLocation;
    final siteLoc = dive.site?.location;
    final hasGps = entryLoc != null || exitLoc != null;
    final hasLocation = siteLoc != null || hasGps;
    final colorScheme = Theme.of(context).colorScheme;
    final cardColor = Theme.of(context).cardColor;
    final trailing = this.trailing;
    final diveTypesById = {
      for (final t
          in ref.watch(diveTypesProvider).value ?? const <DiveTypeEntity>[])
        t.id: t,
    };
    // A type absent from diveTypesById (not yet loaded, or deleted out from
    // under a still-referencing dive) stays shown -- unknown is not the same
    // as explicitly hidden.
    // In the diver's own order of dive types (issue #5418), display only.
    final visibleHeaderTypeIds = watchDiveTypeIdOrder(ref)(
      dive.diveTypeIds.where(
        (id) => diveTypesById[id]?.showInDetailHeader ?? true,
      ),
    );

    final content = Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, headerConstraints) {
              // Scales with the header's own width instead of a flat cap, so
              // a wide detail pane can spell out more type badges before
              // collapsing to "+N" while a narrow one still reserves enough
              // room for the site name/dates column on the left.
              final badgeMaxWidth = (headerConstraints.maxWidth * 0.35).clamp(
                120.0,
                280.0,
              );
              final header = Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: colorScheme.primaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '#${dive.diveNumber ?? '-'}',
                          maxLines: 1,
                          style: TextStyle(
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.bold,
                            // Pin the pre-scale size (CircleAvatar's implicit
                            // titleMedium default) so FittedBox scales from a
                            // theme-independent baseline.
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                diveTitle(context, dive),
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                            // A shared site library site wears its badge beside the
                            // name it shows as (issue #2567).
                            if (dive.effectiveName == null && dive.site != null)
                              LibrarySiteBadge(site: dive.site!),
                          ],
                        ),
                        ?belowTitle,
                        if (dive.effectiveName != null && dive.site != null)
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  dive.site!.name,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                              LibrarySiteBadge(site: dive.site!),
                            ],
                          ),
                        if (dive.site?.locationString.isNotEmpty == true)
                          LocationWithFlag(
                            section: FlagSection.dives,
                            country: dive.site!.country,
                            countryCode: dive.site!.countryCode,
                            text: Text(
                              dive.site!.locationString,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                        Text(
                          '${context.l10n.diveLog_detail_label_entry} ${units.formatDateTimeBullet(dive.effectiveEntryTime)}',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                        if (dive.exitTime != null)
                          Text(
                            '${context.l10n.diveLog_detail_label_exit} ${units.formatDateTimeBullet(dive.exitTime!)}',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          if (dive.rating != null) ...[
                            ExcludeSemantics(
                              child: Icon(
                                Icons.star,
                                color: Colors.amber.shade600,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${dive.rating}',
                              // Same ink-centering fix as DiveModeBadge: without
                              // it this number's default line leading isn't
                              // split evenly around its own glyph, so it
                              // doesn't sit on the same visual line as the star
                              // icon next to it.
                              style: Theme.of(
                                context,
                              ).textTheme.titleMedium?.inkCentered,
                              textHeightBehavior: inkCenteredTextHeightBehavior,
                            ),
                            const SizedBox(width: 8),
                          ],
                          DiveModeBadge(mode: dive.diveMode),
                          // Keeps the trailing widget's room at the end of
                          // this row, where it is laid over the card's top
                          // right corner (see below), so the two never
                          // collide and only this row gives up width.
                          if (trailing != null && trailingSize.width > 0)
                            SizedBox(width: trailingSize.width),
                        ],
                      ),
                      if (visibleHeaderTypeIds.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        // Capped rather than left unbounded: Row hands a
                        // non-flex child unbounded width, which would let a
                        // long run of type badges grow without limit instead of
                        // wrapping under the rating/mode row. The cap itself
                        // scales with the header's width (see badgeMaxWidth)
                        // rather than a flat constant.
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: badgeMaxWidth),
                          child: DiveTypeBadgeRow(
                            labels: [
                              for (final typeId in visibleHeaderTypeIds)
                                diveTypeShortLabel(
                                  context.l10n,
                                  typeId,
                                  typesById: diveTypesById,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              );
              if (trailing == null) return header;
              // Pinned to the top right like every other card's pencil,
              // whatever the name's length and however the columns below it
              // are centred. Laid over the header rather than given a column
              // of its own, so the text lines keep their width (issue #4888).
              return Stack(
                children: [
                  header,
                  // At the end, where the row keeps its room: the left in
                  // a right-to-left language.
                  PositionedDirectional(top: 0, end: 0, child: trailing),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            // Top-aligned: the temperature column can run a line or two
            // longer than the others.
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statItem(
                context,
                Icons.arrow_downward,
                units.formatDepth(maxDepth ?? dive.maxDepth),
                context.l10n.diveLog_detail_stat_maxDepth,
              ),
              _statItem(
                context,
                Icons.timelapse,
                runtimeText ?? formatRuntime(dive),
                context.l10n.diveLog_detail_stat_runtime,
              ),
              _statItem(
                context,
                Icons.timer,
                bottomTimeText ?? formatBottomTime(dive),
                context.l10n.diveLog_detail_stat_bottomTime,
              ),
              _statItem(
                context,
                Icons.thermostat,
                units.formatTemperature(
                  waterTemp ?? dive.waterTemp ?? profileTemperatures?.minimum,
                ),
                context.l10n.diveLog_detail_stat_minWaterTemp,
                details: [
                  if (profileTemperatures case final temps?) ...[
                    context.l10n.diveLog_detail_stat_avgTempValue(
                      units.formatTemperature(temps.average),
                    ),
                    context.l10n.diveLog_detail_stat_maxTempValue(
                      units.formatTemperature(temps.maximum),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );

    // The photo the diver chose to stand for the dive (issue #2023), a band
    // across the top of the card above the stats; the map stays behind them.
    final cover = watchShownCover<Dive>(
      ref,
      context,
      owner: CoverOwner.dive,
      ownerId: dive.id,
      storedId: dive.coverMediaId,
      field: diveCoverField,
    );
    Widget withCover(Widget body) => cover == null
        ? body
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              CoverBand(
                item: cover,
                onTap: () => openCoverPhoto(context, cover),
              ),
              body,
            ],
          );

    if (!hasLocation) {
      return Card(clipBehavior: Clip.antiAlias, child: withCover(content));
    }

    final LatLng mapCenter = entryLoc != null
        ? LatLng(entryLoc.latitude, entryLoc.longitude)
        : exitLoc != null
        ? LatLng(exitLoc.latitude, exitLoc.longitude)
        : LatLng(siteLoc!.latitude, siteLoc.longitude);

    final mapped = Stack(
      children: [
        // Map background (decorative, non-interactive), faded into the
        // card toward the bottom.
        Positioned.fill(
          child: HeaderMapBackdrop(
            fadeColor: cardColor,
            child: DiveLocationsMap(
              entry: entryLoc,
              exit: exitLoc,
              site: hasGps ? null : siteLoc,
              interactive: false,
              initialCenter: mapCenter,
              initialZoom: 12.0,
            ),
          ),
        ),
        // Content
        content,
      ],
    );

    final onTap = onSiteTap;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: withCover(
        onTap == null
            ? mapped
            : Semantics(
                button: true,
                label:
                    '${context.l10n.diveLog_detail_viewSite} '
                    '${dive.site?.name ?? ''}',
                child: InkWell(onTap: onTap, child: mapped),
              ),
      ),
    );
  }

  /// One stat column: icon, value, label, then any [details] in smaller
  /// type. Each column takes an equal share of the row and wraps its text,
  /// so a long label in another language or unit stays inside its share at
  /// a phone's width rather than overflowing the card.
  Widget _statItem(
    BuildContext context,
    IconData icon,
    String value,
    String label, {
    List<String> details = const [],
  }) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Expanded(
      child: Column(
        children: [
          ExcludeSemantics(child: Icon(icon, color: theme.colorScheme.primary)),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
            textAlign: TextAlign.center,
          ),
          for (final detail in details)
            Text(
              detail,
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
              textAlign: TextAlign.center,
            ),
        ],
      ),
    );
  }
}
