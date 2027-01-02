import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';
import 'package:submersion/features/dive_log/presentation/providers/bulk_primary_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/bulk_primary_source_dialog.dart';
import 'package:submersion/features/weather/data/services/bulk_conditions_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/features/weather/presentation/widgets/fetch_conditions_flow.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

const _log = LoggerService('SetPrimarySourceAction');

/// How long the Undo stays offered.
const Duration _undoWindow = Duration(seconds: 10);

/// "Set primary source" for the dive list's selection bar (issue #6318):
/// makes one computer's data the primary source on every checked dive that
/// has some.
BulkAction setPrimarySourceBulkAction(
  BuildContext context,
  WidgetRef ref, {
  required Set<String> Function() selected,
}) => BulkAction(
  id: 'set_primary_source',
  icon: Icons.star_outline,
  label: context.l10n.diveLog_selection_tooltip_setPrimarySource,
  onInvoke: () => showSetPrimarySourceFlow(
    context,
    service: ref.read(bulkPrimarySourceServiceProvider),
    conditions: ref.read(bulkConditionsServiceProvider),
    diveIds: selected(),
  ),
);

/// Asks for the computer, switches the dives and offers one Undo for all of
/// them. Selection mode ends once something was switched.
///
/// A switched dive takes the entry time of its new primary source, so weather
/// fetched for another hour is asked about before the message, and the Undo
/// takes its replacement back as well (issue #6272).
Future<BulkActionOutcome> showSetPrimarySourceFlow(
  BuildContext context, {
  required BulkPrimarySourceService service,
  required BulkConditionsService conditions,
  required Set<String> diveIds,
}) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  // The Undo can outlive the list, so nothing below reads its ref.
  final container = ProviderScope.containerOf(context, listen: false);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  final List<PrimarySourceChoice> choices;
  try {
    choices = await service.choices(diveIds);
  } catch (error, stackTrace) {
    _log.error(
      'Could not read the sources of ${diveIds.length} dives',
      error: error,
      stackTrace: stackTrace,
    );
    say(l10n.common_error_tryAgain);
    return BulkActionOutcome.failed;
  }
  if (!context.mounted) return BulkActionOutcome.cancelled;
  if (choices.isEmpty) {
    say(l10n.diveLog_primarySource_none);
    return BulkActionOutcome.cancelled;
  }

  final chosen = await showBulkPrimarySourceDialog(context, choices);
  if (chosen == null || !context.mounted) return BulkActionOutcome.cancelled;

  final done = ValueNotifier(0);
  // Held as a route, to close this one and no other: a page opened from
  // outside meanwhile (a buddy card link) lies above it.
  final progress = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    themes: themes,
    builder: (_) => _ProgressDialog(done: done, total: chosen.switches.length),
  );
  unawaited(navigator.push(progress));
  final Map<String, DateTime> weatherTimes;
  final PrimarySourceSwitchResult result;
  try {
    weatherTimes = await readWeatherTimes(conditions, {
      for (final (:diveId, sourceId: _) in chosen.switches) diveId,
    });
    result = await service.apply(
      chosen.switches,
      onProgress: (count) => done.value = count,
    );
  } finally {
    if (navigator.mounted && progress.isActive) {
      progress.isCurrent ? navigator.pop() : navigator.removeRoute(progress);
    }
    done.dispose();
  }

  if (result.switched.isEmpty) {
    say(l10n.diveLog_primarySource_failed(result.failed));
    return BulkActionOutcome.failed;
  }
  _refreshDives(container);

  // Before the question, which reports its own errors in a snackbar.
  messenger.clearSnackBars();
  Future<void> Function()? undoWeather;
  if (context.mounted) {
    undoWeather = await offerWeatherForMovedDives(
      context: context,
      service: conditions,
      before: weatherTimes,
    );
    if (undoWeather != null) _refreshDives(container);
  }
  messenger.showSnackBar(
    SnackBar(
      duration: _undoWindow,
      // An action defaults to persisting until dismissed (#406).
      persist: false,
      showCloseIcon: true,
      content: Text(
        [
          l10n.diveLog_primarySource_done(result.switched.length),
          if (result.failed > 0)
            l10n.diveLog_primarySource_failed(result.failed),
        ].join('\n'),
      ),
      action: result.operationId == null
          ? null
          : SnackBarAction(
              label: l10n.diveLog_bulkDelete_undo,
              onPressed: () => unawaited(() async {
                var whole = await service.undo(result);
                try {
                  await undoWeather?.call();
                } catch (error, stackTrace) {
                  whole = false;
                  _log.warning(
                    'Could not put back the weather of the switched dives',
                    error: error,
                    stackTrace: stackTrace,
                  );
                }
                _refreshDives(container);
                say(
                  whole
                      ? l10n.diveLog_primarySource_undone
                      : l10n.changeLog_undoIncomplete,
                );
              }()),
            ),
    ),
  );
  return BulkActionOutcome.completed;
}

/// Reads again what shows a dive's headline figures or its sources: the
/// list, the statistics and a dive open beside them.
void _refreshDives(ProviderContainer container) {
  container
    ..invalidate(paginatedDiveListProvider)
    ..invalidate(diveListNotifierProvider)
    ..invalidate(diveStatisticsProvider)
    ..invalidate(diveProvider)
    ..invalidate(diveProfileProvider)
    ..invalidate(sourceProfilesProvider)
    ..invalidate(diveDataSourcesProvider);
}

class _ProgressDialog extends StatelessWidget {
  const _ProgressDialog({required this.done, required this.total});

  final ValueNotifier<int> done;
  final int total;

  @override
  Widget build(BuildContext context) => PopScope(
    // Back must not close it: the switch closes it when it ends.
    canPop: false,
    child: AlertDialog(
      title: Text(context.l10n.diveLog_selection_tooltip_setPrimarySource),
      content: ValueListenableBuilder<int>(
        valueListenable: done,
        builder: (context, count, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(value: count / total),
            const SizedBox(height: Spacing.s12),
            Text('$count / $total'),
          ],
        ),
      ),
    ),
  );
}
