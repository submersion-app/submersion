import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/insights/domain/map/map_chamber_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/chamber_rings.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_filter_provider.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_place_providers.dart';
import 'package:submersion/features/safety/domain/entities/emergency_info.dart';
import 'package:submersion/features/safety/presentation/widgets/chamber_tile.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Emergency chambers layer's id in the catalogue.
const String kChambersLayerId = 'chambers';

/// The chamber directory's own page.
const String _directoryRoute =
    '/settings/diver-profile/emergency-card/chambers';

/// A cross's size: full for a chamber that treats divers, smaller (and
/// hollow) for one not confirmed for diving emergencies.
const double _treatsSize = 22;
const double _unconfirmedSize = 16;

/// The ring radii in metres and their texts, for the diver's unit.
({List<double> meters, List<String> labels}) _ringsFor(UnitFormatter units) {
  final meters = chamberRingMeters(units.settings.distanceUnit);
  return (
    meters: meters,
    labels: [for (final m in meters) units.formatGeoDistance(m)],
  );
}

/// A cross at each hyperbaric chamber near the diver's sites, and at each
/// site's nearest one however far, with straight-line distance rings
/// (issue #6306).
///
/// This layer must never read as a promise. A place with no ring is not a
/// place with no chamber, and a ring is not a travel time: the legend says
/// both whenever the layer is on. Only a chamber that treats divers gets
/// rings, so an elective clinic nearby never looks like help.
class ChambersLayer extends InsightsMapLayer {
  const ChambersLayer();

  @override
  String get id => kChambersLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.places;

  @override
  bool get onByDefault => false;

  /// Above the site bubbles. A chamber often stands beside a dive site,
  /// and under the Sites layer its cross would be hidden by that site's
  /// bubble: the one mark on this map that must not be. Its rings come up
  /// with it, as thin lines that may cross a bubble.
  @override
  int get drawOrder => 39;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_chambers;

  @override
  Widget buildMapLayer(BuildContext context) => const _ChambersMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const _ChambersOptions();

  @override
  Widget buildLegend(BuildContext context) => const _ChambersLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _ChamberCard(chamberId: key);

  /// The chambers' own positions. Rings add none: a 250 km ring must not
  /// push the sites it is drawn for off to a corner.
  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapChambersProvider),
    (data) => data.chambers.map((c) => c.position),
  );
}

/// The rings switch, and under it the layer's two caveats. They are in the
/// legend too, but on a phone the legend starts closed and an open card
/// replaces it, so here is where they are sure to be read: at the switch
/// that turns the layer on.
class _ChambersOptions extends ConsumerWidget {
  const _ChambersOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        mapOptionSwitch(
          context,
          key: const ValueKey('insights_map_chamberRings'),
          label: l10n.insights_map_option_rings,
          value: ref.watch(mapChamberRingsProvider),
          onChanged: (v) =>
              ref.read(mapChamberRingsProvider.notifier).state = v,
        ),
        Padding(
          key: const ValueKey('insights_map_chamberCaveats'),
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.insights_map_legend_straightLine, style: muted),
              const SizedBox(height: Spacing.s2),
              Text(l10n.insights_map_legend_chambersIncomplete, style: muted),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChambersMapLayer extends ConsumerStatefulWidget {
  const _ChambersMapLayer();

  @override
  ConsumerState<_ChambersMapLayer> createState() => _ChambersMapLayerState();
}

class _ChambersMapLayerState extends ConsumerState<_ChambersMapLayer> {
  // Kept so the rings widget is handed the same lists while nothing has
  // changed, and rebuilds its lines only when they do.
  List<MapChamber>? _from;
  List<MapChamber> _ringed = const [];
  List<double> _radii = const [];

  @override
  Widget build(BuildContext context) {
    final chambers = ref.watch(mapChambersProvider).value?.chambers;
    if (chambers == null || chambers.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final rings = _ringsFor(units);
    if (!identical(chambers, _from) ||
        _radii.length != rings.meters.length ||
        _radii.first != rings.meters.first) {
      _from = chambers;
      _ringed = [
        for (final c in chambers)
          if (c.treatsDivers) c,
      ];
      _radii = rings.meters;
    }

    String semantics(String what) => l10n.insights_map_semantics_mark(
      l10n.insights_map_layer_chambers,
      what,
    );
    final treats = {
      for (final c in chambers)
        if (c.treatsDivers) c.key,
    };

    return Stack(
      children: [
        if (ref.watch(mapChamberRingsProvider))
          ChamberRings(chambers: _ringed, radii: _radii, labels: rings.labels),
        ClusteredMarksLayer(
          identity: (chambers, l10n),
          clusterSize: Size.square(MapMark.extentFor(_treatsSize)),
          marks: [
            for (final chamber in chambers)
              MapMarkSpec(
                key: chamber.key,
                point: chamber.position,
                size: Size.square(
                  MapMark.extentFor(
                    chamber.treatsDivers ? _treatsSize : _unconfirmedSize,
                  ),
                ),
                child: _ChamberMark(
                  chamber: chamber,
                  semanticsLabel: semantics(
                    chamber.treatsDivers
                        ? chamber.chamber.name
                        : mapListJoin(l10n, [
                            chamber.chamber.name,
                            l10n.insights_map_legend_chamberUnconfirmed,
                          ]),
                  ),
                ),
              ),
          ],
          clusterBuilder: (context, keys) {
            // Hollow unless one of them treats divers: two clinics merged
            // must not read as a chamber that takes diving emergencies.
            final anyTreats = keys.any(treats.contains);
            final count = l10n.insights_map_legend_chambers(keys.length);
            return MapMark(
              shape: MapMarkShape.cross,
              color: MapDataColors.chambers,
              size: _treatsSize,
              hollow: !anyTreats,
              label: mapMarkCount(l10n, keys.length),
              semanticsLabel: semantics(
                anyTreats
                    ? count
                    : mapListJoin(l10n, [
                        count,
                        l10n.insights_map_legend_chamberUnconfirmed,
                      ]),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// One chamber's cross, watching only whether it is the selected one.
class _ChamberMark extends ConsumerWidget {
  const _ChamberMark({required this.chamber, required this.semanticsLabel});

  final MapChamber chamber;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('chamber_mark_${chamber.key}'),
    shape: MapMarkShape.cross,
    color: MapDataColors.chambers,
    size: chamber.treatsDivers ? _treatsSize : _unconfirmedSize,
    hollow: !chamber.treatsDivers,
    selected: ref.watch(isMapItemSelected(kChambersLayerId, chamber.key)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kChambersLayerId, chamber.key),
  );
}

/// A chamber's card: what the directory says of it, the number to call,
/// and how far it is from the nearest of the diver's sites. Calling is the
/// emergency card's job; this card links to the directory.
class _ChamberCard extends ConsumerWidget {
  const _ChamberCard({required this.chamberId});

  final String chamberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapChambersProvider);
    final found = async.value?.chambers
        .where((c) => c.key == chamberId)
        .firstOrNull;
    if (found == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final units = ref.watch(unitFormatterProvider);
    final textTheme = Theme.of(context).textTheme;
    final chamber = found.chamber;
    final availability = chamberAvailabilityLabel(l10n, chamber.availability);
    final site = found.nearestSite, meters = found.nearestSiteMeters;
    // As the directory says it: when the details were checked, and that
    // an entry taken from a registry was never confirmed with the
    // facility. The map must not sound surer than the directory.
    final provenance = [
      if (chamber.lastVerified != null)
        l10n.insights_map_card_chamberChecked(
          units.formatDate(chamber.lastVerified),
        ),
      if (chamber.verifiedVia == ChamberVerification.registry)
        l10n.emergencyCard_chamberUnverified,
    ];
    final lines = [
      // The directory dates and classes only its own entries.
      if (chamber.isBuiltIn)
        mapListJoin(l10n, [
          chamberCapabilityLabel(l10n, chamber.capability),
          if (availability.isNotEmpty) availability,
        ]),
      chamber.callNumber,
      if (site != null && meters != null)
        l10n.insights_map_card_nearestSite(
          site.name,
          units.formatGeoDistance(meters),
        ),
      if (chamber.isBuiltIn && provenance.isNotEmpty)
        mapListJoin(l10n, provenance),
    ];
    return MapRecordCard(
      title: chamber.name,
      facts: [
        mapListJoin(l10n, [
          if (chamber.city case final city? when city.isNotEmpty) city,
          chamber.country,
        ]),
      ],
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
              child: Text(line, style: textTheme.bodyMedium),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => context.push(_directoryRoute),
          child: Text(l10n.insights_map_card_chamberDirectory),
        ),
      ],
    );
  }
}

class _ChambersLegend extends ConsumerWidget {
  const _ChambersLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_chambers;
    final units = ref.watch(unitFormatterProvider);
    final ringsOn = ref.watch(mapChamberRingsProvider);
    final filtered = ref.watch(
      insightsFilterProvider.select((f) => f.hasActiveFilters),
    );
    final async = ref.watch(mapChambersProvider);
    if (!async.hasValue) {
      // Loading or failed: the shared block says which.
      return MapLegendBlock.async<MapChambers>(
        title: title,
        value: async,
        isEmpty: (_) => false,
        data: (_) => MapLegendBlock(title: title),
        onRetry: () => ref.invalidate(mapChambersProvider),
      );
    }
    final data = async.requireValue;
    final rings = _ringsFor(units);
    final ringed = data.chambers.any((c) => c.treatsDivers);
    final unconfirmed = data.chambers.any((c) => !c.treatsDivers);
    // Never "None in this view": the two caveats are said whenever the
    // layer is on, most of all where it draws nothing.
    return MapLegendBlock(
      title: title,
      rows: [
        if (data.chambers.isNotEmpty)
          (
            const ExcludeSemantics(
              child: MapMark(
                shape: MapMarkShape.cross,
                color: MapDataColors.chambers,
                size: 16,
                semanticsLabel: '',
              ),
            ),
            l10n.insights_map_legend_chambers(data.chambers.length),
          ),
        if (ringsOn && ringed)
          (
            const ExcludeSemantics(child: _RingSwatch()),
            l10n.insights_map_legend_rings(
              rings.labels[0],
              rings.labels[1],
              rings.labels[2],
            ),
          ),
        if (unconfirmed)
          (
            const ExcludeSemantics(
              child: MapMark(
                shape: MapMarkShape.cross,
                color: MapDataColors.chambers,
                size: 14,
                hollow: true,
                semanticsLabel: '',
              ),
            ),
            l10n.insights_map_legend_chamberUnconfirmed,
          ),
      ],
      notes: [
        l10n.insights_map_legend_straightLine,
        l10n.insights_map_legend_chambersIncomplete,
        if (data.siteCount == 0) l10n.insights_map_legend_chambersNoSites,
        if (data.sitesBeyond > 0)
          l10n.insights_map_legend_sitesBeyond(
            rings.labels.last,
            data.sitesBeyond,
          ),
        if (data.noPosition > 0)
          l10n.insights_map_legend_chambersNoPosition(data.noPosition),
        if (filtered) l10n.insights_map_legend_notFiltered,
      ],
    );
  }
}

/// A dashed ring, for the legend.
class _RingSwatch extends StatelessWidget {
  const _RingSwatch();

  @override
  Widget build(BuildContext context) => const MapMark(
    shape: MapMarkShape.ring,
    color: MapDataColors.chambers,
    size: 16,
    semanticsLabel: '',
  );
}
