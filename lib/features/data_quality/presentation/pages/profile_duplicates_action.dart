import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/text/join_sentences.dart';
import 'package:submersion/features/data_quality/data/services/profile_duplicate_merge_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/data_quality/presentation/pages/data_quality_inbox_actions.dart';
import 'package:submersion/features/data_quality/presentation/widgets/dive_identity_label.dart';
import 'package:submersion/features/data_quality/presentation/widgets/profile_duplicates_sheet.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The inbox toolbar's "Merge dives with the same profile" button (issue
/// #6392).
const Key mergeProfileDuplicatesKey = Key('quality-merge-profile-duplicates');

/// The toolbar button, or null when [shown] holds no pair found by profile.
Widget? mergeProfileDuplicatesButton(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  required DiveIdentityLabel? Function(String diveId) identityOf,
  required String Function(double meters) formatDepth,
}) {
  final count = ProfileDuplicateMergeService.candidatesIn(shown).length;
  if (count == 0) return null;
  return IconButton(
    key: mergeProfileDuplicatesKey,
    icon: const Icon(Icons.merge_type),
    tooltip: context.l10n.dataQuality_profileMerge_button(count),
    onPressed: () => unawaited(
      runMergeProfileDuplicates(
        context,
        ref,
        shown: shown,
        identityOf: identityOf,
        formatDepth: formatDepth,
      ),
    ),
  );
}

/// Whether a run is between its tap and its overview: the search reads every
/// pair again, and a second tap meanwhile would open a second sheet.
var _searching = false;

/// Shows the pairs among [shown] that still match, merges the ones the diver
/// leaves ticked and offers one Undo for all of them.
Future<void> runMergeProfileDuplicates(
  BuildContext context,
  WidgetRef ref, {
  required List<QualityFinding> shown,
  required DiveIdentityLabel? Function(String diveId) identityOf,
  required String Function(double meters) formatDepth,
}) async {
  if (_searching) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final service = ProfileDuplicateMergeService(
    consolidation: ref.read(diveConsolidationServiceProvider),
  );
  void failed(Object error) => messenger.showSnackBar(
    SnackBar(content: Text('${l10n.dataQuality_repair_failed}: $error')),
  );

  final List<ProfileDuplicatePair> pairs;
  _searching = true;
  try {
    pairs = await service.previewAll(shown);
  } catch (e) {
    failed(e);
    return;
  } finally {
    _searching = false;
  }
  if (pairs.isEmpty) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dataQuality_repair_noChange)),
    );
    return;
  }
  if (!context.mounted) return;
  final result = await showProfileDuplicatesSheet(
    context,
    pairs: pairs,
    identityOf: identityOf,
    formatDepth: formatDepth,
    recheck: service.recheck,
    run: (chosen, onProgress) =>
        service.mergeAll(chosen, onProgress: onProgress),
  );
  if (result == null) return;
  if (result.merged.isEmpty && result.failed == 0) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.dataQuality_repair_noChange)),
    );
    return;
  }

  void refresh() {
    // The ids the findings name are gone or changed: a rescan retires or
    // reopens them and rebuilds the summaries the dives feed.
    rescanDives(result.diveIds);
    container
      ..invalidate(paginatedDiveListProvider)
      ..invalidate(diveListNotifierProvider)
      ..invalidate(divesProvider)
      ..invalidate(diveStatisticsProvider)
      ..invalidate(diveNumberingInfoProvider);
    for (final id in result.diveIds) {
      container
        ..invalidate(diveProvider(id))
        ..invalidate(diveProfileProvider(id))
        ..invalidate(sourceProfilesProvider(id))
        ..invalidate(diveDataSourcesProvider(id));
    }
  }

  if (result.merged.isNotEmpty) refresh();
  messenger.showSnackBar(
    SnackBar(
      duration: inboxDestructiveUndoWindow,
      persist: false,
      content: Text(
        joinSentences([
          if (result.merged.isNotEmpty)
            l10n.dataQuality_profileMerge_done(result.merged.length),
          if (result.failed > 0) l10n.dataQuality_bulk_failed(result.failed),
        ], l10n.localeName),
      ),
      action: result.merged.isEmpty
          ? null
          : SnackBarAction(
              label: l10n.dataQuality_action_undo,
              onPressed: () => unawaited(() async {
                final whole = await service.undo(result);
                refresh();
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      whole
                          ? l10n.diveLog_consolidate_undone
                          : l10n.changeLog_undoIncomplete,
                    ),
                  ),
                );
              }()),
            ),
    ),
  );
}
