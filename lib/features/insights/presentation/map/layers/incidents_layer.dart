import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/formatters/map_safety_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/formatters/incident_labels.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Near-misses layer's id in the catalogue. The app calls these records
/// near-misses; the tables and code call them incidents.
const String kIncidentsLayerId = 'incidents';

/// A mark's size on the map.
const double _markSize = 22;

/// A hexagon at each site where the diver logged a near-miss (issue
/// #6306), in a tone that steps with the worst severity there.
///
/// A report is the one record every exporter leaves out, so the map shows
/// when, what kind and how serious, and never the report's own words.
class IncidentsLayer extends InsightsMapLayer {
  const IncidentsLayer();

  @override
  String get id => kIncidentsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 44;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_incidents;

  @override
  Widget buildMapLayer(BuildContext context) => const _IncidentsMapLayer();

  @override
  Widget buildLegend(BuildContext context) => const _IncidentsLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      IncidentsCard(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => framePointsOf(
    ref.watch(mapIncidentsShownProvider),
    (data) => data.sites.map((s) => s.position),
  );
}

class _IncidentsMapLayer extends ConsumerWidget {
  const _IncidentsMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(mapIncidentsShownProvider).value?.sites;
    if (sites == null || sites.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final byId = {for (final s in sites) s.siteId: s};
    final extent = Size.square(MapMark.extentFor(_markSize));

    String semantics(String place, int count) =>
        l10n.insights_map_semantics_mark(
          l10n.insights_map_layer_incidents,
          mapListJoin(l10n, [l10n.insights_map_card_reports(count), place]),
        );

    return ClusteredMarksLayer(
      identity: (sites, l10n),
      placement: MapMarkSlot.incidents,
      clusterSize: extent,
      marks: [
        for (final site in sites)
          MapMarkSpec(
            key: site.siteId,
            point: site.position,
            size: extent,
            child: _IncidentMark(
              site: site,
              semanticsLabel: semantics(site.name, site.count),
            ),
          ),
      ],
      clusterBuilder: (context, keys) {
        final members = [for (final key in keys) ?byId[key]];
        final count = members.fold<int>(0, (n, s) => n + s.count);
        return MapMark(
          shape: MapMarkShape.hexagon,
          color: incidentTone(
            worstIncidentSeverity(members.map((s) => s.worst)),
          ),
          size: _markSize,
          icon: Icons.priority_high,
          label: mapMarkCount(l10n, count),
          semanticsLabel: semantics(
            l10n.insights_map_semantics_area(keys.length),
            count,
          ),
        );
      },
    );
  }
}

/// One site's hexagon, watching only whether it is the selected one.
class _IncidentMark extends ConsumerWidget {
  const _IncidentMark({required this.site, required this.semanticsLabel});

  final MapIncidentSite site;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('incident_mark_${site.siteId}'),
    shape: MapMarkShape.hexagon,
    color: incidentTone(site.worst),
    size: _markSize,
    icon: Icons.priority_high,
    label: site.count > 1 ? mapMarkCount(context.l10n, site.count) : null,
    selected: ref.watch(isMapItemSelected(kIncidentsLayerId, site.siteId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kIncidentsLayerId, site.siteId),
  );
}

/// Opens the near-miss report [incidentId]; replaced in tests.
typedef IncidentOpener = void Function(BuildContext context, String incidentId);

void _openIncident(BuildContext context, String incidentId) =>
    context.push('/incidents/$incidentId');

/// The card of one site's near-misses: a row per report with its date,
/// kind and severity, newest first. A row opens the report's own page,
/// which is its editor, so a view-only browser gets rows that do not open.
class IncidentsCard extends ConsumerWidget {
  const IncidentsCard({
    super.key,
    required this.siteId,
    this.openIncident = _openIncident,
  });

  final String siteId;
  final IncidentOpener openIncident;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapIncidentsShownProvider);
    final site = async.value?.sites
        .where((s) => s.siteId == siteId)
        .firstOrNull;
    if (site == null) {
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
    final canOpen = offersLogbookChanges;
    return MapRecordCard(
      title: site.name,
      facts: [l10n.insights_map_card_reports(site.count)],
      body: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final incident in site.incidents)
            InkWell(
              key: ValueKey('incident_row_${incident.id}'),
              onTap: canOpen ? () => openIncident(context, incident.id) : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                child: Row(
                  children: [
                    // In the theme's colour, not the mark's tone: the
                    // tones are picked for map tiles, and the darkest is
                    // lost on a dark card. The line below names the
                    // severity.
                    Icon(
                      incidentCategoryIcon(incident.category),
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: Spacing.s8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            incidentCategoryLabel(l10n, incident.category),
                            style: theme.textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            mapListJoin(l10n, [
                              units.formatDate(incident.occurredAt),
                              incidentSeverityLabel(l10n, incident.severity),
                            ]),
                            style: muted,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (canOpen)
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
      actions: [
        TextButton(
          onPressed: () => context.push('/sites/${site.siteId}'),
          child: Text(l10n.speciesMap_card_openSite),
        ),
      ],
    );
  }
}

class _IncidentsLegend extends ConsumerWidget {
  const _IncidentsLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_incidents;
    return MapLegendBlock.async<MapIncidents>(
      title: title,
      value: ref.watch(mapIncidentsShownProvider),
      isEmpty: (data) => data.sites.isEmpty && data.unplaced == 0,
      onRetry: () => ref.invalidate(mapIncidentsProvider),
      data: (data) {
        final bySeverity = <IncidentSeverity, int>{};
        for (final site in data.sites) {
          for (final incident in site.incidents) {
            bySeverity[incident.severity] =
                (bySeverity[incident.severity] ?? 0) + 1;
          }
        }
        return MapLegendBlock(
          title: title,
          rows: [
            // Most serious first.
            for (final severity in IncidentSeverity.values.reversed)
              if (bySeverity[severity] case final count?)
                (
                  ExcludeSemantics(
                    child: MapMark(
                      shape: MapMarkShape.hexagon,
                      color: incidentTone(severity),
                      size: 16,
                      semanticsLabel: '',
                    ),
                  ),
                  l10n.insights_map_legend_labelCount(
                    incidentSeverityLabel(l10n, severity),
                    count,
                  ),
                ),
          ],
          notes: [
            if (data.unplaced > 0)
              l10n.insights_map_legend_reportsUnplaced(data.unplaced),
          ],
        );
      },
    );
  }
}
