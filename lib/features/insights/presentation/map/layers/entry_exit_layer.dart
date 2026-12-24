import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/map_track_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/domain/map/map_dive_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/entry_exit_group_card.dart';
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
  const EntryExitLayer({this.openDives = openEntryExitDives});

  /// Opens the dive list from a group's card; replaced in tests.
  final MapGroupDivesOpener openDives;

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
  Widget buildGroupCard(BuildContext context, List<String> keys) =>
      EntryExitGroupCard(diveIds: keys, openDives: openDives);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapDiveFixesProvider),
    (data) => data.fixes.map((f) => f.anchor),
  );
}

/// What a screen reader says for one of [fix]'s triangles: which of the
/// two it is, then the dive, so a dive's entry and exit are told apart.
String _fixLabel(
  MapDiveFix fix,
  AppLocalizations l10n,
  UnitFormatter units, {
  required bool exit,
}) => l10n.insights_map_semantics_mark(
  l10n.insights_map_layer_entryExit,
  mapListJoin(l10n, [
    exit ? l10n.insights_map_legend_exit : l10n.insights_map_legend_entry,
    if (fix.diveNumber != null)
      l10n.insights_records_diveNumber(fix.diveNumber!),
    units.formatDate(fix.date),
    ?fix.siteName,
  ]),
);

/// The marker box of a triangle.
final Size _fixExtent = Size.square(MapMark.extentFor(_markSize));

class _EntryExitMapLayer extends ConsumerWidget {
  const _EntryExitMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixes = ref.watch(mapDiveFixesProvider).value?.fixes;
    if (fixes == null || fixes.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);

    // This build must not read the map's camera: it makes a mark for every
    // fix, and a log of 15,000 dives would make them again on every frame
    // of a pan. The drift overlay below is the part that follows the zoom.
    return Stack(
      children: [
        _DriftOverlay(fixes: fixes, l10n: l10n, units: units),
        ClusteredMarksLayer(
          // The marks depend on the fixes, the language and the date format.
          identity: (fixes, l10n, units),
          marks: [
            for (final f in fixes)
              MapMarkSpec(
                key: f.diveId,
                point: f.anchor,
                size: _fixExtent,
                child: _FixMark(
                  diveId: f.diveId,
                  shape: f.entry != null
                      ? MapMarkShape.triangleDown
                      : MapMarkShape.triangleUp,
                  semanticsLabel: _fixLabel(
                    f,
                    l10n,
                    units,
                    exit: f.entry == null,
                  ),
                ),
              ),
          ],
          clusterSize: _fixExtent,
          // Every dive from a home site shares a position, so a mark there
          // can hold more dives than can be spread around it.
          onGroupTap: (keys) =>
              toggleMapGroupSelection(ref, kEntryExitLayerId, keys),
          clusterBuilder: (context, keys) => MapGroupSelected(
            layerId: kEntryExitLayerId,
            keys: keys,
            builder: (context, selected) => MapMark(
              shape: MapMarkShape.triangleDown,
              color: MapDataColors.entryExit,
              size: _markSize,
              label: mapMarkCount(l10n, keys.length),
              selected: selected,
              semanticsLabel: l10n.insights_map_semantics_mark(
                l10n.insights_map_layer_entryExit,
                l10n.insights_map_semantics_area(keys.length),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The exits and drift lines of the dives that have both fixes, drawn only
/// from [kDriftMinZoom]. It reads the camera, so it builds on every frame of
/// a pan or zoom; its lines and markers are made once per set of fixes and
/// only shown or hidden by the zoom.
class _DriftOverlay extends StatefulWidget {
  const _DriftOverlay({
    required this.fixes,
    required this.l10n,
    required this.units,
  });

  final List<MapDiveFix> fixes;
  final AppLocalizations l10n;
  final UnitFormatter units;

  @override
  State<_DriftOverlay> createState() => _DriftOverlayState();
}

class _DriftOverlayState extends State<_DriftOverlay> {
  List<Polyline>? _lines;
  List<Marker>? _exits;

  @override
  void didUpdateWidget(_DriftOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.fixes, widget.fixes) ||
        old.l10n != widget.l10n ||
        !identical(old.units, widget.units)) {
      _lines = null;
      _exits = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (MapCamera.of(context).zoom < kDriftMinZoom) {
      return const SizedBox.shrink();
    }
    if (_lines == null) {
      final drifting = [
        for (final f in widget.fixes)
          if (f.entry != null && f.exit != null) f,
      ];
      _lines = [
        for (final f in drifting)
          MapTrackStyle.line(
            points: [f.entry!, f.exit!],
            strokeWidth: _driftWidth,
            color: MapTrackColors.driftLine,
            edge: MapTrackEdge.light,
            pattern: const StrokePattern.dotted(spacingFactor: 2),
          ),
      ];
      _exits = [
        for (final f in drifting)
          Marker(
            key: ValueKey('exit_${f.diveId}'),
            point: f.exit!,
            width: _fixExtent.width,
            height: _fixExtent.height,
            child: _FixMark(
              diveId: f.diveId,
              shape: MapMarkShape.triangleUp,
              semanticsLabel: _fixLabel(
                f,
                widget.l10n,
                widget.units,
                exit: true,
              ),
            ),
          ),
      ];
    }
    if (_lines!.isEmpty) return const SizedBox.shrink();
    return Stack(
      children: [
        PolylineLayer(
          key: const ValueKey('entry_exit_drift_lines'),
          polylines: _lines!,
        ),
        MarkerLayer(key: const ValueKey('entry_exit_exits'), markers: _exits!),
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
          margin: const EdgeInsets.symmetric(horizontal: Spacing.s2),
          decoration: const BoxDecoration(
            color: MapTrackColors.driftLine,
            shape: BoxShape.circle,
          ),
        ),
    ],
  );
}
