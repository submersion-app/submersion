import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_catalogue_fill_repository.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/repositories/site_catalogue.dart';

/// Linked sites whose answers remember nothing of their record. Answers
/// that are not JSON count as remembering nothing.
const _unseededLinks = r'''
SELECT id, catalogue_id FROM dive_sites
WHERE catalogue_id IS NOT NULL
  AND (CASE WHEN json_valid(catalogue_answers)
       THEN json_type(catalogue_answers, '$.seen."' || catalogue_id || '"')
       END) IS NULL
ORDER BY id
''';

/// Remembers the site catalogue's current values for links made before
/// they were remembered (issue #5218): site links shipped in earlier
/// releases, so a difference the diver already has is left alone and only
/// a later correction of the catalogue is offered.
///
/// A link already remembered is not touched, nor is a site whose record
/// this catalogue lacks, or a shared library site this profile may not
/// edit (the answers write refuses it, as Fill gaps does). Each write reads
/// the answers again, is marked for sync like any edit, and is kept out of
/// the change history: the diver did not make it.
/// Started only when it cannot write over an answer from another device
/// (`CatalogueSeenCatchUpGate`).
class SiteCatalogueSeenCatchUp {
  SiteCatalogueSeenCatchUp({
    required SiteCatalogue catalogue,
    SiteCatalogueFillRepository? fills,
  }) : _catalogue = catalogue,
       _fills = fills ?? SiteCatalogueFillRepository();

  final SiteCatalogue _catalogue;
  final SiteCatalogueFillRepository _fills;

  /// Seeds every linked site that needs it, writing as [diverId]; returns
  /// how many it wrote.
  Future<int> run({required String? diverId}) async {
    final date = await _catalogue.generatedAt();
    final db = DatabaseService.instance.databaseOrNull;
    if (date == null || db == null) return 0;
    // Only links with nothing remembered of their record: once every link
    // is seeded, a run costs this one query.
    final rows = await db.customSelect(_unseededLinks).get();
    final waiting = <String, CatalogueSite>{};
    for (final row in rows) {
      final record = await _catalogue.byId(row.read<String>('catalogue_id'));
      if (record != null) waiting[row.read<String>('id')] = record;
    }
    if (waiting.isEmpty) return 0;
    // One transaction, with the change log silenced inside it: no other
    // write can land while the triggers are off, so an edit the diver
    // makes meanwhile is still logged.
    return db.transaction(
      () => ChangeLogScope.suppressed(
        db,
        label: 'catalogue_seen',
        source: ChangeLogSource.system,
        recordSummary: false,
        body: () async {
          var count = 0;
          for (final MapEntry(key: id, value: record) in waiting.entries) {
            var wrote = false;
            final allowed = await _fills.updateAnswers(
              id,
              (current) {
                if (current.seen.containsKey(record.id) ||
                    current.notSame.contains(record.id)) {
                  return current;
                }
                wrote = true;
                return current.withSeen(
                  record.id,
                  date,
                  siteCatalogueSeenValues(record),
                );
              },
              actingDiverId: diverId,
              // Not onto a site relinked since the query.
              whenLinkedTo: record.id,
            );
            if (allowed && wrote) count++;
          }
          return count;
        },
      ),
    );
  }
}
