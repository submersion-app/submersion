import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/text/join_sentences.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/services/divinglog_note_cleanup_service.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/widgets/inbox_progress_dialog.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The overflow menu's entry for cleaning imported notes (issue #6332).
const Key cleanImportNotesKey = Key('quality-clean-import-notes');

/// The active diver's dives whose notes carry needless Diving Log lines. The
/// family key is the inbox's dive filter, as the page was given it: comma
/// separated ids, or null for the whole log.
final needlessImportNotesProvider = FutureProvider.autoDispose
    .family<List<String>, String?>((ref, filter) async {
      final service = DivingLogNoteCleanupService();
      ref.invalidateSelfWhen(service.watchChanges());
      final diverId = await ref.watch(validatedCurrentDiverIdProvider.future);
      return service.affectedDives(
        diverId: diverId,
        scopeDiveIds: filter == null || filter.isEmpty
            ? null
            : filter.split(',').toSet(),
      );
    });

/// Confirms the number of dives, cleans their notes in one change log
/// operation and offers one Undo for the whole run.
Future<void> runCleanImportNotes(
  BuildContext context, {
  required List<String> diveIds,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context, rootNavigator: true);
  if (await _confirm(context, diveIds.length) != true || !context.mounted) {
    return;
  }
  final progress = showInboxProgress(context);
  final DivingLogNoteCleanupResult result;
  try {
    result = await DivingLogNoteCleanupService().clean(
      diveIds,
      onProgress: (done, total) =>
          progress.value = total == 0 ? null : done / total,
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $e')),
    );
    return;
  } finally {
    navigator.pop();
    progress.dispose();
  }
  void refresh() {
    for (final id in result.diveIds) {
      container.invalidate(diveProvider(id));
    }
    container
      ..invalidate(paginatedDiveListProvider)
      ..invalidate(divesProvider)
      ..invalidate(needlessImportNotesProvider);
  }

  refresh();
  _showResult(
    messenger,
    l10n,
    result,
    onUndo: () async {
      // Notes edited since keep the edit.
      final whole = await undoChangeLogOperation(
        result.operationId,
        includeChangedSince: false,
      );
      refresh();
      if (!whole) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.changeLog_undoIncomplete)),
        );
      }
    },
  );
}

Future<bool?> _confirm(BuildContext context, int count) {
  final l10n = context.l10n;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(l10n.dataQuality_importNotes_title(count)),
      content: Text(l10n.dataQuality_importNotes_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.dataQuality_redundantSources_confirm),
        ),
      ],
    ),
  );
}

void _showResult(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  DivingLogNoteCleanupResult result, {
  required Future<void> Function() onUndo,
}) {
  final changed = result.diveIds.length;
  final text = changed == 0 && result.failed == 0
      ? l10n.dataQuality_repair_noChange
      : joinSentences([
          l10n.dataQuality_importNotes_done(changed),
          if (result.failed > 0) l10n.dataQuality_bulk_failed(result.failed),
        ], l10n.localeName);
  messenger.showSnackBar(
    SnackBar(
      duration: inboxDestructiveUndoWindow,
      persist: false,
      content: Text(text),
      action: result.operationId == null
          ? null
          : SnackBarAction(
              label: l10n.dataQuality_action_undo,
              onPressed: () => unawaited(onUndo()),
            ),
    ),
  );
}
