import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/data/services/weather_mapper.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

const _log = LoggerService('FetchConditionsFlow');

/// Runs a conditions fetch: count, confirm, progress, summary.
///
/// Covers the whole logbook (for [diverId] when given), or only the dives in
/// [diveIds] when the selection bar starts it (#4329). A selection is worded
/// as such: "2 of 3 selected dives are missing conditions", plus a line for
/// checked dives that have nowhere to fetch for.
///
/// With [confirm] false the confirm dialog is skipped and the run starts at
/// once: the caller's own control was the request, as on the import
/// summary's row (#5336). The count still runs, for the progress total and
/// the snackbar that says why there is nothing to fetch.
///
/// Reports a [BulkActionOutcome] so the selection bar knows whether to leave
/// selection mode: [BulkActionOutcome.completed] once a run happened, even a
/// cancelled one (it may have written), [BulkActionOutcome.cancelled] when
/// nothing was attempted, [BulkActionOutcome.failed] on an error.
///
/// Kept out of the dive list so the list keeps its own size and the flow can
/// be widget-tested against a [BulkConditionsService] built over a test
/// database, with no navigation or provider scaffolding.
Future<BulkActionOutcome> showFetchConditionsFlow({
  required BuildContext context,
  required BulkConditionsService service,
  String? diverId,
  Set<String>? diveIds,
  bool confirm = true,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  // Without the confirm the caller is no selection bar (the import summary's
  // row), so the selection wording would not fit.
  final asSelection = diveIds != null && confirm;

  final int candidates;
  final int unlocated;
  final int? selected;
  try {
    // Independent reads, so they run together. Future.wait rather than a
    // record's `.wait`: it rethrows the original error, which the snackbar
    // shows, instead of wrapping it in a ParallelWaitError.
    final counts = await Future.wait<int>([
      service.countCandidates(diverId: diverId, diveIds: diveIds),
      // Only a selection says what it will skip: across the whole logbook
      // the menu entry has always meant "whatever can be filled". Both
      // counts word the confirm dialog, so without one they are not read.
      if (asSelection) ...[
        service.countWithoutLocation(diverId: diverId, diveIds: diveIds),
        // Planned dives are never fetched for, so "3 of 5 selected" would
        // leave two checked dives unexplained. The share is of logged dives.
        service.countLogged(diveIds),
      ],
    ]);
    candidates = counts.first;
    selected = asSelection ? counts[2] : null;
    if (asSelection) {
      unlocated = counts[1];
    } else if (candidates == 0) {
      // Nothing to fetch, so say why: no dive has a gap, or the ones that do
      // have no location.
      unlocated = await service.countWithoutLocation(
        diverId: diverId,
        diveIds: diveIds,
      );
    } else {
      unlocated = 0;
    }
  } catch (e) {
    if (context.mounted) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
    return BulkActionOutcome.failed;
  }

  if (!context.mounted) return BulkActionOutcome.cancelled;
  if (candidates == 0) {
    final message = switch ((asSelection, unlocated > 0)) {
      (true, true) => l10n.diveLog_fetchConditions_noneLocatedSelected,
      (true, false) => l10n.diveLog_fetchConditions_noneNeededSelected,
      (false, true) => l10n.diveLog_fetchConditions_noneLocated,
      (false, false) => l10n.diveLog_fetchConditions_noneNeeded,
    };
    messenger.showSnackBar(SnackBar(content: Text(message)));
    return BulkActionOutcome.cancelled;
  }

  if (confirm) {
    final body = selected != null && candidates < selected
        ? l10n.diveLog_fetchConditions_confirmBodySelected(candidates, selected)
        : l10n.diveLog_fetchConditions_confirmBody(candidates);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.diveLog_fetchConditions_confirmTitle),
        content: Text(
          unlocated > 0
              ? '$body\n\n'
                    '${l10n.diveLog_fetchConditions_skippedNoLocation(unlocated)}'
              : body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.diveLog_fetchConditions_confirmAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return BulkActionOutcome.cancelled;
    }
  }

  return showConditionsRun(
    context: context,
    total: candidates,
    run: ({required onProgress, required isCancelled}) => service.run(
      diverId: diverId,
      diveIds: diveIds,
      onProgress: onProgress,
      isCancelled: isCancelled,
    ),
  );
}

/// Asks whether the weather of the dives in [diveIds] is to be replaced, after
/// their times were corrected, and fetches it for the new times on a yes
/// (issue #6272). Asks nothing when none of them holds fetched weather:
/// weather the diver entered does not follow the clock.
///
/// [operationId] is the change-log operation that moved the dives. The
/// replacement is filed under it, so that undoing or reverting that operation
/// takes the weather back with the times.
///
/// Returns what takes the replaced weather back, for a caller whose undo is
/// not that of an operation; null when nothing was replaced. When what the
/// replacement left cannot be read, it is one that fails, so that the undo
/// does not pass for a whole one. Never throws itself: the times are already
/// moved, and a failure here must not read as theirs.
Future<Future<void> Function()?> offerWeatherForNewTimes({
  required BuildContext context,
  required BulkConditionsService service,
  required Set<String> diveIds,
  String? operationId,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final int count;
  final Map<String, StoredConditions> before;
  try {
    count = await service.countFetched(diveIds);
    if (count == 0) return null;
    before = await service.storedConditions(diveIds);
  } catch (e) {
    if (context.mounted) messenger.showSnackBar(SnackBar(content: Text('$e')));
    return null;
  }
  if (!context.mounted) return null;
  final replace = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l10n.diveLog_fetchConditions_newTimesTitle),
      content: Text(l10n.diveLog_fetchConditions_newTimesBody(count)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(l10n.diveLog_edit_siteWeatherReplace_keep),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(l10n.diveLog_edit_siteWeatherReplace_replace),
        ),
      ],
    ),
  );
  if (replace != true || !context.mounted) return null;
  ConditionsRun refetch(Set<String> ids) =>
      ({required onProgress, required isCancelled}) => service.refetch(
        diveIds: ids,
        onProgress: onProgress,
        isCancelled: isCancelled,
        operationId: operationId,
      );
  await showConditionsRun(
    context: context,
    total: count,
    run: refetch(diveIds),
    retry: refetch,
  );
  try {
    final after = await service.storedConditions(diveIds);
    if (mapEquals(before, after)) return null;
    return () => service.restoreConditions(before: before, after: after);
  } catch (e, stackTrace) {
    if (context.mounted) messenger.showSnackBar(SnackBar(content: Text('$e')));
    return () => Future.error(e, stackTrace);
  }
}

/// When the dives of [diveIds] that hold fetched weather were entered, to hand
/// to [offerWeatherForMovedDives] once a change that may move them is made.
/// Never throws: a failed read is logged, and only costs the question.
Future<Map<String, DateTime>> readWeatherTimes(
  BulkConditionsService service,
  Set<String> diveIds,
) async {
  try {
    return await service.fetchedTimes(diveIds);
  } catch (e, stackTrace) {
    _log.warning(
      'Could not read the times of fetched weather',
      error: e,
      stackTrace: stackTrace,
    );
    return const {};
  }
}

/// [offerWeatherForNewTimes] for a change that moves a dive only sometimes,
/// such as making another recording the primary one: two computers on one dive
/// mostly start within seconds (issue #6272). Asks about the dives of
/// [before], from [readWeatherTimes], whose weather is now that of another
/// hour.
Future<Future<void> Function()?> offerWeatherForMovedDives({
  required BuildContext context,
  required BulkConditionsService service,
  required Map<String, DateTime> before,
  String? operationId,
}) async {
  if (before.isEmpty) return null;
  final now = await readWeatherTimes(service, before.keys.toSet());
  final moved = {
    for (final MapEntry(key: id, value: time) in now.entries)
      if (!WeatherMapper.sameSample(before[id]!, time)) id,
  };
  if (moved.isEmpty || !context.mounted) return null;
  return offerWeatherForNewTimes(
    context: context,
    service: service,
    diveIds: moved,
    operationId: operationId,
  );
}

/// One run over a set of dives, told how to report and when to stop.
typedef ConditionsRun =
    Future<BulkConditionsResult> Function({
      required void Function(BulkConditionsProgress) onProgress,
      required bool Function() isCancelled,
    });

/// Shows [run]'s progress over [total] dives, with Cancel, then its summary.
/// An error is said in a snackbar. The system's Back is Cancel: the run is
/// still writing, so the dialog stays until it has stopped.
///
/// With [retry], the summary offers Retry while the result names dives worth
/// another run; it gets their ids and gives the run over them.
Future<BulkActionOutcome> showConditionsRun({
  required BuildContext context,
  required int total,
  required ConditionsRun run,
  ConditionsRun Function(Set<String> diveIds)? retry,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final controller = FetchConditionsProgressController(total: total);
  final navigator = Navigator.of(context, rootNavigator: true);
  // A route of our own, so that it is the one closed below, whatever lies
  // over or under it by then.
  final progressRoute = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (ctx) => _ProgressDialog(controller: controller),
  );
  unawaited(navigator.push(progressRoute));

  BulkConditionsResult? result;
  Object? failure;
  try {
    result = await run(
      onProgress: controller.report,
      isCancelled: () => controller.cancelled,
    );
  } catch (e) {
    failure = e;
  }

  // Close the progress dialog before anything else can be shown over it, and
  // only retire the controller once nothing is listening to it any more.
  if (progressRoute.isCurrent) {
    navigator.pop();
    await progressRoute.popped;
  } else if (progressRoute.isActive) {
    navigator.removeRoute(progressRoute);
  }
  controller.dispose();

  if (failure != null) {
    if (context.mounted) {
      messenger.showSnackBar(SnackBar(content: Text('$failure')));
    }
    return BulkActionOutcome.failed;
  }
  if (!context.mounted) return BulkActionOutcome.completed;

  final retryIds = retry == null ? const <String>{} : result!.retryIds;
  final again = await showDialog<bool>(
    context: context,
    builder: (ctx) =>
        _SummaryDialog(result: result!, canRetry: retryIds.isNotEmpty),
  );
  if (again == true && retry != null && context.mounted) {
    await showConditionsRun(
      context: context,
      total: retryIds.length,
      run: retry(retryIds),
      retry: retry,
    );
  }
  return BulkActionOutcome.completed;
}

/// Shared state between the run and its progress dialog: the dialog listens
/// for counts, the run polls [cancelled].
class FetchConditionsProgressController extends ChangeNotifier {
  FetchConditionsProgressController({required this.total});

  /// Seeded from the count shown in the confirm dialog, then replaced by the
  /// total the run itself reports. The two are separate reads of the candidate
  /// set, so anything that changed in between would otherwise leave the bar
  /// short of, or past, the end.
  int total;
  int completed = 0;
  bool cancelled = false;
  bool _disposed = false;

  void report(BulkConditionsProgress progress) {
    if (_disposed) return;
    completed = progress.completed;
    total = progress.total;
    notifyListeners();
  }

  void cancel() {
    if (_disposed) return;
    cancelled = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.controller});

  final FetchConditionsProgressController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) controller.cancel();
      },
      child: AlertDialog(
        title: Text(l10n.diveLog_fetchConditions_progressTitle),
        content: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Determinate on purpose: an indeterminate indicator animates
              // forever, which never lets a widget test settle.
              LinearProgressIndicator(
                value: controller.total == 0
                    ? 0
                    : controller.completed / controller.total,
              ),
              const SizedBox(height: 12),
              Text(
                l10n.diveLog_fetchConditions_progressCount(
                  controller.completed,
                  controller.total,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: controller.cancel,
            child: Text(l10n.common_action_cancel),
          ),
        ],
      ),
    );
  }
}

class _SummaryDialog extends StatelessWidget {
  const _SummaryDialog({required this.result, required this.canRetry});

  final BulkConditionsResult result;
  final bool canRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lines = <String>[
      if (result.filled > 0)
        l10n.diveLog_fetchConditions_summaryFilled(result.filled),
      if (result.unavailable > 0)
        l10n.diveLog_fetchConditions_summaryUnavailable(result.unavailable),
      if (result.unreached > 0)
        l10n.diveLog_fetchConditions_summaryUnreached(result.unreached),
      if (result.unchanged > 0)
        l10n.diveLog_fetchConditions_summaryUnchanged(result.unchanged),
      if (result.changedMeanwhile > 0)
        l10n.diveLog_fetchConditions_summaryChangedMeanwhile(
          result.changedMeanwhile,
        ),
      if (result.cancelled)
        l10n.diveLog_fetchConditions_summaryCancelled(result.processed),
    ];

    return AlertDialog(
      title: Text(l10n.diveLog_fetchConditions_summaryTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final line in lines) Text(line)],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.common_action_ok),
        ),
        if (canRetry)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.common_action_retry),
          ),
      ],
    );
  }
}
