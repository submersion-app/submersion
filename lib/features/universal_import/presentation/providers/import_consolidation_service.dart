import 'package:submersion/features/dive_import/data/services/missing_computer_attacher.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/domain/services/unreadable_series_exception.dart';
import 'package:submersion/features/universal_import/data/services/import_duplicate_checker.dart';
import 'package:submersion/features/universal_import/data/services/import_guide_role_keeper.dart';

const _log = LoggerService('ImportConsolidationService');

/// Result of [performConsolidations]: how many indices were folded
/// successfully vs. how many failed and were compensated.
class ConsolidationSummary {
  const ConsolidationSummary({
    required this.consolidated,
    required this.failed,
    this.keptStandalone = 0,
    this.removedDiveIds = const {},
    this.consolidatedIntoDiveIds = const {},
  });

  /// Number of dives successfully folded into their matched dive.
  final int consolidated;

  /// Number of dives whose fold failed unexpectedly after having already
  /// been imported as a standalone dive. Each one was deleted (see
  /// [performConsolidations]) rather than left stranded.
  final int failed;

  /// Number of dives whose fold was refused because the PRE-EXISTING match
  /// holds a series this build cannot decode. Each one was left in place as
  /// its own standalone dive rather than deleted, so none of them appear in
  /// [removedDiveIds].
  final int keptStandalone;

  /// The freshly-imported standalone dive ids that are NO LONGER present after
  /// this call -- each was either folded into its match (and tombstoned by
  /// [DiveConsolidationService.apply]) or removed by the compensating delete.
  ///
  /// A dive whose fold AND compensating delete both failed is intentionally
  /// absent: it is still standalone in the DB, so the caller must keep
  /// reporting it as imported instead of hiding a stranded duplicate.
  final Set<String> removedDiveIds;

  /// The existing dives the folded-away copies went into.
  final Set<String> consolidatedIntoDiveIds;
}

/// Folds consolidate-flagged imported dives into their matched existing
/// dives.
///
/// The dives at [indices] have already been persisted as full standalone
/// dives (via `UddfEntityImporter.import`, in the same call as the rest of
/// the payload's dive selection, so cross-references to trips/sites/buddies
/// from this import resolve correctly) -- [diveIdByIndex] maps each source
/// index to the id that import produced. This function folds each of those
/// freshly-imported dives into the dive matched by [duplicateResult] via
/// [DiveConsolidationService.apply], which carries over every sample
/// column, tank, pressure, and event with attribution, then tombstones the
/// now-redundant standalone dive.
///
/// The import (above, before this function runs) and the fold are not part
/// of the same transaction. If [DiveConsolidationService.apply] throws for
/// one index, the freshly-imported standalone dive at that index is deleted
/// via [DiveRepository.bulkDeleteDives] (tombstone-honoring) so it doesn't
/// strand as a bare, unconsolidated duplicate, and the loop continues with
/// the remaining indices rather than aborting the whole import.
///
/// [UnreadableSeriesException] is the one exception to that: it says the
/// PRE-EXISTING match holds a profile or pressure series this build cannot
/// decode, so `apply` refused before writing anything. The freshly-imported
/// dive is not at fault, so it is KEPT standalone (counted in
/// [ConsolidationSummary.keptStandalone]) rather than deleted.
///
/// [attachMissingComputers], when given, is asked first for each index with
/// its match's id (issue #2672). That is the re-import of a dive imported
/// before the importer kept every computer: both copies share the first
/// computer, which [DiveConsolidationService.apply] refuses.
/// [MatchAttachment.attached] means the match now holds every computer the
/// imported dive brought, so the standalone copy is deleted and no fold
/// runs. [MatchAttachment.incomplete] keeps the standalone copy, the only one
/// of a computer that could not be added, counted in
/// [ConsolidationSummary.keptStandalone]. A throw is handled like a failed
/// fold.
///
/// [guideRoles], when given, keeps a person stored as Dive Guide on the match
/// from also becoming its Divemaster (issue #6231), for the dives it
/// [ImportGuideRoleKeeper.appliesTo].
Future<ConsolidationSummary> performConsolidations({
  required Set<int> indices,
  required Map<int, String> diveIdByIndex,
  required ImportDuplicateResult? duplicateResult,
  required DiveConsolidationService consolidationService,
  required DiveRepository diveRepository,
  Future<MatchAttachment> Function(int index, String targetDiveId)?
  attachMissingComputers,
  ImportGuideRoleKeeper? guideRoles,
}) async {
  var consolidated = 0;
  var failed = 0;
  var keptStandalone = 0;
  final removedDiveIds = <String>{};
  final consolidatedIntoDiveIds = <String>{};

  for (final index in indices) {
    final matchResult = duplicateResult?.diveMatchFor(index);
    if (matchResult == null) continue;

    final newDiveId = diveIdByIndex[index];
    if (newDiveId == null) continue;

    try {
      final attachment = attachMissingComputers == null
          ? MatchAttachment.notApplicable
          : await attachMissingComputers(index, matchResult.diveId);
      if (attachment == MatchAttachment.attached) {
        // The match now holds everything this copy brought.
        await diveRepository.bulkDeleteDives([newDiveId]);
        consolidated++;
        removedDiveIds.add(newDiveId);
        consolidatedIntoDiveIds.add(matchResult.diveId);
        continue;
      }
      if (attachment == MatchAttachment.incomplete) {
        _log.warning(
          'Kept imported dive $newDiveId standalone: a computer it carries '
          'could not be added to ${matchResult.diveId}',
        );
        keptStandalone++;
        continue;
      }
      final keptRoles = guideRoles != null && guideRoles.appliesTo(index)
          ? await _rolesToKeep(guideRoles, matchResult.diveId, newDiveId)
          : null;
      await consolidationService.apply(
        targetDiveId: matchResult.diveId,
        secondaryDiveIds: [newDiveId],
      );
      consolidated++;
      // The fold tombstoned the standalone dive.
      removedDiveIds.add(newDiveId);
      consolidatedIntoDiveIds.add(matchResult.diveId);
      if (keptRoles != null && keptRoles.isNotEmpty) {
        await _restoreRoles(guideRoles!, matchResult.diveId, keptRoles);
      }
    } on UnreadableSeriesException catch (e) {
      // The refusal is about the pre-existing match's stored series, not
      // about the dive just imported. That dive is good data and this is
      // its only copy, so it stays standalone: it is deliberately NOT added
      // to [removedDiveIds], so the caller keeps counting it as imported.
      _log.warning(
        'Kept imported dive $newDiveId standalone instead of folding it '
        'into ${matchResult.diveId}: that dive holds ${e.seriesIds.length} '
        'series this build cannot decode',
      );
      keptStandalone++;
    } catch (e, st) {
      _log.error(
        'Consolidation fold failed for dive into ${matchResult.diveId}',
        error: e,
        stackTrace: st,
      );
      try {
        await diveRepository.bulkDeleteDives([newDiveId]);
        // The compensating delete removed the standalone dive.
        removedDiveIds.add(newDiveId);
      } catch (deleteError, deleteStack) {
        // The compensating delete failed too -- log it and continue rather
        // than rethrow, so the remaining indices are still processed instead
        // of aborting the whole import. The dive is deliberately left OUT of
        // [removedDiveIds] because it is still standalone in the DB; the caller
        // must keep counting it as imported rather than hiding a duplicate.
        _log.error(
          'Compensating delete failed for orphaned dive $newDiveId',
          error: deleteError,
          stackTrace: deleteStack,
        );
      }
      failed++;
    }
  }

  return ConsolidationSummary(
    consolidated: consolidated,
    failed: failed,
    keptStandalone: keptStandalone,
    removedDiveIds: removedDiveIds,
    consolidatedIntoDiveIds: consolidatedIntoDiveIds,
  );
}

/// The roles to put back after the fold, or null when they cannot be read.
/// The handling of a failed fold deletes the imported dive, and a role too
/// many is no reason for that.
Future<Map<String, List<String>>?> _rolesToKeep(
  ImportGuideRoleKeeper keeper,
  String targetDiveId,
  String importedDiveId,
) async {
  try {
    return await keeper.rolesToKeep(
      targetDiveId: targetDiveId,
      importedDiveId: importedDiveId,
    );
  } catch (e, st) {
    _log.error(
      'Could not read the stored dive guide roles on $targetDiveId',
      error: e,
      stackTrace: st,
    );
    return null;
  }
}

/// The fold is done by now, so a failure here is logged and must not reach
/// the handling of a failed fold, which would count the dive as lost.
Future<void> _restoreRoles(
  ImportGuideRoleKeeper keeper,
  String diveId,
  Map<String, List<String>> roles,
) async {
  try {
    await keeper.restore(diveId, roles);
  } catch (e, st) {
    _log.error(
      'Could not keep the stored dive guide roles on $diveId',
      error: e,
      stackTrace: st,
    );
  }
}
