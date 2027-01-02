import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_place_records.dart';
import 'package:submersion/features/insights/domain/map/site_map_scales.dart';
import 'package:submersion/features/insights/presentation/formatters/map_place_labels.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_option_rows.dart';
import 'package:submersion/features/insights/presentation/map/map_layer_option.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Dive centres layer's id in the catalogue.
const String kDiveCentresLayerId = 'diveCentres';

/// The smallest and largest a centre's mark is drawn (the radius of the
/// square it sits in), and its size when every mark is the same.
const double _minRadius = 9;
const double _maxRadius = 18;
const double _sameSize = 22;

/// A house at each dive centre (issue #6306), sized by the dives made from
/// it or the gas filled at it. Gas fills live here: a fill has no place of
/// its own, only the centre it names.
class DiveCentresLayer extends InsightsMapLayer {
  const DiveCentresLayer();

  @override
  String get id => kDiveCentresLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.places;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 33;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_diveCentres;

  @override
  List<MapLayerOption<dynamic>> get savedOptions => [
    MapLayerOption.choice(
      'sizeBy',
      mapCentreSizeByProvider,
      MapCentreSizeBy.values,
      MapCentreSizeBy.dives,
    ),
  ];

  @override
  Widget buildMapLayer(BuildContext context) => const _DiveCentresMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const _DiveCentresOptions();

  @override
  Widget buildLegend(BuildContext context) => const _DiveCentresLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _DiveCentreCard(centreId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapDiveCentresProvider),
    (data) => data.centres.map((c) => c.position),
  );
}

/// The side of the square a centre's mark is drawn in: its area follows
/// the value, as a site's bubble does, and a centre with nothing there
/// keeps the smallest.
double _markSize(MapDiveCentre centre, MapCentreSizeBy by, double maxValue) =>
    by == MapCentreSizeBy.same
    ? _sameSize
    : 2 *
          bubbleRadius(
            centre.sizeValue(by),
            maxValue,
            min: _minRadius,
            max: _maxRadius,
            cap: _maxRadius,
          );

class _DiveCentresOptions extends ConsumerWidget {
  const _DiveCentresOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        0,
        Spacing.s16,
        Spacing.s4,
      ),
      child: sitesOptionField(
        context,
        l10n.insights_map_sizeBy,
        DropdownButton<MapCentreSizeBy>(
          key: const ValueKey('insights_map_centreSizeBy'),
          isExpanded: true,
          isDense: true,
          style: textTheme.bodyMedium,
          value: ref.watch(mapCentreSizeByProvider),
          items: [
            for (final by in MapCentreSizeBy.values)
              DropdownMenuItem(
                value: by,
                child: Text(
                  centreSizeByLabel(l10n, by),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (by) {
            if (by == null) return;
            ref.read(mapCentreSizeByProvider.notifier).state = by;
          },
        ),
      ),
    );
  }
}

class _DiveCentresMapLayer extends ConsumerWidget {
  const _DiveCentresMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final centres = ref.watch(mapDiveCentresProvider).value?.centres;
    if (centres == null || centres.isEmpty) return const SizedBox.shrink();
    final by = ref.watch(mapCentreSizeByProvider);
    final l10n = context.l10n;
    final maxValue = centres.fold<double>(
      0,
      (m, c) => math.max(m, c.sizeValue(by)),
    );

    String semantics(String what) => l10n.insights_map_semantics_mark(
      l10n.insights_map_layer_diveCentres,
      what,
    );

    return ClusteredMarksLayer(
      identity: (centres, by, l10n),
      clusterSize: Size.square(MapMark.extentFor(_sameSize)),
      marks: [
        for (final centre in centres)
          MapMarkSpec(
            key: centre.id,
            point: centre.position,
            size: Size.square(
              MapMark.extentFor(_markSize(centre, by, maxValue)),
            ),
            child: _DiveCentreMark(
              centre: centre,
              size: _markSize(centre, by, maxValue),
              semanticsLabel: semantics(centre.name),
            ),
          ),
      ],
      clusterBuilder: (context, keys) => MapMark(
        shape: MapMarkShape.pentagon,
        color: MapDataColors.diveCentres,
        size: _sameSize,
        label: mapMarkCount(l10n, keys.length),
        semanticsLabel: semantics(
          l10n.insights_map_legend_centres(keys.length),
        ),
      ),
    );
  }
}

/// One centre's house, watching only whether it is the selected one.
class _DiveCentreMark extends ConsumerWidget {
  const _DiveCentreMark({
    required this.centre,
    required this.size,
    required this.semanticsLabel,
  });

  final MapDiveCentre centre;
  final double size;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('centre_mark_${centre.id}'),
    shape: MapMarkShape.pentagon,
    color: MapDataColors.diveCentres,
    size: size,
    selected: ref.watch(isMapItemSelected(kDiveCentresLayerId, centre.id)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kDiveCentresLayerId, centre.id),
  );
}

class _DiveCentreCard extends ConsumerWidget {
  const _DiveCentreCard({required this.centreId});

  final String centreId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapDiveCentresProvider);
    final centre = async.value?.centres
        .where((c) => c.id == centreId)
        .firstOrNull;
    if (centre == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final first = centre.firstDive, last = centre.lastDive;
    return MapRecordCard(
      title: centre.name,
      facts: [
        if (centre.dives > 0 && first != null && last != null)
          l10n.insights_map_card_divesYears(
            l10n.insights_map_card_dives(centre.dives),
            first.year == last.year
                ? '${first.year}'
                : l10n.insights_map_card_yearRange(
                    '${first.year}',
                    '${last.year}',
                  ),
          ),
        if (centre.fills > 0)
          l10n.insights_map_card_fillsByMix(
            l10n.insights_map_card_fills(centre.fills),
            mapListJoin(l10n, [
              for (final (mix, count) in centre.mixesMostFirst)
                fillMixCount(l10n, mix, count),
            ]),
          ),
      ],
      actions: [
        TextButton(
          onPressed: () => context.push('/dive-centers/${centre.id}'),
          child: Text(l10n.insights_map_card_openCentre),
        ),
        // With no dive counted there is no list to open.
        if (centre.dives > 0)
          TextButton(
            onPressed: () => openMapDives(
              context,
              ref,
              chart: l10n.insights_map_layer_diveCentres,
              row: centre.name,
              load: (repository, diverId, scope) =>
                  repository.getMapDiveCentreDiveIds(
                    centreId: centre.id,
                    diverId: diverId,
                    filter: scope,
                  ),
            ),
            child: Text(l10n.insights_chart_viewDives),
          ),
      ],
    );
  }
}

class _DiveCentresLegend extends ConsumerWidget {
  const _DiveCentresLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_diveCentres;
    final by = ref.watch(mapCentreSizeByProvider);
    return MapLegendBlock.async<MapDiveCentres>(
      title: title,
      value: ref.watch(mapDiveCentresProvider),
      // Sized by gas fills, fills the layer could not place are something
      // to say even with no centre to draw: "None" would hide them.
      isEmpty: (data) =>
          data.centres.isEmpty &&
          data.noPosition == 0 &&
          !(by == MapCentreSizeBy.fills &&
              (data.fillsNoCentre > 0 || data.hasPassportFills)),
      onRetry: () => ref.invalidate(mapDiveCentresProvider),
      data: (data) => MapLegendBlock(
        title: title,
        rows: [
          if (data.centres.isNotEmpty)
            (
              const ExcludeSemantics(
                child: MapMark(
                  shape: MapMarkShape.pentagon,
                  color: MapDataColors.diveCentres,
                  size: 16,
                  semanticsLabel: '',
                ),
              ),
              l10n.insights_map_legend_centres(data.centres.length),
            ),
        ],
        notes: [
          if (data.centres.isNotEmpty)
            ?switch (by) {
              MapCentreSizeBy.dives => l10n.insights_map_legend_centreSizeDives,
              MapCentreSizeBy.fills => l10n.insights_map_legend_centreSizeFills,
              MapCentreSizeBy.same => null,
            },
          if (data.noPosition > 0)
            l10n.insights_map_legend_centresNoPosition(data.noPosition),
          // What Gas fills leaves out, said only while it is what is drawn.
          if (by == MapCentreSizeBy.fills) ...[
            if (data.fillsNoCentre > 0)
              l10n.insights_map_legend_fillsNoCentre(data.fillsNoCentre),
            if (data.hasPassportFills) l10n.insights_map_legend_passportFills,
          ],
        ],
      ),
    );
  }
}
