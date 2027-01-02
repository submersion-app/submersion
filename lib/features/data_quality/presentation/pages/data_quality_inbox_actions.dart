import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/text/join_sentences.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/data_quality/data/services/duplicate_cylinder_service.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/data/services/teric_serial_repair_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/providers/data_quality_providers.dart';
import 'package:submersion/features/data_quality/presentation/widgets/dive_identity_label.dart';
import 'package:submersion/features/data_quality/presentation/widgets/duplicate_cylinder_dialogs.dart';
import 'package:submersion/features/data_quality/presentation/widgets/duplicate_cylinders_sheet.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_log/presentation/helpers/refresh_after_source_removal.dart';
import 'package:submersion/features/dive_log/presentation/widgets/remove_source_flow.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/data/services/sensor_summary_scheduler.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Inbox actions that write through a change log operation of their own
/// rather than the repair executor (issue #4393). Kept out of the inbox page,
/// which is past the file-size budget.

const _log = LoggerService('DataQualityInboxActions');

/// How long a destructive action's Undo stays offered, as the page's own.
const Duration inboxDestructiveUndoWindow = Duration(seconds: 10);

/// Rescans what an action rewrote, as the repair executor does.
void rescanDives(List<String> diveIds) {
  scheduleQualityScan(diveIds);
  scheduleSensorSummaryRefresh(diveIds, force: true);
  scheduleDerivedMetricsRefresh(diveIds, force: true);
}

/// Removes a source a Conflicting sources finding names, through the flow
/// the dive page shares: the removal resolves the finding, its Undo reopens
/// it, and both rescan the dive and refresh what shows it, as the dive
/// page's menu does, so a dive page left open under the inbox stops showing
/// the source that is gone (issue #4972).
Future<void> runRemoveSource(
  BuildContext context,
  WidgetRef ref, {
  required QualityFinding finding,
  required String diveId,
  required String sourceId,
  required String? sourceName,
}) {
  final findings = ref.read(qualityFindingsRepositoryProvider);
  final container = ProviderScope.containerOf(context, listen: false);
  return removeSourceWithUndo(
    context,
    ref,
    diveId: diveId,
    sourceId: sourceId,
    sourceName: sourceName,
    afterChange: () => refreshAfterSourceRemoval(
      container,
      diveId: diveId,
      sourceId: sourceId,
    ),
    onRemoved: () => findings.setStatus(finding.id, QualityStatus.resolved),
    onUndone: () => findings.setStatus(finding.id, QualityStatus.open),
  );
}

/// The inbox toolbar's bulk "Remove duplicate cylinders" button.
const Key bulkRemoveDuplicatesKey = Key('quality-bulk-remove-duplicates');

/// The inbox toolbar's overflow menu (Dismiss all shown).
const Key inboxOverflowMenuKey = Key('quality-inbox-overflow');

/// The service the inbox removes duplicates through, writing findings via the
/// page's repository so a test's fake sees the resolutions.
DuplicateCylinderService duplicateCylinderServiceFor(WidgetRef ref) =>
    DuplicateCylinderService(
      findings: ref.read(qualityFindingsRepositoryProvider),
    );

/// The number of dives the bulk removal would reach among [shown].
int bulkDuplicateDiveCount(Iterable<QualityFinding> shown) => {
  for (final f in DuplicateCylinderService.candidatesIn(shown)) f.diveId,
}.length;

/// Confirms and merges one twin finding's duplicate cylinders, asking which
/// gas the cylinder held when the rows disagree.
Future<void> runRemoveDuplicate(
  BuildContext context,
  WidgetRef ref, {
  required QualityFinding finding,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final service = duplicateCylinderServiceFor(ref);
  // The card drops this Future, so a failure must be reported here or the
  // tap would do nothing visible.
  try {
    final preview = await service.previewFor(finding);
    if (preview == null) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.dataQuality_repair_noChange)),
      );
      return;
    }
    if (!context.mounted) return;
    final choice = await confirmRemoveDuplicate(context, preview);
    if (choice == null) return;
    final result = await service.removeOne(preview, mix: choice.mix);
    _showRemovalResult(messenger, l10n, result);
  } catch (e) {
    _repairFailed(messenger, l10n, e);
  }
}

/// Shows the bulk sheet for every serial-proven twin among [shown], runs it,
/// and offers one Undo for the whole batch.
Future<void> runBulkRemoveDuplicates(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  required DiveIdentityLabel? Function(String diveId) identityOf,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final service = duplicateCylinderServiceFor(ref);
  final List<CylinderMergePreview> previews;
  try {
    previews = await service.previewAll(service.bulkCandidates(shown));
  } catch (e) {
    _repairFailed(messenger, l10n, e);
    return;
  }
  // Every finding was stale (its rows merged or edited since the scan):
  // there is nothing to show a sheet for.
  if (previews.isEmpty) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dataQuality_repair_noChange)),
    );
    return;
  }
  if (!context.mounted) return;
  // The sheet reports a run that throws as a result of its own.
  final result = await showDuplicateCylindersSheet(
    context,
    previews: previews,
    identityOf: identityOf,
    run: (onProgress) => service.removeAll(previews, onProgress: onProgress),
  );
  if (result == null) return;
  _showRemovalResult(messenger, l10n, result);
}

/// The page's own wording for a repair that threw.
void _repairFailed(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  Object error,
) {
  messenger.showSnackBar(
    SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $error')),
  );
}

void _showRemovalResult(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  DuplicateRemovalResult result,
) {
  final text =
      duplicateRemovalSummary(l10n, result) ?? l10n.dataQuality_repair_noChange;
  final operationId = result.operationId;
  messenger.showSnackBar(
    SnackBar(
      duration: inboxDestructiveUndoWindow,
      persist: false,
      content: Text(text),
      action: operationId == null || result.merged == 0
          ? null
          : SnackBarAction(
              label: l10n.dataQuality_action_undo,
              onPressed: () => unawaited(() async {
                final whole = await undoChangeLogOperation(operationId);
                // The revert brings the rows back; a rescan reopens what
                // they still raise.
                rescanDives(result.diveIds);
                if (!whole) _undoIncomplete(messenger, l10n);
              }()),
            ),
    ),
  );
}

/// What correcting the Teric serials did, in one message (issue #5782).
String tericSerialRepairSummary(
  AppLocalizations l10n,
  TericSerialRepairResult result,
) {
  final sentences = [
    if (result.correctedDives > 0)
      l10n.dataQuality_tericSerials_done(result.correctedDives),
    if (result.mergedDives > 0)
      l10n.dataQuality_tericSerials_merged(result.mergedDives),
    if (result.failedMerges > 0)
      l10n.dataQuality_tericSerials_mergeFailed(result.failedMerges),
    if (result.skippedMixes > 0)
      l10n.dataQuality_bulk_skippedMixes(result.skippedMixes),
    if (result.conflicts > 0)
      l10n.dataQuality_tericSerials_conflicts(result.conflicts),
  ];
  // Only registry entries changed: no count fits, so say it was applied.
  return sentences.isEmpty
      ? l10n.dataQuality_repair_applied
      : joinSentences(sentences, l10n.localeName);
}

/// Whether a Correct Teric serials run is in flight: it covers the whole
/// library, so a second tap waits for nothing rather than racing the first.
bool _tericRepairRunning = false;

/// Corrects the reversed Teric serials on every one of the active diver's
/// flagged dives, wherever the inbox was opened from: the registry is per
/// diver, so the dives of one transmitter move together. One Undo covers all
/// of it (issue #5782). Placeholders are named in the app's language, as the
/// download that made them was.
Future<void> runCorrectTericSerials(BuildContext context, WidgetRef ref) async {
  if (_tericRepairRunning) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final locale = ref.read(localeProvider);
  final TericSerialRepairResult result;
  _tericRepairRunning = true;
  try {
    // The inbox lists the active diver's findings (every diver's with
    // none), so the repair reaches no other profile's dives (issue #3049).
    final diverId = await ref.read(validatedCurrentDiverIdProvider.future);
    result = await TericSerialRepairService(
      findings: ref.read(qualityFindingsRepositoryProvider),
      nameFor: (serial) => l10nForLocaleTag(locale).transmitters_serial(serial),
    ).repairAll(diverId: diverId);
  } catch (e) {
    _repairFailed(messenger, l10n, e);
    return;
  } finally {
    _tericRepairRunning = false;
  }
  final changed =
      result.correctedDives > 0 ||
      result.rekeyedEntries > 0 ||
      result.mergedDives > 0;
  // Entries left for the diver are news even when nothing else changed.
  final report = changed || result.conflicts > 0;
  messenger.showSnackBar(
    SnackBar(
      duration: inboxDestructiveUndoWindow,
      persist: false,
      content: Text(
        report
            ? tericSerialRepairSummary(l10n, result)
            : l10n.dataQuality_repair_noChange,
      ),
      action: !changed || result.operationIds.isEmpty
          ? null
          : SnackBarAction(
              label: l10n.dataQuality_action_undo,
              onPressed: () => unawaited(() async {
                final whole = await undoTericSerialRepair(result);
                // The revert brings the rows back; a rescan reopens what
                // they still raise.
                rescanDives(result.diveIds);
                if (!whole) _undoIncomplete(messenger, l10n);
              }()),
            ),
    ),
  );
}

/// Confirms and dismisses every finding the inbox shows, with an Undo that
/// reopens exactly those.
Future<void> runDismissAllShown(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final ids = [for (final f in shown) f.id];
  if (ids.isEmpty) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.dataQuality_dismissAll_title(ids.length)),
      content: Text(l10n.dataQuality_dismissAll_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.dataQuality_dismissAll_confirm),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  final findings = ref.read(qualityFindingsRepositoryProvider);
  try {
    await findings.dismissAll(ids);
  } catch (e) {
    _repairFailed(messenger, l10n, e);
    return;
  }
  messenger.showSnackBar(
    SnackBar(
      duration: inboxDestructiveUndoWindow,
      persist: false,
      content: Text(l10n.dataQuality_dismissAll_done(ids.length)),
      action: SnackBarAction(
        label: l10n.dataQuality_action_undo,
        onPressed: () => unawaited(() async {
          try {
            await findings.reopenAll(ids);
          } catch (e) {
            _repairFailed(messenger, l10n, e);
          }
        }()),
      ),
    ),
  );
}

/// The toolbar's bulk removal button, or null when [shown] holds no
/// serial-proven twin.
Widget? bulkRemoveDuplicatesButton(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  required DiveIdentityLabel? Function(String diveId) identityOf,
}) {
  final dives = bulkDuplicateDiveCount(shown);
  if (dives == 0) return null;
  return IconButton(
    key: bulkRemoveDuplicatesKey,
    icon: const Icon(Icons.layers_clear_outlined),
    tooltip: context.l10n.dataQuality_bulk_removeDuplicates(dives),
    onPressed: () => runBulkRemoveDuplicates(
      context,
      ref,
      shown: shown,
      identityOf: identityOf,
    ),
  );
}

/// The toolbar's overflow menu with Dismiss all shown and [extra] entries, or
/// null when there is neither.
Widget? inboxOverflowMenu(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  List<PopupMenuEntry<void>> extra = const [],
}) {
  if (shown.isEmpty && extra.isEmpty) return null;
  return PopupMenuButton<void>(
    key: inboxOverflowMenuKey,
    itemBuilder: (menuContext) => [
      if (shown.isNotEmpty)
        PopupMenuItem<void>(
          onTap: () => runDismissAllShown(context, ref, shown: shown),
          child: Text(
            context.l10n.dataQuality_action_dismissAllShown(shown.length),
          ),
        ),
      ...extra,
    ],
  );
}

/// Runs the [undo] of a repair, and says so when it failed: its steps come
/// one after another, so an error can leave the change half undone.
Future<void> runRepairUndo(
  Future<void> Function() undo, {
  required ScaffoldMessengerState messenger,
  required AppLocalizations l10n,
}) async {
  try {
    await undo();
  } catch (error, stackTrace) {
    _log.warning(
      'The Undo of a repair failed',
      error: error,
      stackTrace: stackTrace,
    );
    _undoIncomplete(messenger, l10n);
  }
}

/// Tells the diver an Undo left part of the change in place.
void _undoIncomplete(ScaffoldMessengerState messenger, AppLocalizations l10n) {
  messenger.showSnackBar(
    SnackBar(content: Text(l10n.changeLog_undoIncomplete)),
  );
}
