import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_catalogue_fill_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/repositories/site_catalogue.dart';

/// Remembers the site catalogue's current values for links made before
/// they were remembered (issue #5218): site links shipped in earlier
/// releases, so a difference the diver already has is left alone and only
/// a later correction of the catalogue is offered.
///
/// A link already remembered is not touched, nor is a site whose record
/// this catalogue lacks, or a shared library site this profile may not
/// edit (the answers write refuses it, as Fill gaps does). Each write reads
/// the answers again inside its transaction, is marked for sync like any
/// edit, and is kept out of the change history: the diver did not make it.
/// Started only when it cannot write over an answer from another device
/// (`CatalogueSeenCatchUpGate`).
class SiteCatalogueSeenCatchUp {
  SiteCatalogueSeenCatchUp({
    required SiteCatalogue catalogue,
    SiteRepository? sites,
    SiteCatalogueFillRepository? fills,
  }) : _catalogue = catalogue,
       _sites = sites ?? SiteRepository(),
       _fills = fills ?? SiteCatalogueFillRepository();

  final SiteCatalogue _catalogue;
  final SiteRepository _sites;
  final SiteCatalogueFillRepository _fills;

  /// Seeds every linked site that needs it, writing as [diverId]; returns
  /// how many it wrote.
  Future<int> run({required String? diverId}) async {
    final date = await _catalogue.generatedAt();
    final db = DatabaseService.instance.databaseOrNull;
    if (date == null || db == null) return 0;
    final rows = await db
        .customSelect(
          'SELECT id FROM dive_sites WHERE catalogue_id IS NOT NULL '
          'ORDER BY id',
        )
        .get();
    // Read once to find the work; most launches find none.
    final waiting = <String, CatalogueSite>{};
    for (final row in rows) {
      final id = row.read<String>('id');
      final site = await _sites.getSiteById(id);
      final link = site?.catalogueId;
      if (site == null ||
          link == null ||
          site.catalogueAnswers.seen.containsKey(link) ||
          site.catalogueAnswers.notSame.contains(link)) {
        continue;
      }
      final record = await _catalogue.byId(link);
      if (record != null) waiting[id] = record;
    }
    if (waiting.isEmpty) return 0;
    return ChangeLogScope.suppressed(
      db,
      label: 'catalogue_seen',
      source: ChangeLogSource.system,
      recordSummary: false,
      body: () async {
        var count = 0;
        for (final MapEntry(key: id, value: record) in waiting.entries) {
          var wrote = false;
          final allowed = await _fills.updateAnswers(id, (current) {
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
          }, actingDiverId: diverId);
          if (allowed && wrote) count++;
        }
        return count;
      },
    );
  }
}
