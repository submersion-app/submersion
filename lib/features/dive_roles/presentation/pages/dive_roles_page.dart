import 'package:flutter/material.dart';
import 'package:submersion/core/built_ins/built_in_catalog.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/ordering/id_order.dart';

import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_roles/presentation/providers/dive_role_providers.dart';
import 'package:submersion/features/dive_roles/presentation/widgets/dive_role_tile.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/hidden_built_ins_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/built_in_show_column.dart';
import 'package:submersion/shared/widgets/fab_clearance.dart';

/// Settings page managing the per-dive role vocabulary (#551): built-in
/// roles can be hidden from the pickers; custom roles can be added, renamed,
/// and deleted (delete is blocked while any dive references the role).
/// Every role is listed in the diver's own order (issue #5581): dragging a
/// row's handle sets that order, and the app bar's reset returns it to the
/// default, built-ins first.
class DiveRolesPage extends ConsumerStatefulWidget {
  const DiveRolesPage({super.key});

  @override
  ConsumerState<DiveRolesPage> createState() => _DiveRolesPageState();
}

class _DiveRolesPageState extends ConsumerState<DiveRolesPage> {
  /// Brings a role added with the button into view. A new role always
  /// lands last (after every ordered role, and after the built-ins in the
  /// default order), which on a phone is below the fold.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final diveRolesAsync = ref.watch(diveRoleListNotifierProvider);
    final hidden = ref.watch(
      hiddenBuiltInIdsProvider(BuiltInCatalog.diveRoles),
    );
    final order = ref.watch(diveRoleOrderProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(context.l10n.diveRoles_appBar_title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
          tooltip: context.l10n.common_action_back,
        ),
        actions: [
          IconButton(
            key: const Key('dive-roles-reset'),
            icon: const Icon(Icons.restart_alt),
            tooltip: context.l10n.diveRoles_order_reset,
            // Nothing to reset while the order is already the default.
            onPressed: order == null ? null : () => _reset(context, ref, order),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddDiveRoleDialog(context, ref),
        tooltip: context.l10n.diveRoles_addTooltip,
        icon: const Icon(Icons.add),
        label: Text(context.l10n.diveRoles_addTooltip),
      ),
      body: diveRolesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, st) =>
            Center(child: Text('${context.l10n.common_label_error}: $e')),
        data: (diveRoles) {
          final ordered = orderedByIds(diveRoles, order, idOf: (r) => r.id);
          final ids = [for (final r in ordered) r.id];

          return CustomScrollView(
            controller: _scroll,
            slivers: [
              // Labels the Show switches on the built-in rows.
              const SliverToBoxAdapter(child: BuiltInShowColumnHeader()),
              SliverPadding(
                padding: EdgeInsets.only(bottom: kFabListPadding.bottom),
                sliver: SliverReorderableList(
                  itemCount: ordered.length,
                  // The first drag writes the whole list as displayed, so
                  // every role, hidden built-ins included, keeps its place.
                  onReorderItem: (oldIndex, newIndex) => ref
                      .read(settingsProvider.notifier)
                      .setDiveRoleOrder(movedIdOrder(ids, oldIndex, newIndex)),
                  // Not `context`: the row callbacks below must keep the
                  // page's context, which outlives a row that a delete or a
                  // reload unmounts before their snack bars show.
                  itemBuilder: (_, index) {
                    final role = ordered[index];
                    return DiveRoleTile(
                      key: ValueKey('dive-role-${role.id}'),
                      role: role,
                      index: index,
                      isHidden: role.isBuiltIn && hidden.contains(role.id),
                      onRename: () => _showRenameDialog(context, ref, role),
                      onDelete: () => _confirmDelete(context, ref, role),
                      onShownChanged: (shown) => ref
                          .read(settingsProvider.notifier)
                          .setBuiltInHidden(
                            BuiltInCatalog.diveRoles,
                            role.id,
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

  /// Returns to the default order, with an Undo that restores [previous].
  void _reset(BuildContext context, WidgetRef ref, List<String> previous) {
    ref.read(settingsProvider.notifier).resetDiveRoleOrder();
    final l10n = context.l10n;
    // Read through the container, not this page's ref: the snack bar
    // outlives the page, so Undo can be tapped after the diver leaves it.
    final container = ProviderScope.containerOf(context, listen: false);
    // The order belongs to the diver who reset it: an Undo tapped after a
    // switch to another profile must not write it into theirs.
    final diverId = ref.read(currentDiverIdProvider);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.diveRoles_order_resetDone),
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: l10n.diveRoles_order_undo,
            onPressed: () {
              if (container.read(currentDiverIdProvider) != diverId) return;
              container
                  .read(settingsProvider.notifier)
                  .setDiveRoleOrder(previous);
            },
          ),
        ),
      );
  }

  Future<void> _showAddDiveRoleDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result = await _showNameDialog(
      context,
      title: context.l10n.diveRoles_addDialog_title,
      confirmLabel: context.l10n.diveRoles_addDialog_addButton,
    );
    if (result == null || result.isEmpty) return;

    try {
      final notifier = ref.read(diveRoleListNotifierProvider.notifier);
      await notifier.addDiveRoleByName(result);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.diveRoles_snackbar_added(result)),
          ),
        );
      }
      _revealLastRole();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.diveRoles_snackbar_errorAdding(e.toString()),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  /// Scrolls to the end of the list once the frame that lists a new role
  /// is laid out, so the role the diver just added is on screen.
  void _revealLastRole() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    WidgetRef ref,
    DiveRole role,
  ) async {
    final result = await _showNameDialog(
      context,
      title: context.l10n.diveRoles_renameDialog_title,
      confirmLabel: context.l10n.common_action_save,
      initialValue: role.name,
    );
    if (result == null || result.isEmpty || result == role.name) return;

    try {
      await ref
          .read(diveRoleListNotifierProvider.notifier)
          .renameDiveRole(role.id, result);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${context.l10n.common_label_error}: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<String?> _showNameDialog(
    BuildContext context, {
    required String title,
    required String confirmLabel,
    String? initialValue,
  }) {
    final nameController = TextEditingController(text: initialValue);
    final formKey = GlobalKey<FormState>();

    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: nameController,
            autofocus: true,
            decoration: InputDecoration(
              labelText: dialogContext.l10n.diveRoles_addDialog_nameLabel,
              hintText: dialogContext.l10n.diveRoles_addDialog_nameHint,
            ),
            textCapitalization: TextCapitalization.words,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return dialogContext.l10n.diveRoles_addDialog_nameValidation;
              }
              return null;
            },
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
                Navigator.of(dialogContext).pop(nameController.text.trim());
              }
            },
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    DiveRole role,
  ) async {
    // Deleting a role that any dive still references would orphan those
    // rows, so it is blocked outright rather than cascaded.
    final notifier = ref.read(diveRoleListNotifierProvider.notifier);
    final inUse = await notifier.isDiveRoleInUse(role.id);

    if (!context.mounted) return;

    if (inUse) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.diveRoles_snackbar_cannotDelete(role.name),
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.l10n.diveRoles_deleteDialog_title),
        content: Text(
          dialogContext.l10n.diveRoles_deleteDialog_content(role.name),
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
        await notifier.deleteDiveRole(role.id);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.l10n.diveRoles_snackbar_deleted(role.name)),
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${context.l10n.common_label_error}: $e'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }
}
