import 'dart:async';

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_sweep_providers.dart';
import 'package:submersion/features/media_store/presentation/widgets/media_transfers_suspended_notice.dart';
import 'package:submersion/features/media_store/presentation/widgets/transfers_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_state.dart';

/// Queue visibility (design spec section 9): active, waiting, and failed
/// transfers with per-entry retry, a clear-completed action, and bulk
/// selection. The list itself lives in [TransfersView]; this page owns the
/// selection state and passes it down.
///
/// Settings opens it as Uploads, its own name for the queue. The Media
/// section's Transfers button opens it with [title] set, so the page is
/// called what the button that opened it says (#4587).
class TransfersPage extends ConsumerStatefulWidget {
  const TransfersPage({super.key, this.title});

  /// The app bar's title when not selecting; null shows Uploads.
  final String? title;

  @override
  ConsumerState<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends ConsumerState<TransfersPage> {
  /// Owns the bulk-selection state machine for this page.
  ///
  /// Queue ids are ints, so they are stringified on the way in and parsed on
  /// the way out; the controller is id-based and type-agnostic.
  final SelectionController _selection = SelectionController();

  bool get _isSelectionMode => _selection.value.isActive;
  Set<String> get _selectedIds => _selection.value.checkedIds;

  @override
  void initState() {
    super.initState();
    // Opening this page resumes the queue (issue #1270).
    //
    // The dashboard's "N uploads pending" chip pushes straight here, and this
    // route is a plain `builder` nested under photos-media, so the Photos &
    // videos page (whose status line resolves the runtime, and which is
    // therefore the app's only reliable drain trigger) never runs on the way
    // in. Someone arriving to ask why nothing is uploading was shown the
    // stuck rows and nothing else.
    //
    // Resolving the runtime IS the kick: see the unawaited worker.drain() at
    // the end of mediaStoreRuntimeProvider. Deliberately a read from
    // initState rather than a watch in build whose value is thrown away - the
    // list's rebuilds have nothing to do with the store's lifecycle, and the
    // intent should not have to be inferred from an unused expression.
    unawaited(ref.read(mediaStoreRuntimeProvider.future));
  }

  /// Retry is safe only for a terminally failed entry. A `transferring` row
  /// must never be retried: the worker still holds it and a requeue would
  /// upload the same asset twice.
  static bool _isRetryable(MediaTransferQueueEntry e) =>
      e.state == 'failed' || (e.state == 'pending' && e.errorMessage != null);

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entries = ref.watch(mediaTransferEntriesProvider);
    final rows = entries.value ?? const <MediaTransferQueueEntry>[];
    final selectableIds = rows.map((e) => e.id.toString()).toList();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _selection.pruneToSettled(
          entries,
          (rows) => rows.map((e) => e.id.toString()),
        );
      }
    });

    return SelectableListScope(
      controller: _selection,
      selectableIds: selectableIds,
      child: ValueListenableBuilder<SelectionState>(
        valueListenable: _selection,
        builder: (context, selection, _) => Scaffold(
          appBar: selection.isActive
              ? SelectionAppBar(
                  controller: _selection,
                  selectableIds: selectableIds,
                  actions: [
                    BulkAction(
                      id: 'retry',
                      icon: Icons.refresh,
                      label: l10n.settings_mediaStorage_transfers_retry,
                      // One retryable row is enough: Select all takes in
                      // done and waiting rows too, and _retrySelected skips
                      // them (issue #6291).
                      isEnabled: (ids) => rows.any(
                        (e) => ids.contains(e.id.toString()) && _isRetryable(e),
                      ),
                      onInvoke: () => _retrySelected(rows),
                    ),
                  ],
                  shell: SelectionBarShell.appBar,
                  onDelete: () => _confirmAndDelete(rows),
                )
              : AppBar(
                  title: Text(widget.title ?? l10n.settings_photos_uploads),
                  actions: [
                    IconButton(
                      key: const ValueKey('enter_selection'),
                      icon: const Icon(Icons.checklist),
                      tooltip: l10n.common_selection_enterTooltip,
                      onPressed: _selection.enterExplicit,
                    ),
                    IconButton(
                      key: const Key('transfers-clear-done'),
                      tooltip:
                          l10n.settings_mediaStorage_transfers_clearCompleted,
                      icon: const Icon(Icons.clear_all),
                      onPressed: () => ref
                          .read(mediaTransferQueueRepositoryProvider)
                          .deleteDone(),
                    ),
                  ],
                ),
          // The notice lives here rather than inside TransfersView: it
          // watches the runtime, which this page builds deliberately (see
          // initState), so the view stays a plain list that starts no drain,
          // queue reclaim or verify sweep on its own.
          body: Column(
            children: [
              const MediaTransfersSuspendedNotice(),
              Expanded(
                child: TransfersView(
                  isSelectionMode: _isSelectionMode,
                  selectedIds: _selectedIds,
                  onToggle: _selection.toggle,
                  onRangeSelectTo: (id) =>
                      _selection.extendTo(id, selectableIds),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Retry every checked entry that [_isRetryable], leaving the rest of the
  /// selection alone. Lifts the per-row retry wholesale, including the
  /// negative-cache clear: without it the requeue drains straight back into
  /// the same failure.
  Future<BulkActionOutcome> _retrySelected(
    List<MediaTransferQueueEntry> rows,
  ) async {
    final ids = _selectedIds.map(int.parse).toSet();
    final retryable = rows
        .where((e) => ids.contains(e.id) && _isRetryable(e))
        .toList();
    if (retryable.isEmpty) return BulkActionOutcome.cancelled;

    final assetCache = ref.read(localAssetCacheRepositoryProvider);
    final queue = ref.read(mediaTransferQueueRepositoryProvider);
    _selection.exit();

    for (final entry in retryable) {
      await assetCache.clearEntry(entry.mediaId);
      await queue.retry(entry.id);
    }
    final runtime = await ref.read(mediaStoreRuntimeProvider.future);
    await runtime?.worker?.drain();
    return BulkActionOutcome.completed;
  }

  Future<BulkActionOutcome> _confirmAndDelete(
    List<MediaTransferQueueEntry> rows,
  ) async {
    final ids = _selectedIds.map(int.parse).toList();
    if (ids.isEmpty) return BulkActionOutcome.cancelled;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.common_bulkDelete_title(ids.length)),
        content: Text(ctx.l10n.common_bulkDelete_body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: Text(ctx.l10n.common_action_delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return BulkActionOutcome.cancelled;

    final messenger = ScaffoldMessenger.of(context);
    final queue = ref.read(mediaTransferQueueRepositoryProvider);
    _selection.exit();
    // The worker abandons any resumable session the rows held. Without a
    // runtime (none attached, or one that cannot be built, which is when
    // stuck rows most need clearing) the rows still go; their sessions are
    // left to the verify sweep's reap.
    MediaStoreWorker? worker;
    try {
      worker =
          (await ref
                  .read(mediaStoreRuntimeProvider.future)
                  .timeout(ref.read(mediaStoreRuntimeWaitProvider)))
              ?.worker;
    } catch (_) {
      worker = null;
    }
    if (worker != null) {
      await worker.deleteEntries(ids.toList());
    } else {
      for (final id in ids) {
        await queue.delete(id);
      }
    }
    if (!mounted) return BulkActionOutcome.completed;
    messenger.showSnackBar(
      SnackBar(
        content: Text(context.l10n.common_bulkDelete_snackbar(ids.length)),
      ),
    );
    return BulkActionOutcome.completed;
  }
}
