import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_record_providers.dart';
import 'package:submersion/features/maps/presentation/widgets/map_track_style.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Entry and exit points layer's id in the catalogue.
const String kEntryExitLayerId = 'entryExit';

/// The zoom from which exits and drift lines are drawn. Below it a drift of
/// a few hundred metres is a pixel or two and the exit sits on its entry.
const double kDriftMinZoom = 13;

/// A triangle's size, and a drift line's width as the dive page draws it.
const double _markSize = 18;
const double _driftWidth = 3;

/// Where each dive started and ended, from its dive computer's GPS fixes,
/// with a dotted line for the drift between them (issue #6086).
class EntryExitLayer extends InsightsMapLayer {
  const EntryExitLayer();

  @override
  String get id => kEntryExitLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 38;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_entryExit;

  @override
  Widget buildMapLayer(BuildContext context) => const _EntryExitMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _EntryExitLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _FixCard(diveId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapDiveFixesProvider),
    (data) => data.fixes.map((f) => f.anchor),
  );
}

class _EntryExitMapLayer extends ConsumerWidget {
  const _EntryExitMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixes = ref.watch(mapDiveFixesProvider).value?.fixes;
    if (fixes == null || fixes.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final showDrift = MapCamera.of(context).zoom >= kDriftMinZoom;
    final extent = Size.square(MapMark.extentFor(_markSize));
    final drifting = showDrift
        ? [
            for (final f in fixes)
              if (f.entry != null && f.exit != null) f,
          ]
        : const <MapDiveFix>[];

    String label(MapDiveFix fix) => l10n.insights_map_semantics_mark(
      l10n.insights_map_layer_entryExit,
      [
        if (fix.diveNumber != null)
          l10n.insights_records_diveNumber(fix.diveNumber!),
        units.formatDate(fix.date),
        ?fix.siteName,
      ].join(', '),
    );

    return Stack(
      children: [
        if (drifting.isNotEmpty)
          PolylineLayer(
            key: const ValueKey('entry_exit_drift_lines'),
            polylines: [
              for (final f in drifting)
                MapTrackStyle.line(
                  points: [f.entry!, f.exit!],
                  strokeWidth: _driftWidth,
                  color: MapTrackColors.driftLine,
                  edge: MapTrackEdge.light,
                  pattern: const StrokePattern.dotted(spacingFactor: 2),
                ),
            ],
          ),
        if (drifting.isNotEmpty)
          MarkerLayer(
            key: const ValueKey('entry_exit_exits'),
            markers: [
              for (final f in drifting)
                Marker(
                  key: ValueKey('exit_${f.diveId}'),
                  point: f.exit!,
                  width: extent.width,
                  height: extent.height,
                  child: _FixMark(
                    diveId: f.diveId,
                    shape: MapMarkShape.triangleUp,
                    semanticsLabel: label(f),
                  ),
                ),
            ],
          ),
        ClusteredMarksLayer(
          // The marks depend on the fixes, the language and the date format.
          identity: (fixes, l10n, units),
          marks: [
            for (final f in fixes)
              MapMarkSpec(
                key: f.diveId,
                point: f.anchor,
                size: extent,
                child: _FixMark(
                  diveId: f.diveId,
                  shape: f.entry != null
                      ? MapMarkShape.triangleDown
                      : MapMarkShape.triangleUp,
                  semanticsLabel: label(f),
                ),
              ),
          ],
          clusterSize: extent,
          clusterBuilder: (context, keys) => MapMark(
            shape: MapMarkShape.triangleDown,
            color: MapDataColors.entryExit,
            size: _markSize,
            label: '${keys.length}',
            semanticsLabel: l10n.insights_map_semantics_mark(
              l10n.insights_map_layer_entryExit,
              l10n.insights_map_semantics_area(keys.length),
            ),
          ),
        ),
      ],
    );
  }
}

/// One fix's triangle, watching only whether its own dive is selected.
class _FixMark extends ConsumerWidget {
  const _FixMark({
    required this.diveId,
    required this.shape,
    required this.semanticsLabel,
  });

  final String diveId;
  final MapMarkShape shape;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('fix_mark_${shape.name}_$diveId'),
    shape: shape,
    color: MapDataColors.entryExit,
    size: _markSize,
    selected: ref.watch(isMapItemSelected(kEntryExitLayerId, diveId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kEntryExitLayerId, diveId),
  );
}

class _FixCard extends ConsumerWidget {
  const _FixCard({required this.diveId});

  final String diveId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapDiveFixesProvider);
    final fix = async.value?.fixes.where((f) => f.diveId == diveId).firstOrNull;
    if (fix == null) {
      // Gone from the loaded data: close. While it loads, wait.
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final drift = fix.driftMeters;
    return MapRecordCard(
      title: [
        if (fix.diveNumber != null)
          l10n.insights_records_diveNumber(fix.diveNumber!),
        units.formatDate(fix.date),
      ].join(' \u2022 '),
      facts: [
        ?fix.siteName,
        if (drift != null)
          l10n.insights_map_card_drift(
            units.formatDistance(drift),
            fix.driftBearing!,
          ),
      ],
      actions: [
        TextButton(
          onPressed: () => context.push('/dives/${fix.diveId}'),
          child: Text(l10n.insights_map_card_openDive),
        ),
      ],
    );
  }
}

class _EntryExitLegend extends ConsumerWidget {
  const _EntryExitLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    Widget triangle(MapMarkShape shape) => ExcludeSemantics(
      child: MapMark(
        shape: shape,
        color: MapDataColors.entryExit,
        size: 14,
        semanticsLabel: '',
      ),
    );
    return MapLegendBlock.async<MapDiveFixes>(
      title: l10n.insights_map_layer_entryExit,
      value: ref.watch(mapDiveFixesProvider),
      // Dives with no fix are the normal case, so the block always says how
      // many have one, zero included.
      isEmpty: (data) => data.divesInScope == 0,
      onRetry: () => ref.invalidate(mapDiveFixesProvider),
      data: (data) => MapLegendBlock(
        title: l10n.insights_map_layer_entryExit,
        rows: [
          (triangle(MapMarkShape.triangleDown), l10n.insights_map_legend_entry),
          (triangle(MapMarkShape.triangleUp), l10n.insights_map_legend_exit),
          (const _DriftSwatch(), l10n.insights_map_legend_drift),
        ],
        notes: [
          l10n.insights_map_legend_fixCount(
            data.fixes.length,
            data.divesInScope,
          ),
        ],
      ),
    );
  }
}

/// Three dots, as the drift line is drawn.
class _DriftSwatch extends StatelessWidget {
  const _DriftSwatch();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 3; i++)
        Container(
          width: 4,
          height: 4,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          decoration: const BoxDecoration(
            color: MapTrackColors.driftLine,
            shape: BoxShape.circle,
          ),
        ),
    ],
  );
}
