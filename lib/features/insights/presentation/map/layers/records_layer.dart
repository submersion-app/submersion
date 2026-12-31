import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Records and extremes layer's id in the catalogue.
const String kRecordsLayerId = 'records';

/// Where a flag's label sits in its marker box: the marker is above right
/// of the site, so the label hugs the box's bottom left, beside the site.
const Alignment _labelInBox = Alignment.bottomLeft;

/// A flag at the site of each record dive: the Records page's seven, and
/// the northernmost, southernmost and highest-altitude dive (issue #6086).
class RecordsLayer extends InsightsMapLayer {
  const RecordsLayer();

  @override
  String get id => kRecordsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 40;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_records;

  @override
  Widget buildMapLayer(BuildContext context) => const _RecordsMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _RecordsLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _RecordsCard(flagKey: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapRecordEntriesProvider),
    (entries) => groupRecordFlags(entries).flags.map((f) => f.position),
  );
}

class _RecordsMapLayer extends ConsumerWidget {
  const _RecordsMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(mapRecordEntriesProvider).value;
    if (entries == null || entries.isEmpty) return const SizedBox.shrink();
    final flags = groupRecordFlags(entries).flags;
    if (flags.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final byKey = {for (final f in flags) f.key: f};
    // A flag's box follows the diver's text size, so the marks are made
    // again when that changes.
    final extent = MapLabelMark.extentFor(MediaQuery.textScalerOf(context));

    String text(MapRecordFlag flag) {
      final first = mapRecordFlagText(flag.entries.first, l10n, units);
      final more = flag.entries.length - 1;
      return more == 0
          ? first
          : '$first ${l10n.insights_map_record_more(more)}';
    }

    String semantics(MapRecordFlag flag) => l10n.insights_map_semantics_mark(
      l10n.insights_map_layer_records,
      mapListJoin(l10n, [
        for (final e in flag.entries) mapRecordFlagText(e, l10n, units),
        ?flag.entries.first.siteName,
      ]),
    );

    return ClusteredMarksLayer(
      identity: (entries, l10n, units, extent),
      placement: MapMarkSlot.records,
      clusterSize: extent,
      marks: [
        for (final flag in flags)
          MapMarkSpec(
            key: flag.key,
            point: flag.position,
            size: extent,
            child: _FlagMark(
              flagKey: flag.key,
              text: text(flag),
              semanticsLabel: semantics(flag),
            ),
          ),
      ],
      clusterBuilder: (context, keys) {
        final count = keys.fold<int>(
          0,
          (n, key) => n + (byKey[key]?.entries.length ?? 0),
        );
        final label = l10n.insights_map_cluster_records(count);
        return MapLabelMark(
          text: label,
          color: MapDataColors.records,
          alignment: _labelInBox,
          semanticsLabel: l10n.insights_map_semantics_mark(
            l10n.insights_map_layer_records,
            label,
          ),
        );
      },
    );
  }
}

/// One flag, watching only whether it is the selected one.
class _FlagMark extends ConsumerWidget {
  const _FlagMark({
    required this.flagKey,
    required this.text,
    required this.semanticsLabel,
  });

  final String flagKey;
  final String text;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapLabelMark(
    key: ValueKey('record_flag_$flagKey'),
    text: text,
    color: MapDataColors.records,
    alignment: _labelInBox,
    selected: ref.watch(isMapItemSelected(kRecordsLayerId, flagKey)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kRecordsLayerId, flagKey),
  );
}

class _RecordsCard extends ConsumerWidget {
  const _RecordsCard({required this.flagKey});

  final String flagKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapRecordEntriesProvider);
    final flag = async.value == null
        ? null
        : groupRecordFlags(
            async.requireValue,
          ).flags.where((f) => f.key == flagKey).firstOrNull;
    if (flag == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return MapRecordCard(
      title: flag.entries.first.siteName ?? l10n.insights_records_unknownSite,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in flag.entries)
            InkWell(
              key: ValueKey('record_row_${e.kind.name}'),
              onTap: () => context.push('/dives/${e.diveId}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mapRecordTitle(e.kind, l10n),
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            [
                              if (e.diveNumber != null)
                                l10n.insights_records_diveNumber(e.diveNumber!),
                              units.formatDate(e.date),
                            ].join(' \u2022 '),
                            style: muted,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (mapRecordValue(e, l10n, units) case final value?) ...[
                      const SizedBox(width: Spacing.s8),
                      Text(value, style: theme.textTheme.labelLarge),
                    ],
                    const SizedBox(width: Spacing.s4),
                    Icon(
                      Icons.chevron_right,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RecordsLegend extends ConsumerWidget {
  const _RecordsLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_records;
    return MapLegendBlock.async<List<MapRecordEntry>>(
      title: title,
      value: ref.watch(mapRecordEntriesProvider),
      isEmpty: (entries) => entries.isEmpty,
      // The records come from the Records page's provider, so a failure
      // there is retried with the layer's own read.
      onRetry: () {
        ref.invalidate(filteredDiveRecordsProvider);
        ref.invalidate(mapRecordEntriesProvider);
      },
      data: (entries) {
        final grouped = groupRecordFlags(entries);
        final placed = entries.length - grouped.offMap.length;
        return MapLegendBlock(
          title: title,
          rows: [
            if (placed > 0)
              (
                const ExcludeSemantics(child: _FlagSwatch()),
                l10n.insights_map_cluster_records(placed),
              ),
          ],
          notes: [
            if (grouped.offMap.isNotEmpty)
              l10n.insights_map_legend_recordsOffMap(
                mapListJoin(l10n, [
                  for (final kind in grouped.offMap)
                    mapRecordShortName(kind, l10n),
                ]),
              ),
          ],
        );
      },
    );
  }
}

/// A flag without its text, for the legend.
class _FlagSwatch extends StatelessWidget {
  const _FlagSwatch();

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 12,
    decoration: BoxDecoration(
      color: MapDataColors.records,
      borderRadius: BorderRadius.circular(Radii.r2),
      border: Border.all(color: MapDataColors.outline),
    ),
  );
}
