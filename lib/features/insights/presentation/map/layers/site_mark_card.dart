import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/features/insights/presentation/map/layers/site_anchored_geometry.dart';
import 'package:submersion/features/insights/presentation/map/map_record_card.dart';
import 'package:submersion/features/insights/presentation/map/open_map_dives.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A card's facts line and what it lists under it.
typedef SiteMarkCardContent = ({List<String> facts, Widget? body});

/// The card of a mark drawn around a site, or around several sites merged
/// (issue #6412): the frame the four layers share. [T] is the layer's data
/// and [S] what it holds for one site.
class SiteMarkCard<T, S extends Object> extends ConsumerWidget {
  const SiteMarkCard({
    super.key,
    required this.siteIds,
    required this.chart,
    required this.data,
    required this.siteOf,
    required this.draws,
    required this.content,
    required this.load,
  });

  final List<String> siteIds;

  /// The layer's name, for the dive list's "opened from" label.
  final String chart;

  /// The layer's data, already guarded for the active diver.
  final AsyncValue<T> data;

  /// What [data] holds for a site; null when it holds nothing.
  final S? Function(T data, String siteId) siteOf;

  /// Whether the layer draws a mark for [sites] together, which is when
  /// there is a card. Never asked of one site of a merged mark: the mark
  /// counts all of them, so its card must too.
  final bool Function(List<S> sites) draws;
  final SiteMarkCardContent Function(T data, List<S> sites) content;

  /// The dives this card counted, at the sites it stands for.
  final ChartDiveIdsLoader Function(List<String> siteIds) load;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final sites = ref.watch(siteMapAggregatesProvider);
    final names = {
      for (final site in sites.value ?? const []) site.siteId: site.name,
    };
    final loaded = data.value;
    final members = <String, S>{
      if (loaded != null)
        for (final id in siteIds)
          if (names.containsKey(id)) id: ?siteOf(loaded, id),
    };
    final held = members.values.toList();
    if (loaded == null || held.isEmpty || !draws(held)) {
      // Gone from what is drawn (the filter, an edit, a picked buddy):
      // close. While either loads, wait.
      final settled =
          (sites.hasValue || sites.hasError) &&
          !sites.isLoading &&
          (data.hasValue || data.hasError) &&
          !data.isLoading;
      return settled ? const ClearMapSelection() : const SizedBox.shrink();
    }
    final ids = members.keys.toList();
    final single = siteIds.length == 1;
    final title = single
        ? '${names[ids.single]}'
        : l10n.insights_map_cluster_sites(ids.length);
    final (:facts, :body) = content(loaded, held);
    return MapRecordCard(
      title: title,
      facts: facts,
      body: body,
      actions: [
        if (single)
          TextButton(
            onPressed: () => context.push('/sites/${ids.single}'),
            child: Text(l10n.speciesMap_card_openSite),
          ),
        TextButton(
          onPressed: () => openMapDives(
            context,
            ref,
            chart: chart,
            row: title,
            load: load(ids),
          ),
          child: Text(l10n.insights_chart_viewDives),
        ),
      ],
    );
  }
}

/// The positions of the sites a layer draws a mark at: null while the
/// sites or the layer's own [data] load for the first time, and nothing
/// once either has failed.
List<LatLng>? watchSiteMarkPoints<T>(
  WidgetRef ref,
  AsyncValue<T> data,
  bool Function(T data, String siteId) draws,
) {
  final sites = ref.watch(siteMapAggregatesProvider);
  if (sites.hasValue && data.hasValue) {
    final loaded = data.requireValue;
    return [
      for (final site in sites.requireValue)
        if (draws(loaded, site.siteId)) LatLng(site.latitude, site.longitude),
    ];
  }
  final failed =
      (sites.hasError && !sites.hasValue) || (data.hasError && !data.hasValue);
  return failed ? const [] : null;
}

/// What a layer's switch says while the layer draws nothing: that its data
/// could not be read, or what [whyEmpty] gives for data with nothing to
/// draw. The legend says the same, but a phone's legend starts closed and
/// an open card replaces it. Nothing while the data loads.
List<String> siteMarkNotes<T>(
  AppLocalizations l10n,
  AsyncValue<T> data, {
  required List<String> Function(T data) whyEmpty,
}) {
  if (data.hasValue) return whyEmpty(data.requireValue);
  return data.hasError ? [l10n.insights_map_legend_loadFailed] : const [];
}

/// One layer's ink, as it is drawn on the map, for a legend row.
class SiteMarkSwatch extends StatelessWidget {
  const SiteMarkSwatch({super.key, required this.part, this.size = 28});

  final SiteMarkPart part;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SwatchPainter(part));
}

class _SwatchPainter extends CustomPainter {
  const _SwatchPainter(this.part);

  final SiteMarkPart part;

  @override
  void paint(Canvas canvas, Size size) =>
      part.paint(canvas, size.center(Offset.zero), 0, null);

  @override
  bool shouldRepaint(_SwatchPainter oldDelegate) => oldDelegate.part != part;
}
