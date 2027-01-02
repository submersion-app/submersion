import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/map_data_colors.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/buddy_choice_dialog.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_legend_block.dart';
import 'package:submersion/features/insights/presentation/map/layers/map_option_switch.dart';
import 'package:submersion/features/insights/presentation/map/layers/ring_marks.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_layer.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_mark_card.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_ring_painters.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_option_rows.dart';
import 'package:submersion/features/insights/presentation/map/map_layer_option.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_ring_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A ring around each site split by who its dives were with, or one picked
/// buddy's share of them (issue #6412).
class BuddiesLayer extends InsightsMapLayer {
  const BuddiesLayer();

  @override
  String get id => kBuddiesLayerId;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;

  @override
  bool get onByDefault => false;

  @override
  int get drawOrder => 26;

  @override
  String title(AppLocalizations l10n) => l10n.insights_map_layer_buddies;

  @override
  List<MapLayerOption<dynamic>> get savedOptions => [
    MapLayerOption.pick('buddy', mapBuddyChoiceProvider),
  ];

  @override
  Widget buildMapLayer(BuildContext context) =>
      const SiteAnchoredLayer(layerId: kBuddiesLayerId);

  @override
  Widget buildOptions(BuildContext context) => const _BuddiesOptions();

  @override
  Widget buildLegend(BuildContext context) => const _BuddiesLegend();

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      _BuddiesCard(siteIds: [key]);

  @override
  Widget buildGroupCard(BuildContext context, List<String> keys) =>
      _BuddiesCard(siteIds: keys);

  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) {
    final picked = ref.watch(mapBuddyPickedProvider);
    return watchSiteMarkPoints(
      ref,
      ref.watch(mapBuddiesShownProvider),
      (data, siteId) => data.bySite[siteId]?.drawsFor(picked) ?? false,
    );
  }
}

/// What the layer counted and could not draw, for the legend and, while it
/// draws nothing, for its switch.
List<String> _leftOut(AppLocalizations l10n, MapBuddies data) => [
  if (data.textOnlyDives > 0)
    l10n.insights_map_buddies_legendTextOnly(data.textOnlyDives),
  if (data.offMapDives > 0)
    l10n.insights_map_buddies_legendOffMap(data.offMapDives),
];

class _BuddiesOptions extends ConsumerWidget {
  const _BuddiesOptions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final data = ref.watch(mapBuddiesShownProvider);
    final pickedId = ref.watch(mapBuddyPickedProvider);
    final buddies = data.value?.buddies ?? const <MapBuddy>[];
    final picked = buddies.where((b) => b.id == pickedId).firstOrNull;
    final enabled = buddies.isNotEmpty;

    Future<void> choose() async {
      final choice = await showBuddyChoice(
        context,
        buddies: buddies,
        current: pickedId,
      );
      if (choice == null || !context.mounted) return;
      ref.read(mapBuddyChoiceProvider.notifier).state = choice.id;
    }

    final notes = siteMarkNotes(
      l10n,
      data,
      whyEmpty: (data) => [
        if (!enabled) l10n.insights_map_buddies_noneToPick,
        if (data.bySite.isEmpty)
          ...switch (_leftOut(l10n, data)) {
            [] => [l10n.insights_map_legend_none],
            final notes => notes,
          },
      ],
    );
    // A dropdown's hairline, not the heavier line of a text field. A
    // dropdown draws it in one light gray in either brightness, and no one
    // role is that light in both.
    final underline = UnderlineInputBorder(
      borderSide: BorderSide(
        color: theme.brightness == Brightness.dark
            ? theme.colorScheme.onSurfaceVariant
            : theme.colorScheme.outlineVariant,
        width: 0,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Spacing.s16,
            0,
            Spacing.s16,
            Spacing.s8,
          ),
          child: sitesOptionField(
            context,
            l10n.insights_map_buddies_option,
            Semantics(
              button: true,
              enabled: enabled,
              child: InkWell(
                key: const ValueKey('insights_map_buddies_buddy'),
                onTap: enabled ? choose : null,
                // Compact and underlined, as the panel's other pickers are.
                child: InputDecorator(
                  decoration: InputDecoration(
                    enabled: enabled,
                    isDense: true,
                    filled: false,
                    enabledBorder: underline,
                    disabledBorder: underline,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: Spacing.s4,
                    ),
                    suffixIcon: const Icon(Icons.arrow_drop_down, size: 24),
                    suffixIconConstraints: const BoxConstraints(),
                  ),
                  child: Text(
                    picked?.label ?? l10n.insights_map_buddies_all,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: enabled
                        ? theme.textTheme.bodyMedium
                        : theme.textTheme.bodyMedium?.copyWith(
                            color: theme.disabledColor,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (notes.isNotEmpty)
          mapOptionNotes(
            context,
            key: const ValueKey('insights_map_buddiesNotes'),
            notes: notes,
          ),
      ],
    );
  }
}

class _BuddiesLegend extends ConsumerWidget {
  const _BuddiesLegend();

  static const SiteBand _swatchBand = (inner: 6, outer: 13);

  /// A whole ring of one color, or the pale one of dives with no buddy.
  static Widget _ring(Color? color) => SiteMarkSwatch(
    part: color == null
        ? const BuddyRingPart.split(
            arcs: [
              MapBuddyArc(
                kind: MapBuddyArcKind.noBuddy,
                count: 1,
                start: 0,
                sweep: 1,
              ),
            ],
            band: _swatchBand,
          )
        : BuddyRingPart.share(share: 1, color: color, band: _swatchBand),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final title = l10n.insights_map_layer_buddies;
    final pickedId = ref.watch(mapBuddyPickedProvider);
    return MapLegendBlock.async<MapBuddies>(
      title: title,
      value: ref.watch(mapBuddiesShownProvider),
      isEmpty: (data) => data.bySite.isEmpty && _leftOut(l10n, data).isEmpty,
      onRetry: () => ref.invalidate(mapBuddiesProvider),
      data: (data) {
        final picked = data.buddies.where((b) => b.id == pickedId).firstOrNull;
        final sites = data.bySite.values;
        final hasOthers =
            data.buddies.length > kColouredBuddies ||
            sites.any((s) => s.unnamed > 0);
        return MapLegendBlock(
          title: title,
          rows: picked != null
              ? [
                  (
                    SiteMarkSwatch(
                      part: BuddyRingPart.share(
                        share: 0.3,
                        color: buddyColour(data, picked.id),
                        band: _swatchBand,
                      ),
                    ),
                    picked.label,
                  ),
                ]
              : [
                  for (final (i, b)
                      in data.buddies.take(kColouredBuddies).indexed)
                    (_ring(MapDataColors.categorical[i]), b.label),
                  if (hasOthers)
                    (
                      _ring(MapDataColors.other),
                      l10n.insights_map_buddies_others,
                    ),
                  if (sites.any((s) => s.noBuddy > 0))
                    (_ring(null), l10n.insights_map_buddies_noLinked),
                ],
          notes: [
            if (picked != null) l10n.insights_map_buddies_legendShare,
            ..._leftOut(l10n, data),
          ],
        );
      },
    );
  }
}

class _BuddiesCard extends ConsumerWidget {
  const _BuddiesCard({required this.siteIds});

  final List<String> siteIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final pickedId = ref.watch(mapBuddyPickedProvider);
    return SiteMarkCard<MapBuddies, MapBuddySite>(
      siteIds: siteIds,
      chart: l10n.insights_map_layer_buddies,
      data: ref.watch(mapBuddiesShownProvider),
      siteOf: (data, siteId) => data.bySite[siteId],
      draws: (sites) => sites.any((site) => site.drawsFor(pickedId)),
      content: (data, sites) {
        final site = MapBuddySite.combine(sites);
        final picked = data.buddies.where((b) => b.id == pickedId).firstOrNull;
        if (picked != null) {
          return (
            facts: [
              l10n.insights_map_buddies_cardShare(
                site.byBuddy[picked.id] ?? 0,
                site.dives,
                picked.label,
              ),
            ],
            body: null,
          );
        }
        // The site's own order, which need not be the map's.
        final here = rankBuddies(
          {for (final b in data.buddies) b.id: b.label},
          [site],
        );
        return (
          facts: [l10n.insights_map_card_dives(site.dives)],
          body: _BuddyRows(
            rows: [
              for (final b in here)
                l10n.insights_map_card_labelValue(
                  b.label,
                  l10n.insights_map_card_dives(b.dives),
                ),
              if (site.unnamed > 0)
                l10n.insights_map_card_labelValue(
                  l10n.insights_map_buddies_others,
                  l10n.insights_map_card_dives(site.unnamed),
                ),
              if (site.noBuddy > 0)
                l10n.insights_map_buddies_cardNoLinked(site.noBuddy),
            ],
          ),
        );
      },
      load: (ids) =>
          (repository, diverId, scope) => pickedId == null
          ? repository.getMapSitesDiveIds(
              siteIds: ids,
              diverId: diverId,
              filter: scope,
            )
          : repository.getMapBuddyDiveIds(
              siteIds: ids,
              buddyId: pickedId,
              diverId: diverId,
              filter: scope,
            ),
    );
  }
}

/// The rows a card shows before it scrolls them.
const int _visibleRows = 5;

/// The card's list. Five rows show in place; more scroll in the room of
/// five and a half, so the cut row says there are more and the card never
/// covers the map.
class _BuddyRows extends StatefulWidget {
  const _BuddyRows({required this.rows});

  final List<String> rows;

  @override
  State<_BuddyRows> createState() => _BuddyRowsState();
}

class _BuddyRowsState extends State<_BuddyRows> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    Widget row(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Spacing.s2),
      child: Text(text, style: style),
    );
    final rows = widget.rows;
    if (rows.length <= _visibleRows) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final text in rows) row(text)],
      );
    }
    final line = (style?.fontSize ?? 14) * (style?.height ?? 1.4);
    final rowHeight =
        MediaQuery.textScalerOf(context).scale(line) + 2 * Spacing.s2;
    return SizedBox(
      height: rowHeight * (_visibleRows + 0.5),
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: ListView.builder(
          controller: _scroll,
          padding: EdgeInsets.zero,
          itemCount: rows.length,
          itemBuilder: (context, index) => row(rows[index]),
        ),
      ),
    );
  }
}
