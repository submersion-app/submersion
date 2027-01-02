import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/map/layers/sites_option_rows.dart';
import 'package:submersion/features/insights/presentation/map/views/map_view_manage_dialog.dart';
import 'package:submersion/features/insights/presentation/map/views/map_view_save_dialog.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_view_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The layers panel's first row (issue #6431): the view the map is on, and
/// the diver's saved views to switch to. It reads like the group menu above
/// Insights: what is named is worked out from the map, so changing a layer
/// leaves the view.
class MapViewMenu extends ConsumerWidget {
  const MapViewMenu({
    super.key,
    required this.readCamera,
    required this.moveCamera,
  });

  final MapViewCamera Function() readCamera;
  final void Function(MapViewCamera camera) moveCamera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final active = ref.watch(activeMapViewProvider);
    final views = ref.watch(insightsMapViewsProvider);

    void apply(MapViewSetup setup, {InsightsMapView? view}) {
      applyMapViewSetup(ref, setup);
      ref.read(lastMapViewIdProvider.notifier).state = view?.id;
      if (view?.camera case final camera?) moveCamera(camera);
    }

    PopupMenuItem<VoidCallback> item(
      String label, {
      required VoidCallback onTap,
      bool selected = false,
      bool enabled = true,
    }) => PopupMenuItem<VoidCallback>(
      value: onTap,
      enabled: enabled,
      child: Semantics(
        selected: selected,
        child: Row(
          children: [
            SizedBox(
              width: Spacing.s32,
              child: selected
                  ? const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Icon(Icons.check, size: 18),
                    )
                  : null,
            ),
            Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s16,
        Spacing.s4,
        Spacing.s16,
        0,
      ),
      child: sitesOptionField(
        context,
        l10n.insights_map_view_label,
        PopupMenuButton<VoidCallback>(
          key: const ValueKey('insights_map_view_menu'),
          tooltip: l10n.insights_map_view_choose,
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            item(
              l10n.insights_map_view_default,
              selected: active is ActiveMapViewDefault,
              onTap: () => apply(defaultMapViewSetup()),
            ),
            for (final view in views)
              item(
                view.name,
                selected:
                    active is ActiveMapViewSaved && active.view.id == view.id,
                onTap: () => apply(view.setup, view: view),
              ),
            if (offersLogbookChanges) ...[
              const PopupMenuDivider(),
              item(
                l10n.insights_map_view_save,
                // With no diver there is nobody to save it for.
                enabled: ref.read(mapViewDiverProvider) != null,
                onTap: () => showMapViewSaveDialog(context, readCamera),
              ),
              if (views.isNotEmpty)
                item(
                  l10n.insights_map_view_manage,
                  onTap: () => showMapViewManageDialog(context),
                ),
            ],
          ],
          child: Row(
            children: [
              Expanded(
                child: Text(
                  switch (active) {
                    ActiveMapViewDefault() => l10n.insights_map_view_default,
                    ActiveMapViewSaved(:final view) => view.name,
                    ActiveMapViewCustom() => l10n.insights_map_view_custom,
                  },
                  key: const ValueKey('insights_map_view_active'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyMedium,
                ),
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}
