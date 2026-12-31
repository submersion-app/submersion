import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/ordering/id_order.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/presentation/chart_presets/chart_preset_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_name_dialog.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_tile.dart';
import 'package:submersion/features/settings/presentation/widgets/chart_presets/chart_preset_write_error.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/fab_clearance.dart';
import 'package:submersion/shared/widgets/view_only_lock.dart';

/// Where the editor of the preset [presetId] lives.
String chartPresetEditorLocation(String presetId) =>
    '/settings/chart-presets/$presetId';

/// Settings > Appearance > Chart presets (issue #5504): the diver's named
/// dive profile chart presets in the order their rules are tried, then
/// Default. A view-only browser (issue #4165) lists them and can open one,
/// with nothing to add, move or delete.
class ChartPresetsPage extends ConsumerStatefulWidget {
  const ChartPresetsPage({super.key});

  @override
  ConsumerState<ChartPresetsPage> createState() => _ChartPresetsPageState();
}

class _ChartPresetsPageState extends ConsumerState<ChartPresetsPage> {
  /// The order the diver just dragged the list into, shown until the stored
  /// list catches up, so a dropped row does not jump back for a moment.
  List<String>? _droppedOrder;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final presets = ref.watch(chartPresetsProvider);
    // The stored list has caught up with whatever was dropped.
    ref.listen(chartPresetsProvider, (_, next) {
      final dropped = _droppedOrder;
      final stored = next.value;
      if (dropped == null || stored == null || next.isLoading) return;
      final ids = [for (final preset in stored) preset.id];
      // Kept through a reload that still holds the old order (some other
      // write's): only the dropped order arriving, or the list itself
      // changing, ends it.
      if (listEquals(ids, dropped) ||
          !setEquals(ids.toSet(), dropped.toSet())) {
        setState(() => _droppedOrder = null);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.settings_chartPresets_title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
          tooltip: l10n.common_action_back,
        ),
      ),
      floatingActionButton: offersLogbookChanges
          ? FloatingActionButton.extended(
              onPressed: _add,
              tooltip: l10n.settings_chartPresets_add,
              icon: const Icon(Icons.add),
              label: Text(l10n.settings_chartPresets_add),
            )
          : null,
      body: presets.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) => Center(child: Text('${l10n.common_label_error}: $e')),
        data: (stored) {
          final named = orderedByIds(stored, _droppedOrder, idOf: (p) => p.id);
          final ids = [for (final preset in named) preset.id];
          return CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: ViewOnlySettingsNote()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Spacing.s16,
                    Spacing.s16,
                    Spacing.s16,
                    Spacing.s8,
                  ),
                  child: Text(
                    // A view-only browser cannot reorder, so its help
                    // leaves the dragging out.
                    offersLogbookChanges
                        ? l10n.settings_chartPresets_help
                        : l10n.settings_chartPresets_helpViewOnly,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              SliverReorderableList(
                itemCount: named.length,
                onReorderItem: (oldIndex, newIndex) =>
                    _reorder(movedIdOrder(ids, oldIndex, newIndex)),
                // Not `context`: the row callbacks below keep the page's
                // context, which outlives a row a delete unmounts before
                // its snack bar shows.
                itemBuilder: (_, index) {
                  final preset = named[index];
                  return ChartPresetTile(
                    key: ValueKey('chart-preset-${preset.id}'),
                    preset: preset,
                    index: index,
                    onEdit: () =>
                        context.push(chartPresetEditorLocation(preset.id)),
                    onDelete: () => _delete(preset),
                  );
                },
              ),
              SliverPadding(
                padding: EdgeInsets.only(bottom: kFabListPadding.bottom),
                sliver: SliverToBoxAdapter(
                  child: DefaultChartPresetTile(
                    values: ref.watch(defaultChartPresetValuesProvider),
                    onEdit: () => context.push(
                      chartPresetEditorLocation(kDefaultChartPresetId),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _reorder(List<String> orderedIds) async {
    // Shown at once, before anything is awaited: otherwise the dropped row
    // is drawn back in its old place until the write lands.
    setState(() => _droppedOrder = orderedIds);
    final repository = ref.read(chartPresetRepositoryProvider);
    final failure = ChartPresetWriteError.of(context);
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (diverId != null) await repository.reorder(diverId, orderedIds);
    } catch (error) {
      // Not stored: the list goes back to the order that is, and says why.
      if (!mounted) return;
      setState(() => _droppedOrder = null);
      failure.show(error);
      return;
    }
    // The reload ends the dropped order: it arrives in that order, or, with
    // no diver to store it for, as a list that no longer holds these rows.
    if (mounted) ref.invalidate(chartPresetsProvider);
  }

  /// Asks for a name, adds a preset holding Default's values with no rule
  /// at the end of the list, and opens it.
  Future<void> _add() async {
    final name = await showChartPresetNameDialog(
      context,
      title: context.l10n.settings_chartPresets_addDialog_title,
      confirmLabel: context.l10n.common_action_add,
    );
    if (name == null || !mounted) return;
    final failure = ChartPresetWriteError.of(context);
    final ChartPreset created;
    try {
      final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
      if (diverId == null || !mounted) return;
      created = await ref
          .read(chartPresetRepositoryProvider)
          .create(
            diverId: diverId,
            name: name,
            values: ref.read(defaultChartPresetValuesProvider),
          );
    } catch (error) {
      // Nothing was added: the list stays as it is, and says why.
      failure.show(error);
      return;
    }
    if (!mounted) return;
    ref.invalidate(chartPresetsProvider);
    await context.push(chartPresetEditorLocation(created.id));
  }

  /// Deletes [preset] at once, with an Undo that puts it back in its place.
  Future<void> _delete(ChartPreset preset) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    // Read through the container, not this page's ref: the snack bar
    // outlives the page, so Undo can be tapped after the diver leaves it.
    final container = ProviderScope.containerOf(context, listen: false);
    // Made now: the page may be gone when a write fails.
    final failure = ChartPresetWriteError.of(context);
    try {
      await ref.read(chartPresetRepositoryProvider).delete(preset.id);
    } catch (error) {
      // Not deleted: the row stays, and the diver is told why.
      failure.show(error);
      return;
    }
    // Through the container: the page may have been left meanwhile.
    container.invalidate(chartPresetsProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.settings_chartPresets_deleted(preset.name)),
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: l10n.diveRoles_order_undo,
            onPressed: () async {
              // The preset belongs to the diver who deleted it: an Undo
              // tapped after a switch to another profile must not put it in
              // front of them.
              try {
                final active = await container.read(
                  validatedCurrentDiverIdProvider.future,
                );
                if (active != preset.diverId) return;
                await container
                    .read(chartPresetRepositoryProvider)
                    .restore(preset);
              } catch (error) {
                // Not put back: the snack bar has closed, so say so.
                failure.show(error);
                return;
              }
              container.invalidate(chartPresetsProvider);
            },
          ),
        ),
      );
  }
}
