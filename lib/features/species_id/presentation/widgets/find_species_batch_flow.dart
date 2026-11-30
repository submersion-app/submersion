import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_batch_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_batch_confirm_dialog.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/core/theme/spacing.dart';

/// Find species over [diveIds] (issue #5127): counts them in the
/// confirmation, then starts the run, which carries on when the diver
/// leaves the page. One flow for the selection, a trip and the logbook.
///
/// Returns [BulkActionOutcome.completed] once the run started, so the dive
/// list leaves selection mode; backing out keeps the selection.
///
/// The page that asked may be rebuilt as another while the confirmation
/// counts (the window resized to another layout, a phone turned): the
/// providers and the messenger are taken from [context] up front, never
/// through a widget's ref after the wait.
Future<BulkActionOutcome> findSpeciesInDives(
  BuildContext context,
  List<String> diveIds,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  if (container.read(speciesBatchRunProvider)?.isActive ?? false) {
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.speciesBatch_alreadyRunning)),
    );
    return BulkActionOutcome.cancelled;
  }
  final planner = container.read(speciesBatchPlannerProvider);
  final choice = await showDialog<SpeciesBatchChoice>(
    context: context,
    builder: (_) => SpeciesBatchConfirmDialog(
      plans: planner.plan(diveIds),
      diveCount: diveIds.length,
    ),
  );
  if (choice == null) return BulkActionOutcome.cancelled;
  final started = container
      .read(speciesBatchRunProvider.notifier)
      .start(
        choice.plan,
        onDeviceOnly: choice.onDeviceOnly,
        fresh: choice.fresh,
        discardDownloads: choice.discardDownloads,
      );
  if (!started) {
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.speciesBatch_alreadyRunning)),
    );
    return BulkActionOutcome.cancelled;
  }
  // The run goes on whatever page the diver opens next: say where to
  // follow it.
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        l10n.speciesBatch_started(
          l10n.speciesBatch_inDives(choice.plan.dives.length),
        ),
      ),
    ),
  );
  return BulkActionOutcome.completed;
}

/// Find species over every dive of the current diver with a photo or video.
Future<void> findSpeciesInLogbook(BuildContext context) {
  final container = ProviderScope.containerOf(context, listen: false);
  return findSpeciesInDivesOf(context, () async {
    final diverId = await container.read(
      validatedCurrentDiverIdProvider.future,
    );
    return container
        .read(diveMediaBatchRepositoryProvider)
        .diveIdsWithMedia(diverId: diverId);
  });
}

/// Find species over the dives [readIds] answers: the logbook, or a trip's
/// dives. A read that fails (another logbook being opened, say) is logged
/// and told as a failed count, never left as an unhandled error.
Future<void> findSpeciesInDivesOf(
  BuildContext context,
  Future<List<String>> Function() readIds,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = context.l10n;
  final List<String> ids;
  try {
    ids = await readIds();
  } on Object catch (e, st) {
    _log.error(
      'Could not read the dives to find species in',
      error: e,
      stackTrace: st,
    );
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.speciesBatch_countFailed)),
    );
    return;
  }
  if (!context.mounted) return;
  await findSpeciesInDives(context, ids);
}

const _log = LoggerService('FindSpeciesBatchFlow');

/// The value of [findSpeciesInLogbookMenuItem].
const kFindSpeciesMenuValue = 'find_species';

/// "Find species in all dives" for the dive list's menus (issue #5127), or
/// null where it is not [available]: this device cannot run the models, or
/// no pack is installed.
PopupMenuItem<String>? findSpeciesInLogbookMenuItem(
  BuildContext context, {
  required bool available,
  double? iconSize,
}) {
  if (!available) return null;
  return PopupMenuItem(
    value: kFindSpeciesMenuValue,
    child: Row(
      children: [
        Icon(Icons.travel_explore_outlined, size: iconSize),
        const SizedBox(width: Spacing.s12),
        Flexible(child: Text(context.l10n.speciesBatch_findInLogbook)),
      ],
    ),
  );
}

/// "Find species" for the dive list's selection bar (issue #5127). Shown
/// only where a run can look at anything ([speciesBatchAvailableProvider]).
BulkAction findSpeciesBulkAction(
  BuildContext context, {
  required Set<String> Function() selected,
}) => BulkAction(
  id: 'find_species',
  icon: Icons.travel_explore_outlined,
  label: context.l10n.speciesBatch_findInDives,
  onInvoke: () => findSpeciesInDives(context, selected().toList()),
);
