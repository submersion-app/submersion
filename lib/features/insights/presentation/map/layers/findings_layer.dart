import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/domain/entities/safety_finding.dart';
import 'package:submersion/features/dive_log/presentation/widgets/safety_finding_text.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_safety_records.dart';
import 'package:submersion/features/insights/presentation/formatters/map_record_labels.dart';
import 'package:submersion/features/insights/presentation/formatters/map_safety_labels.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/clustered_marks_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_mark.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/map_layer_option.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_safety_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The Safety findings layer's id in the catalogue.
const String kFindingsLayerId = 'findings';

/// A count's size on the map.
const double _markSize = 28;

/// The rule ids this build knows; a finding of any other (written by a
/// newer build on another device) is listed under "Other".
final Set<String> _knownRuleIds = {
  for (final rule in SafetyRuleId.values) rule.dbValue,
};

/// A count at each site of the open safety findings on its dives (issue
/// #6306): what the dive list's badges add up to there.
///
/// Findings are observations, not alarms, and the app draws them muted
/// everywhere. So does this layer: a neutral hue whose tone steps with the
/// worst severity, never the red of a near-miss.
class FindingsLayer extends InsightsMapLayer {
  const FindingsLayer();

  @override
  String get id => kFindingsLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 42;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_findings;

  @override
  List<MapLayerOption<dynamic>> get savedOptions => [
    MapLayerOption.flag(
      'includeInfo',
      mapFindingsIncludeInfoProvider,
      initial: false,
    ),
  ];

  @override
  Widget buildMapLayer(BuildContext context) => const _FindingsMapLayer();

  @override
  Widget buildOptions(BuildContext context) => const _FindingsOptions();

  @override
  Widget buildLegend(BuildContext context) => const _FindingsLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      FindingsCard(siteId: key);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) {
    // With the review switched off the layer draws nothing.
    if (!ref.watch(safetyReviewEnabledProvider)) return const [];
    final includeInfo = ref.watch(mapFindingsIncludeInfoProvider);
    return framePointsOf(
      ref.watch(mapSafetyFindingsProvider),
      (data) =>
          data.drawn(includeInfo: includeInfo).map((site) => site.position),
    );
  }
}

/// The info-level switch and, while the safety review is switched off, why
/// the layer draws nothing: said here as well as in the legend, which a
/// phone starts closed.
class _FindingsOptions extends ConsumerWidget {
  const _FindingsOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        mapOptionSwitch(
          context,
          key: const ValueKey('insights_map_findingsIncludeInfo'),
          label: l10n.insights_map_option_includeInfo,
          value: ref.watch(mapFindingsIncludeInfoProvider),
          onChanged: (v) =>
              ref.read(mapFindingsIncludeInfoProvider.notifier).state = v,
        ),
        if (!ref.watch(safetyReviewEnabledProvider))
          mapOptionNotes(
            context,
            key: const ValueKey('insights_map_findingsNotes'),
            notes: [l10n.insights_map_legend_findingsOff],
          ),
      ],
    );
  }
}

class _FindingsMapLayer extends ConsumerWidget {
  const _FindingsMapLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(safetyReviewEnabledProvider)) return const SizedBox.shrink();
    final includeInfo = ref.watch(mapFindingsIncludeInfoProvider);
    final data = ref.watch(mapSafetyFindingsProvider).value;
    final sites = data?.drawn(includeInfo: includeInfo);
    if (data == null || sites == null || sites.isEmpty) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final byId = {for (final s in sites) s.siteId: s};
    final extent = Size.square(MapMark.extentFor(_markSize));

    String semantics(String place, int count) =>
        l10n.insights_map_semantics_mark(
          l10n.insights_map_layer_findings,
          mapListJoin(l10n, [l10n.insights_map_card_findings(count), place]),
        );

    return ClusteredMarksLayer(
      // The data, not the filtered list: that is rebuilt on every build.
      identity: (data, includeInfo, l10n),
      placement: MapMarkSlot.findings,
      clusterSize: extent,
      marks: [
        for (final site in sites)
          MapMarkSpec(
            key: site.siteId,
            point: site.position,
            size: extent,
            child: _FindingMark(
              site: site,
              includeInfo: includeInfo,
              semanticsLabel: semantics(
                site.name,
                site.total(includeInfo: includeInfo),
              ),
            ),
          ),
      ],
      clusterBuilder: (context, keys) {
        final members = [for (final key in keys) ?byId[key]];
        final count = members.fold<int>(
          0,
          (n, s) => n + s.total(includeInfo: includeInfo),
        );
        final worst = worstFindingSeverity([
          for (final s in members) ?s.worst(includeInfo: includeInfo),
        ]);
        return MapMark(
          shape: MapMarkShape.pill,
          color: findingTone(worst ?? SafetySeverity.info),
          size: _markSize,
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

/// One site's count, watching only whether it is the selected one.
class _FindingMark extends ConsumerWidget {
  const _FindingMark({
    required this.site,
    required this.includeInfo,
    required this.semanticsLabel,
  });

  final MapFindingSite site;
  final bool includeInfo;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MapMark(
    key: ValueKey('finding_mark_${site.siteId}'),
    shape: MapMarkShape.pill,
    color: findingTone(
      site.worst(includeInfo: includeInfo) ?? SafetySeverity.info,
    ),
    size: _markSize,
    label: mapMarkCount(context.l10n, site.total(includeInfo: includeInfo)),
    selected: ref.watch(isMapItemSelected(kFindingsLayerId, site.siteId)),
    semanticsLabel: semanticsLabel,
    onTap: () => toggleMapSelection(ref, kFindingsLayerId, site.siteId),
  );
}

/// Opens the dive list on the dives whose findings [site]'s count is made
/// of, with info-level counted or not; replaced in tests.
typedef FindingDivesOpener =
    void Function(
      BuildContext context,
      WidgetRef ref,
      MapFindingSite site,
      bool includeInfo,
    );

void _openFindingDives(
  BuildContext context,
  WidgetRef ref,
  MapFindingSite site,
  bool includeInfo,
) {
  final disabledRules = ref.read(safetyReviewDisabledRulesProvider);
  openMapDives(
    context,
    ref,
    chart: context.l10n.insights_map_layer_findings,
    row: site.name,
    load: (repository, diverId, scope) => repository.getMapFindingDiveIds(
      siteId: site.siteId,
      diverId: diverId,
      filter: scope,
      disabledRules: disabledRules,
      includeInfo: includeInfo,
    ),
  );
}

/// The card of one site's findings: how many on how many dives, a line per
/// rule under the settings page's own names, and the way to those dives.
class FindingsCard extends ConsumerWidget {
  const FindingsCard({
    super.key,
    required this.siteId,
    this.openDives = _openFindingDives,
  });

  final String siteId;
  final FindingDivesOpener openDives;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(mapSafetyFindingsProvider);
    final includeInfo = ref.watch(mapFindingsIncludeInfoProvider);
    final enabled = ref.watch(safetyReviewEnabledProvider);
    final site = !enabled
        ? null
        : async.value
              ?.drawn(includeInfo: includeInfo)
              .where((s) => s.siteId == siteId)
              .firstOrNull;
    if (site == null) {
      // Gone from what is drawn (the filter, the switch, the review turned
      // off): close. While it loads, wait.
      return !enabled || (async.hasValue && !async.isLoading)
          ? const ClearMapSelection()
          : const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    return MapRecordCard(
      title: site.name,
      facts: [
        l10n.insights_map_card_findingsOnDives(
          l10n.insights_map_card_findings(site.total(includeInfo: includeInfo)),
          site.diveCount(includeInfo: includeInfo),
        ),
      ],
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (ruleId, count) in site.byRule(
            _knownRuleIds,
            includeInfo: includeInfo,
          ))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
              child: Text(
                l10n.insights_map_legend_labelCount(switch (ruleId == null
                    ? null
                    : SafetyRuleId.fromDbValue(ruleId)) {
                  final rule? => safetyRuleLabel(rule, l10n),
                  null => l10n.insights_map_legend_other,
                }, count),
                style: textTheme.bodyMedium,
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
          onPressed: () => openDives(context, ref, site, includeInfo),
          child: Text(l10n.insights_chart_viewDives),
        ),
      ],
    );
  }
}

class _FindingsLegend extends ConsumerWidget {
  const _FindingsLegend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_findings;
    if (!ref.watch(safetyReviewEnabledProvider)) {
      return MapLegendBlock(
        title: title,
        notes: [l10n.insights_map_legend_findingsOff],
      );
    }
    final includeInfo = ref.watch(mapFindingsIncludeInfoProvider);
    return MapLegendBlock.async<MapSafetyFindings>(
      title: title,
      value: ref.watch(mapSafetyFindingsProvider),
      isEmpty: (data) =>
          data.drawn(includeInfo: includeInfo).isEmpty &&
          data.unplaced(includeInfo: includeInfo) == 0 &&
          data.unreviewedDives == 0,
      onRetry: () => ref.invalidate(mapSafetyFindingsProvider),
      data: (data) {
        final bySeverity = <SafetySeverity, int>{};
        for (final site in data.sites) {
          for (final c in site.counts) {
            if (!includeInfo && c.severity == SafetySeverity.info) continue;
            bySeverity[c.severity] = (bySeverity[c.severity] ?? 0) + c.count;
          }
        }
        final unplaced = data.unplaced(includeInfo: includeInfo);
        return MapLegendBlock(
          title: title,
          rows: [
            // Most severe first.
            for (final severity in SafetySeverity.values.reversed)
              if (bySeverity[severity] case final count? when count > 0)
                (
                  ExcludeSemantics(
                    child: MapMark(
                      shape: MapMarkShape.pill,
                      color: findingTone(severity),
                      size: 20,
                      semanticsLabel: '',
                    ),
                  ),
                  l10n.insights_map_legend_labelCount(
                    findingSeverityLabel(l10n, severity),
                    count,
                  ),
                ),
          ],
          notes: [
            if (data.unreviewedDives > 0)
              l10n.insights_map_legend_unreviewed(data.unreviewedDives),
            if (unplaced > 0) l10n.insights_map_legend_findingsNoSite(unplaced),
          ],
        );
      },
    );
  }
}
