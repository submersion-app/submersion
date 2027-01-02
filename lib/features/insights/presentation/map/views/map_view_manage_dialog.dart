import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/map/views/map_view_save_dialog.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_view_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

const _log = LoggerService('MapViewDialogs');

/// The dialog's width where the screen has room for it.
const double _width = 400;

/// Renames and deletes the diver's saved map views.
Future<void> showMapViewManageDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const _ManageDialog());

class _ManageDialog extends ConsumerStatefulWidget {
  const _ManageDialog();

  @override
  ConsumerState<_ManageDialog> createState() => _ManageDialogState();
}

class _ManageDialogState extends ConsumerState<_ManageDialog> {
  bool _deleteFailed = false;

  Future<void> _delete(InsightsMapView view) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) {
        final l10n = context.l10n;
        return AlertDialog(
          title: Text(l10n.insights_map_view_deleteTitle),
          content: Text(l10n.savedQueries_deleteDialog_content(view.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.common_action_cancel),
            ),
            FilledButton(
              key: const ValueKey('insights_map_view_deleteButton'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.savedQueries_deleteTooltip),
            ),
          ],
        );
      },
    );
    if (sure != true || !mounted) return;
    setState(() => _deleteFailed = false);
    try {
      await ref.read(insightsMapViewRepositoryProvider).delete(view.id);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete a map view',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _deleteFailed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final views = ref.watch(insightsMapViewsProvider);
    return AlertDialog(
      title: Text(l10n.insights_map_view_manage),
      scrollable: true,
      content: SizedBox(
        width: _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_deleteFailed)
              MapViewFailure(l10n.insights_map_view_deleteFailed),
            for (final view in views)
              ListTile(
                key: ValueKey('insights_map_view_row_${view.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  view.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: l10n.connections_savedMap_rename,
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => _RenameDialog(view: view),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.savedQueries_deleteTooltip,
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete(view),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_close),
        ),
      ],
    );
  }
}

class _RenameDialog extends ConsumerStatefulWidget {
  const _RenameDialog({required this.view});

  final InsightsMapView view;

  @override
  ConsumerState<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends ConsumerState<_RenameDialog> {
  late final _name = TextEditingController(text: widget.view.name);
  String? _error;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _rename() async {
    final problem = mapViewNameProblem(_name.text, [
      for (final v in ref.read(insightsMapViewsProvider))
        if (v.id != widget.view.id) v.name,
    ]);
    if (problem != null) {
      setState(() => _error = mapViewNameError(context.l10n, problem));
      return;
    }
    setState(() => _failed = false);
    try {
      await ref
          .read(insightsMapViewRepositoryProvider)
          .rename(widget.view.id, _name.text.trim());
      if (mounted) Navigator.of(context).pop();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to rename a map view',
        error: e,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.connections_savedMap_rename),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('insights_map_view_renameName'),
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l10n.connections_savedMap_nameLabel,
              errorText: _error,
            ),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _rename(),
          ),
          if (_failed) MapViewFailure(l10n.insights_map_view_saveFailed),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          key: const ValueKey('insights_map_view_renameButton'),
          onPressed: _rename,
          child: Text(l10n.common_action_save),
        ),
      ],
    );
  }
}
