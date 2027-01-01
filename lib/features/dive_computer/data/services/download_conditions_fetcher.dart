import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_computer/data/services/download_site_linker.dart';
import 'package:submersion/features/import_wizard/domain/models/unified_import_result.dart';

const _log = LoggerService('DownloadConditionsFetcher');

/// Fetches the weather for the new dives of a dive computer download, once
/// they have their sites (issue #6272).
///
/// It follows the switch of the automatic site link, per profile. The dives
/// that have a place get their weather: the site's coordinates, else the dive
/// computer's own GPS fix, so also a dive no own site was near. Only empty
/// fields are filled.
class DownloadConditionsFetcher {
  const DownloadConditionsFetcher({
    required Future<bool> Function(String? diverId) isEnabledFor,
    required Future<void> Function(Set<String> diveIds, String? operationId)
    fill,
  }) : _isEnabledFor = isEnabledFor,
       _fill = fill;

  /// Whether the profile the dives were written to links its downloads on
  /// its own. False when its settings cannot be read.
  final Future<bool> Function(String? diverId) _isEnabledFor;

  /// Fetches and fills the empty weather fields of the dives with a place,
  /// as part of the change-log operation given.
  final Future<void> Function(Set<String> diveIds, String? operationId) _fill;

  /// Fetches for the dives [result] wrote as new. [activeDiverId] owns
  /// [UnifiedImportResult.importedDiveIds]. [operationId] is the import's
  /// change-log operation: the weather belongs to it, so that undoing the
  /// import does not take a dive for one edited since. Never throws: the dives are
  /// imported, and the summary still offers the fetch.
  Future<void> fetch(
    UnifiedImportResult result, {
    String? activeDiverId,
    String? operationId,
  }) async {
    try {
      final diveIds = <String>{
        for (final profile in DownloadSiteLinker.newDivesByProfile(
          result,
          activeDiverId,
        ))
          if (await _isEnabledFor(profile.diverId)) ...profile.diveIds,
      };
      if (diveIds.isEmpty) return;
      await _fill(diveIds, operationId);
    } catch (e, stackTrace) {
      _log.warning(
        'Could not fetch the weather of the downloaded dives',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
