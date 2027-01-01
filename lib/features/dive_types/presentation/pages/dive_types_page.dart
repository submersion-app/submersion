import 'package:flutter/material.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/dive_types/domain/dive_type_order.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/dive_types/presentation/dive_type_display.dart';
import 'package:submersion/features/dive_types/presentation/providers/dive_type_providers.dart';
import 'package:submersion/features/dive_types/presentation/widgets/dive_type_tile.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';
import 'package:submersion/shared/widgets/built_in_show_column.dart';
import 'package:submersion/shared/widgets/fab_clearance.dart';

/// Settings > Dive Types: every dive type, built-in and custom, in the
/// diver's own order (issue #5418). Dragging a row's handle sets that order;
/// the app bar's reset returns it to alphabetical.
class DiveTypesPage extends ConsumerWidget {
  const DiveTypesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diveTypesAsync = ref.watch(diveTypeListNotifierProvider);
    final hidden = ref.watch(
      hiddenBuiltInIdsProvider(BuiltInCatalog.diveTypes),
    );
    final order = ref.watch(diveTypeOrderProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.diveTypes_appBar_title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
          tooltip: context.l10n.common_action_back,
        ),
        actions: [
          IconButton(
            key: const Key('dive-types-reset'),
            icon: const Icon(Icons.restart_alt),
            tooltip: context.l10n.diveTypes_order_reset,
            // Nothing to reset while the order is already alphabetical.
            onPressed: order == null ? null : () => _reset(context, ref, order),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddDiveTypeDialog(context, ref),
        tooltip: context.l10n.diveTypes_addTooltip,
        icon: const Icon(Icons.add),
        label: Text(context.l10n.diveTypes_addTooltip),
      ),
      body: diveTypesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) =>
            Center(child: Text('${context.l10n.common_label_error}: $e')),
        data: (diveTypes) {
          final l10n = context.l10n;
          final ordered = orderDiveTypes(
            diveTypes,
            order,
            idOf: (t) => t.id,
            nameOf: (t) => t.localizedName(l10n),
          );
          final ids = [for (final t in ordered) t.id];

          return CustomScrollView(
            slivers: [
              // Labels the Show switches on the built-in rows.
              const SliverToBoxAdapter(child: BuiltInShowColumnHeader()),
              SliverPadding(
                padding: EdgeInsets.only(bottom: kFabListPadding.bottom),
                sliver: SliverReorderableList(
                  onReorderStart: AppHaptics.of(context).reorderLifted,
                  onReorderEnd: AppHaptics.of(context).reorderDropped,

                  itemCount: ordered.length,
                  // The first drag writes the whole list as displayed, so
                  // every type, hidden built-ins included, keeps its place.
                  onReorderItem: (oldIndex, newIndex) => ref
                      .read(settingsProvider.notifier)
                      .setDiveTypeOrder(
                        movedDiveTypeOrder(ids, oldIndex, newIndex),
                      ),
                  // Not `context`: the row callbacks below must keep the
                  // page's context, which outlives a row that a delete or a
                  // reload unmounts before their snack bars show.
                  itemBuilder: (_, index) {
                    final type = ordered[index];
                    return DiveTypeTile(
                      key: ValueKey('dive-type-${type.id}'),
                      diveType: type,
                      index: index,
                      isHidden: type.isBuiltIn && hidden.contains(type.id),
                      onEdit: () => _showEditDiveTypeDialog(context, ref, type),
                      onDelete: () => _confirmDelete(context, ref, type),
                      onShownChanged: (shown) => ref
                          .read(settingsProvider.notifier)
                          .setBuiltInHidden(
                            BuiltInCatalog.diveTypes,
                            type.id,
                            !shown,
                          ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Returns to alphabetical order, with an Undo that restores [previous].
  void _reset(BuildContext context, WidgetRef ref, List<String> previous) {
    ref.read(settingsProvider.notifier).resetDiveTypeOrder();
    final l10n = context.l10n;
    // Read through the container, not this page's ref: the snack bar
    // outlives the page, so Undo can be tapped after the diver leaves it.
    final container = ProviderScope.containerOf(context, listen: false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.diveTypes_order_resetDone),
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: l10n.diveTypes_order_undo,
            onPressed: () => container
                .read(settingsProvider.notifier)
                .setDiveTypeOrder(previous),
          ),
        ),
      );
  }

  Future<void> _showAddDiveTypeDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final nameController = TextEditingController();
    final shortNameController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<({String name, String? shortName})>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(dialogContext.l10n.diveTypes_addDialog_title),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: dialogContext.l10n.diveTypes_addDialog_nameLabel,
                  hintText: dialogContext.l10n.diveTypes_addDialog_nameHint,
                ),
                textCapitalization: TextCapitalization.words,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return dialogContext
                        .l10n
                        .diveTypes_addDialog_nameValidation;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: shortNameController,
                decoration: InputDecoration(
                  labelText:
                      dialogContext.l10n.diveTypes_addDialog_shortNameLabel,
                  hintText:
                      dialogContext.l10n.diveTypes_addDialog_shortNameHint,
                  helperText:
                      dialogContext.l10n.diveTypes_addDialog_shortNameHelper,
                  helperMaxLines: 2,
                ),
                textCapitalization: TextCapitalization.words,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(dialogContext.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(dialogContext).pop((
                  name: nameController.text.trim(),
                  shortName: shortNameController.text.trim().isEmpty
                      ? null
                      : shortNameController.text.trim(),
                ));
              }
            },
            child: Text(dialogContext.l10n.diveTypes_addDialog_addButton),
          ),
        ],
      ),
    );

    if (result != null && result.name.isNotEmpty) {
      try {
        final notifier = ref.read(diveTypeListNotifierProvider.notifier);
        await notifier.addDiveTypeByName(
          result.name,
          shortName: result.shortName,
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.l10n.diveTypes_snackbar_added(result.name)),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.diveTypes_snackbar_errorAdding(e.toString()),
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  /// Edit an existing dive type: name and short name for custom types (the
  /// name field is disabled for built-ins, whose protected core definition
  /// updateDiveType refuses to touch), plus the two badge-row visibility
  /// checkboxes, which are editable on every type regardless of isBuiltIn --
  /// visibility is a per-diver display preference, not part of that
  /// protected definition.
  Future<void> _showEditDiveTypeDialog(
    BuildContext context,
    WidgetRef ref,
    DiveTypeEntity diveType,
  ) async {
    final canEditName = !diveType.isBuiltIn;
    // Built-in names are disabled for editing, so show the localized name
    // (matching the list tile) rather than the seeded English DB value --
    // otherwise a German-locale diver would see "Wreck" instead of
    // "Wracktauchen" in a field they can't even change.
    final nameController = TextEditingController(
      text: canEditName ? diveType.name : diveType.localizedName(context.l10n),
    );
    final shortNameController = TextEditingController(
      text: diveType.shortName ?? '',
    );
    final formKey = GlobalKey<FormState>();
    var showInDetailHeader = diveType.showInDetailHeader;
    var showInListView = diveType.showInListView;

    final result =
        await showDialog<
          ({
            String name,
            String? shortName,
            bool showInDetailHeader,
            bool showInListView,
          })
        >(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, setState) => AlertDialog(
              title: Text(dialogContext.l10n.diveTypes_editDialog_title),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: nameController,
                      enabled: canEditName,
                      autofocus: canEditName,
                      decoration: InputDecoration(
                        labelText:
                            dialogContext.l10n.diveTypes_addDialog_nameLabel,
                        helperText: canEditName
                            ? null
                            : dialogContext
                                  .l10n
                                  .diveTypes_editDialog_builtInNameHelper,
                        helperMaxLines: 2,
                      ),
                      textCapitalization: TextCapitalization.words,
                      validator: canEditName
                          ? (value) {
                              if (value == null || value.trim().isEmpty) {
                                return dialogContext
                                    .l10n
                                    .diveTypes_addDialog_nameValidation;
                              }
                              return null;
                            }
                          : null,
                    ),
                    if (canEditName) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: shortNameController,
                        decoration: InputDecoration(
                          labelText: dialogContext
                              .l10n
                              .diveTypes_addDialog_shortNameLabel,
                          hintText: dialogContext
                              .l10n
                              .diveTypes_addDialog_shortNameHint,
                          helperText: dialogContext
                              .l10n
                              .diveTypes_addDialog_shortNameHelper,
                          helperMaxLines: 2,
                        ),
                        textCapitalization: TextCapitalization.words,
                      ),
                    ],
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      value: showInDetailHeader,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        dialogContext.l10n.diveTypes_showInHeaderLabel,
                      ),
                      subtitle: Text(
                        dialogContext.l10n.diveTypes_showInHeaderTooltip,
                      ),
                      onChanged: (value) =>
                          setState(() => showInDetailHeader = value ?? true),
                    ),
                    CheckboxListTile(
                      value: showInListView,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text(dialogContext.l10n.diveTypes_showInListLabel),
                      subtitle: Text(
                        dialogContext.l10n.diveTypes_showInListTooltip,
                      ),
                      onChanged: (value) =>
                          setState(() => showInListView = value ?? true),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(dialogContext.l10n.common_action_cancel),
                ),
                FilledButton(
                  onPressed: () {
                    if (!canEditName || formKey.currentState!.validate()) {
                      Navigator.of(dialogContext).pop((
                        name: nameController.text.trim(),
                        shortName: shortNameController.text.trim().isEmpty
                            ? null
                            : shortNameController.text.trim(),
                        showInDetailHeader: showInDetailHeader,
                        showInListView: showInListView,
                      ));
                    }
                  },
                  child: Text(
                    dialogContext.l10n.diveTypes_editDialog_saveButton,
                  ),
                ),
              ],
            ),
          ),
        );

    if (result == null) return;

    try {
      final notifier = ref.read(diveTypeListNotifierProvider.notifier);
      if (canEditName) {
        await notifier.updateDiveType(
          diveType.copyWith(
            name: result.name,
            shortName: result.shortName,
            showInDetailHeader: result.showInDetailHeader,
            showInListView: result.showInListView,
          ),
        );
      } else {
        await notifier.setDiveTypeVisibility(
          diveType.id,
          showInDetailHeader: result.showInDetailHeader,
          showInListView: result.showInListView,
        );
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.diveTypes_snackbar_updated(result.name)),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.diveTypes_snackbar_errorUpdating(e.toString()),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    DiveTypeEntity diveType,
  ) async {
    // Check if dive type is in use
    final notifier = ref.read(diveTypeListNotifierProvider.notifier);
    final inUse = await notifier.isDiveTypeInUse(diveType.id);

    if (!context.mounted) return;

    if (inUse) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.diveTypes_snackbar_cannotDelete(diveType.name),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.diveTypes_deleteDialog_title),
        content: Text(
          dialogContext.l10n.diveTypes_deleteDialog_content(diveType.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: Text(dialogContext.l10n.common_action_delete),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await notifier.deleteDiveType(diveType.id);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.diveTypes_snackbar_deleted(diveType.name),
              ),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.l10n.diveTypes_snackbar_errorDeleting(e.toString()),
              ),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }
}
