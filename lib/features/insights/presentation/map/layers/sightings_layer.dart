import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_life_records.dart';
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
import 'package:submersion/features/insights/presentation/providers/insights_map_life_providers.dart';
import 'package:submersion/features/marine_life/presentation/species_display.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Species sightings layer's id in the catalogue.
const String kSightingsLayerId = 'sightings';

/// The picker's value for All species. A menu reads a null value as
/// nothing picked and would show an empty field, so all species has a
/// value of its own; no species id is empty.
const String kAllSpeciesChoice = '';

/// The least and most sightings among [sites], for the size scale.
({int least, int most}) _range(List<MapSightingSite> sites) {
  var least = sites.first.sightings, most = sites.first.sightings;
  for (final s in sites) {
    if (s.sightings < least) least = s.sightings;
    if (s.sightings > most) most = s.sightings;
  }
  return (least: least, most: most);
}

/// Where life was logged: a diamond per site, sized by its sightings, for
/// every species or for one the diver picks (issue #6086). Step 2 made the
/// number of species at a site a Sites measure; this answers where a
/// species was seen.
class SightingsLayer extends InsightsMapLayer {
  const SightingsLayer();

  @override
  String get id => kSightingsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.lifeAndPhotos;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 34;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_sightings;

  @override
  List<MapLayerOption<dynamic>> get savedOptions => [
    MapLayerOption.pick('species', mapSightingsSpeciesChoiceProvider),
  ];

  @override
  Widget buildMapLayer(BuildContext context) => const _SightingsMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const _SightingsOptions();

  @override
  Widget buildLegend(BuildContext context) => const _SightingsLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _SightingsCard(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapSightingsProvider),
    (data) => data.sites.map((s) => s.position),
  );
}

class _SightingsMapLayer extends ConsumerWidget {
  const _SightingsMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(mapSightingsProvider).value?.sites;
    if (sites == null || sites.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final range = _range(sites);
    final byId = {for (final s in sites) s.siteId: s};
    double sizeOf(int sightings) =>
        sightingMarkSize(sightings, range.least, range.most);

    String semantics(String place, int sightings) =>
        l10n.insights_map_semantics_mark(
          l10n.insights_map_layer_sightings,
          mapListJoin(l10n, [
            l10n.insights_map_card_sightings(sightings),
            place,
          ]),
        );

    return ClusteredMarksLayer(
      identity: (sites, l10n),
      placement: MapMarkSlot.sightings,
      clusterSize: Size.square(MapMark.extentFor(kSightingMaxSize)),
      marks: [
        for (final site in sites)
          MapMarkSpec(
            key: site.siteId,
            point: site.position,
            size: Size.square(MapMark.extentFor(sizeOf(site.sightings))),
            child: _SightingsMark(
              siteId: site.siteId,
              size: sizeOf(site.sightings),
              semanticsLabel: semantics(site.name, site.sightings),
            ),
          ),
      ],
      clusterBuilder: (context, keys) {
        final sightings = keys.fold<int>(
          0,
          (n, key) => n + (byId[key]?.sightings ?? 0),
        );
        return MapMark(
          shape: MapMarkShape.diamond,
          color: MapDataColors.sightings,
          size: sizeOf(sightings),
          label: mapMarkCount(l10n, sightings),
          semanticsLabel: semantics(
            l10n.insights_map_semantics_area(keys.length),
            sightings,
          ),
        );
      },
    );
  }
}

/// One site's diamond, watching only whether it is the selected one.
class _SightingsMark extends ConsumerWidget {
  const _SightingsMark({
    required this.siteId,
    required this.size,
    required this.semanticsLabel,
  });

  final String siteId;
  final double size;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('sightings_mark_$siteId'),
    shape: MapMarkShape.diamond,
    color: MapDataColors.sightings,
    size: size,
    selected: ref.watch(isMapItemSelected(kSightingsLayerId, siteId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kSightingsLayerId, siteId),
  );
}

/// The layer's one option: which species.
class _SightingsOptions extends ConsumerWidget {
  const _SightingsOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final species = ref.watch(mapSightedSpeciesProvider).value ?? const [];
    // Nothing to pick from: the legend says the layer is empty.
    if (species.isEmpty) return const SizedBox.shrink();
    final current = ref.watch(mapSightingsSpeciesProvider).value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        0,
        Spacing.s16,
        Spacing.s8,
      ),
      child: sitesOptionField(
        context,
        l10n.insights_map_sightings_species,
        // A menu with a filter: a long log sights hundreds of species.
        DropdownMenu<String>(
          key: const ValueKey('insights_map_sightings_species'),
          initialSelection: current ?? kAllSpeciesChoice,
          expandedInsets: EdgeInsets.zero,
          enableFilter: true,
          requestFocusOnTap: true,
          textStyle: Theme.of(context).textTheme.bodyMedium,
          // Compact and underlined, as the panel's other pickers are.
          inputDecorationTheme: const InputDecorationTheme(
            isDense: true,
            border: UnderlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(vertical: Spacing.s4),
          ),
          onSelected: (id) =>
              ref.read(mapSightingsSpeciesChoiceProvider.notifier).state =
                  id == null || id == kAllSpeciesChoice ? null : id,
          dropdownMenuEntries: [
            DropdownMenuEntry(
              value: kAllSpeciesChoice,
              label: l10n.insights_map_sightings_all,
            ),
            for (final s in species)
              DropdownMenuEntry(
                value: s.speciesId,
                label: localizedSpeciesName(l10n, s.speciesId, s.name),
                trailingIcon: Text('${s.sightings}'),
              ),
          ],
        ),
      ),
    );
  }
}

class _SightingsCard extends ConsumerWidget {
  const _SightingsCard({required this.siteId});

  final String siteId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapSightingsProvider);
    final site = async.value?.sites
        .where((s) => s.siteId == siteId)
        .firstOrNull;
    if (site == null) {
      return async.hasValue && !async.isLoading
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final speciesId = ref.watch(mapSightingsSpeciesProvider).value;
    final more = site.speciesCount + site.groupCount - site.top.length;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return MapRecordCard(
      title: site.name,
      facts: [l10n.insights_map_card_sightings(site.sightings)],
      body: speciesId != null
          // One species: every sighting is it, so say how often.
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${localizedSpeciesName(l10n, speciesId, site.top.firstOrNull?.name ?? '')}'
                ' \u2022 ${l10n.insights_map_card_seenOnDives(site.dives)}',
                style: theme.textTheme.bodyMedium,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in site.top)
                  Padding(
                    padding: const EdgeInsets.only(top: Spacing.s2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            localizedSpeciesName(l10n, s.speciesId, s.name),
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: Spacing.s8),
                        Text(
                          '${s.sightings}',
                          style: theme.textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
                if (more > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: Spacing.s2),
                    child: Text(
                      l10n.insights_map_card_moreSpecies(more),
                      style: muted,
                    ),
                  ),
              ],
            ),
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
        TextButton(
          onPressed: () => openMapDives(
            context,
            ref,
            chart: l10n.insights_map_layer_sightings,
            row: site.name,
            load: (repository, diverId, scope) =>
                repository.getMapSightingDiveIds(
                  siteId: site.siteId,
                  speciesId: speciesId,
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

class _SightingsLegend extends ConsumerWidget {
  const _SightingsLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_sightings;
    final speciesId = ref.watch(mapSightingsSpeciesProvider).value;
    final species = speciesId == null
        ? null
        : ref
              .watch(mapSightedSpeciesProvider)
              .value
              ?.where((s) => s.speciesId == speciesId)
              .firstOrNull;
    Widget diamond(double size) => ExcludeSemantics(
      child: MapMark(
        shape: MapMarkShape.diamond,
        color: MapDataColors.sightings,
        size: size,
        semanticsLabel: '',
      ),
    );
    return MapLegendBlock.async<MapSightings>(
      title: title,
      value: ref.watch(mapSightingsProvider),
      isEmpty: (data) => data.sites.isEmpty && data.unplaced == 0,
      // A picked species is checked against the species list, so a
      // failure there is retried with the layer's own read.
      onRetry: () {
        ref.invalidate(mapSightedSpeciesProvider);
        ref.invalidate(mapSightingsProvider);
      },
      data: (data) {
        final range = data.sites.isEmpty ? null : _range(data.sites);
        return MapLegendBlock(
          title: title,
          rows: [
            if (range != null) ...[
              (diamond(12), l10n.insights_map_card_sightings(range.least)),
              if (range.most > range.least)
                (diamond(20), l10n.insights_map_card_sightings(range.most)),
            ],
          ],
          notes: [
            if (species != null)
              l10n.insights_map_legend_named(
                l10n.insights_map_sightings_species,
                localizedSpeciesName(l10n, species.speciesId, species.name),
              ),
            if (data.unplaced > 0)
              l10n.insights_map_legend_sightingsOffMap(data.unplaced),
          ],
        );
      },
    );
  }
}
