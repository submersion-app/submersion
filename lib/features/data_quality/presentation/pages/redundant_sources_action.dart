import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/text/join_sentences.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/services/redundant_file_source_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/dive_log/presentation/helpers/refresh_after_source_removal.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The inbox toolbar's "Remove redundant file sources" button (issue #4574).
const Key removeRedundantSourcesKey = Key('quality-remove-redundant-sources');

/// The service the inbox removes redundant sources through, writing findings
/// via the page's repository so a test's fake sees the resolutions.
RedundantFileSourceService redundantFileSourceServiceFor(WidgetRef ref) =>
    RedundantFileSourceService(
      findings: ref.read(qualityFindingsRepositoryProvider),
    );

/// The toolbar button. It shows on the Sources chip even with no
/// Conflicting sources finding: a file source that is an identical copy of
/// a download raises none (the detector reports one recording once), and
/// the run looks through the diver's whole library for such sources.
///
/// [scopeDiveIds] is the inbox's dive filter: a page opened from one dive,
/// or from an import, cleans up only those dives. Null cleans the library.
Widget removeRedundantSourcesButton(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  Set<String>? scopeDiveIds,
}) {
  return IconButton(
    key: removeRedundantSourcesKey,
    icon: const Icon(Icons.layers_clear_outlined),
    tooltip: context.l10n.dataQuality_redundantSources_button,
    onPressed: () => runRemoveRedundantSources(
      context,
      ref,
      shown: shown,
      scopeDiveIds: scopeDiveIds,
    ),
  );
}

/// Finds the file sources among [shown], and the rest of the diver's
/// library within [scopeDiveIds], that only repeat a downloaded recording,
/// confirms their count, removes them in one change log operation and
/// offers one Undo for the whole batch.
Future<void> runRemoveRedundantSources(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  Set<String>? scopeDiveIds,
}) async {
  // The preview reads every candidate dive before anything is shown, so a
  // second tap meanwhile would start a second run over the same sources.
  if (_redundantSourcesRunning) return;
  _redundantSourcesRunning = true;
  try {
    await _runRemoveRedundantSources(
      context,
      ref,
      shown: shown,
      scopeDiveIds: scopeDiveIds,
    );
  } finally {
    _redundantSourcesRunning = false;
  }
}

/// Whether a cleanup run is between its tap and its result.
var _redundantSourcesRunning = false;

Future<void> _runRemoveRedundantSources(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  Set<String>? scopeDiveIds,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final findings = ref.read(qualityFindingsRepositoryProvider);
  final service = redundantFileSourceServiceFor(ref);
  final navigator = Navigator.of(context, rootNavigator: true);
  final diverIdFuture = ref.read(validatedCurrentDiverIdProvider.future);
  // The preview reads every dive that could qualify, which on a large
  // library takes a while: the same progress dialog as the removal shows
  // it is working.
  final previewProgress = _showProgress(context);
  final List<RedundantFileSource> preview;
  try {
    preview = await service.previewAll(
      RedundantFileSourceService.candidatesIn(
        shown,
      ).where((f) => scopeDiveIds == null || scopeDiveIds.contains(f.diveId)),
      others: await service.fileSourcesBesideDownloads(
        diverId: await diverIdFuture,
        diveIds: scopeDiveIds,
      ),
      onProgress: (done, total) =>
          previewProgress.value = total == 0 ? null : done / total,
    );
  } catch (e) {
    navigator.pop();
    previewProgress.dispose();
    _failed(messenger, l10n, e);
    return;
  }
  navigator.pop();
  previewProgress.dispose();
  if (preview.isEmpty) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dataQuality_redundantSources_none)),
    );
    return;
  }
  if (!context.mounted) return;
  final confirmed = await _confirm(context, preview.length);
  if (confirmed != true || !context.mounted) return;
  final progress = _showProgress(context);
  final RedundantFileSourceResult result;
  try {
    result = await service.removeAll(
      preview,
      onProgress: (done, total) =>
          progress.value = total == 0 ? null : done / total,
    );
  } catch (e) {
    navigator.pop();
    progress.dispose();
    _failed(messenger, l10n, e);
    return;
  }
  navigator.pop();
  progress.dispose();
  void refresh() {
    for (final s in result.sources) {
      refreshAfterSourceRemoval(
        container,
        diveId: s.diveId,
        sourceId: s.sourceId,
      );
    }
  }

  refresh();
  _showResult(
    messenger,
    l10n,
    result,
    onUndo: () async {
      final whole = await undoChangeLogOperation(result.operationId!);
      try {
        await findings.reopenAll(result.findingIds);
      } catch (e) {
        _failed(messenger, l10n, e);
      }
      // The revert brings the rows back; a rescan settles which findings
      // they raise, and rebuilds the summaries and metrics they feed.
      rescanDives(result.diveIds);
      refresh();
      if (!whole) {
        messenger.showSnackBar(
          SnackBar(content: Text(l10n.changeLog_undoIncomplete)),
        );
      }
    },
  );
}

/// Opens a progress dialog on the root navigator that nothing but the run
/// closes, and returns its value: a share done, or null while unknown. The
/// caller pops the dialog and disposes the value.
ValueNotifier<double?> _showProgress(BuildContext context) {
  final progress = ValueNotifier<double?>(null);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (_, value, _) => LinearProgressIndicator(value: value),
          ),
        ),
      ),
    ),
  );
  return progress;
}

Future<bool?> _confirm(BuildContext context, int count) {
  final l10n = context.l10n;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.dataQuality_redundantSources_title(count)),
      content: Text(l10n.dataQuality_redundantSources_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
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
  RedundantFileSourceResult result, {
  required Future<void> Function() onUndo,
}) {
  final text = result.removed == 0 && result.failed == 0
      ? l10n.dataQuality_repair_noChange
      : joinSentences([
          l10n.dataQuality_redundantSources_done(result.removed),
          if (result.failed > 0) l10n.dataQuality_bulk_failed(result.failed),
        ], l10n.localeName);
  messenger.showSnackBar(
    SnackBar(
      duration: inboxDestructiveUndoWindow,
      persist: false,
      content: Text(text),
      action: result.operationId == null || result.removed == 0
          ? null
          : SnackBarAction(
              label: l10n.dataQuality_action_undo,
              onPressed: () => unawaited(onUndo()),
            ),
    ),
  );
}

void _failed(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  Object error,
) {
  messenger.showSnackBar(
    SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $error')),
  );
}
